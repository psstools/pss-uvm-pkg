// Internal part of pss_uvm_imp: the PSS memory primitives, read8 .. write64.
// BaseT provides pss_uvm_root.
//
// Each access goes to the register model when it knows the address, so that
// register callbacks and prediction run, then to a memory backend that covers it,
// and otherwise straight to the bus.

// What a register model has at one byte address.
class pss_uvm_mem_target;
  uvm_reg_map map;        // a root map: the only kind that can look up addresses
  uvm_reg     rg;         // this or mem
  uvm_mem     mem;
  bit [63:0]  first;      // byte address of the register or memory word
  int         n_bytes;    // its size
  bit [63:0]  index;      // of the memory word

  function string name();
    return rg != null ? rg.get_full_name() : mem.get_full_name();
  endfunction

  // The register or memory word that holds byte 'addr', or null.
  static function pss_uvm_mem_target find(uvm_reg_map map, bit [63:0] addr, bit write);
    pss_uvm_mem_target t = new;
    int unsigned unit = map.get_addr_unit_bytes();
    bit [63:0] at = addr / unit;
    int unsigned beats = (map.get_n_bytes() + unit - 1) / unit;
    t.map = map;
    // The map lists the address of each bus beat, not of each byte.
    for (int unsigned b = 0; b < beats && b <= at; b++) begin
      uvm_reg_addr_t addrs[];
      t.rg = map.get_reg_by_offset(at - b, !write);
      if (t.rg == null) continue;
      void'(t.rg.get_addresses(map, addrs));
      t.first = m_lowest(addrs) * unit;
      t.n_bytes = t.rg.get_n_bytes();
      if (addr - t.first < t.n_bytes) return t;
    end
    t.rg = null;
    for (int unsigned b = 0; b < beats && b <= at; b++) begin
      uvm_reg_addr_t addrs[];
      bit [63:0] base;
      t.mem = map.get_mem_by_offset(at - b);
      if (t.mem == null) continue;
      void'(t.mem.get_addresses(0, map, addrs));
      base = m_lowest(addrs) * unit;
      t.n_bytes = t.mem.get_n_bytes();
      t.index = (addr - base) / t.n_bytes;
      t.first = base + t.index * t.n_bytes;
      if (t.index < t.mem.get_size()) return t;
    end
    return null;
  endfunction

  local static function bit [63:0] m_lowest(ref uvm_reg_addr_t addrs[]);
    m_lowest = addrs[0];
    foreach (addrs[i]) if (addrs[i] < m_lowest) m_lowest = addrs[i];
  endfunction
endclass

// The addresses given to one backend.
class pss_uvm_mem_window;
  bit [63:0]          first, last;
  pss_uvm_mem_backend backend;
endclass

// The sequence a bus access is sent from; its body is never run.
class pss_uvm_bus_seq extends uvm_sequence_base;
  function new(string name = "pss_uvm_bus_seq");
    super.new(name);
  endfunction
endclass

class pss_uvm_mem_router #(type BaseT = uvm_object) extends BaseT;
  local uvm_reg_block      m_pss_uvm_block;         // null: search for maps
  local uvm_reg_map        m_pss_uvm_map;           // null: any map of the block
  local uvm_sequencer_base m_pss_uvm_seqr;          // named by hand
  local uvm_reg_adapter    m_pss_uvm_adapter;
  local int unsigned       m_pss_uvm_bus_bytes;
  local bit                m_pss_uvm_strict;
  local pss_uvm_mem_window m_pss_uvm_windows[$];    // none overlap

  local uvm_reg_map        m_pss_uvm_maps[$];       // found; empty: not searched yet
  local uvm_component      m_pss_uvm_maps_root;     // the root they were found for
  local string             m_pss_uvm_unusable;      // maps not used, and why

  local bit                m_pss_uvm_busy[bit [63:0]];   // memory words being written
  local event              m_pss_uvm_released;

  function new(string name = "");
    super.new(name);
  endfunction

  // Use the maps of this register block, or just 'map'. Without this call, every
  // register model whose sequencer is below the root is used.
  function void use_reg_block(uvm_reg_block block, uvm_reg_map map = null);
    m_pss_uvm_block = block;
    m_pss_uvm_map = map;
    m_pss_uvm_maps.delete();
  endfunction

  // Use this sequencer and adapter for addresses that no register model has.
  // 'n_bytes' is the width of the bus: wider accesses are split.
  function void use_bus(uvm_sequencer_base sequencer, uvm_reg_adapter adapter,
                        int unsigned n_bytes = 4);
    if (sequencer == null || adapter == null || !(n_bytes inside {1, 2, 4, 8})) begin
      m_pss_uvm_mem_fatal("use_bus() needs a sequencer, an adapter and a width of 1, 2, 4 or 8 bytes");
      return;
    end
    m_pss_uvm_seqr = sequencer;
    m_pss_uvm_adapter = adapter;
    m_pss_uvm_bus_bytes = n_bytes;
  endfunction

  // Use 'backend' for the 'size' bytes from 'base', except where a register model
  // has something. Windows must not overlap; one backend can have several.
  function void add_backend(bit [63:0] base, bit [63:0] size, pss_uvm_mem_backend backend);
    pss_uvm_mem_window w = new;
    w.first = base;
    w.last = base + size - 1;
    w.backend = backend;
    if (backend == null || size == 0 || w.last < base) begin
      m_pss_uvm_mem_fatal($sformatf(
        "add_backend('h%0h, 'h%0h) needs a backend, and a size above 0 that ends within 64 bits",
        base, size));
      return;
    end
    foreach (m_pss_uvm_windows[i]) begin
      pss_uvm_mem_window other = m_pss_uvm_windows[i];
      if (w.first > other.last || w.last < other.first) continue;
      m_pss_uvm_mem_fatal($sformatf(
        "add_backend('h%0h, 'h%0h) overlaps the backend at 'h%0h to 'h%0h",
        base, size, other.first, other.last));
      return;
    end
    m_pss_uvm_windows.push_back(w);
  endfunction

  // Make an access to an address that no register model and no backend has an error.
  function void set_strict(bit on = 1);
    m_pss_uvm_strict = on;
  endfunction

  virtual task read8(input bit [63:0] addr, output bit [7:0] data);
    bit [63:0] d;
    m_pss_uvm_access(0, addr, 1, d);
    data = d[7:0];
  endtask
  virtual task write8(input bit [63:0] addr, input bit [7:0] data);
    bit [63:0] d = 64'(data);
    m_pss_uvm_access(1, addr, 1, d);
  endtask
  virtual task read16(input bit [63:0] addr, output bit [15:0] data);
    bit [63:0] d;
    m_pss_uvm_access(0, addr, 2, d);
    data = d[15:0];
  endtask
  virtual task write16(input bit [63:0] addr, input bit [15:0] data);
    bit [63:0] d = 64'(data);
    m_pss_uvm_access(1, addr, 2, d);
  endtask
  virtual task read32(input bit [63:0] addr, output bit [31:0] data);
    bit [63:0] d;
    m_pss_uvm_access(0, addr, 4, d);
    data = d[31:0];
  endtask
  virtual task write32(input bit [63:0] addr, input bit [31:0] data);
    bit [63:0] d = 64'(data);
    m_pss_uvm_access(1, addr, 4, d);
  endtask
  virtual task read64(input bit [63:0] addr, output bit [63:0] data);
    data = 0;
    m_pss_uvm_access(0, addr, 8, data);
  endtask
  virtual task write64(input bit [63:0] addr, input bit [63:0] data);
    bit [63:0] d = data;
    m_pss_uvm_access(1, addr, 8, d);
  endtask

  // The back door of pssc's pssunit_pkg; 'size' is in bytes.
  virtual task mem_peek(output bit [63:0] status, input bit [63:0] addr, input int size);
    status = 0;
    m_pss_uvm_back_door(0, addr, size, status);
  endtask
  virtual task mem_poke(input bit [63:0] addr, input bit [63:0] data, input int size);
    bit [63:0] d = data;
    m_pss_uvm_back_door(1, addr, size, d);
  endtask

  // One PSS access, as one or more register, memory, backend and bus accesses. Stops at
  // the first that fails; the bytes not read are then 0.
  local task m_pss_uvm_access(input bit write, input bit [63:0] addr, input int n_bytes,
                              inout bit [63:0] data);
    bit [63:0] result = 0;
    bit ok = 1;
    int pos = 0;
    while (ok && pos < n_bytes) begin
      pss_uvm_mem_target t;
      bit [63:0] part = data >> (8 * pos);
      int n = n_bytes - pos;
      ok = m_pss_uvm_locate(addr + pos, write, t);
      if (!ok) break;
      if (t != null) begin
        int left = t.n_bytes - int'(addr + pos - t.first);
        if (n > left) n = left;
        part &= m_pss_uvm_mask(n);
        if (n_bytes != t.n_bytes && t.map.get_endian() != UVM_LITTLE_ENDIAN) begin
          m_pss_uvm_mem_error($sformatf(
            "%s is not the size of '%s' (%0d bytes); its map '%s' is not little-endian, so the access cannot be split",
            m_pss_uvm_what(write, addr, n_bytes), t.name(), t.n_bytes, t.map.get_full_name()));
          ok = 0;
        end
        else if (t.rg != null) m_pss_uvm_reg(write, addr + pos, n, t, part, ok);
        else m_pss_uvm_mem(write, addr + pos, n, t, part, ok);
      end
      else m_pss_uvm_unmapped(write, addr, n_bytes, pos, n, part, ok);
      if (ok) result |= (part & m_pss_uvm_mask(n)) << (8 * pos);
      pos += n;
    end
    if (!write) data = result;
  endtask

  // All of a register is written, or nothing: filling in the rest from a read
  // or from the mirror could set or clear bits the PSS model never mentioned.
  local task m_pss_uvm_reg(input bit write, input bit [63:0] addr, input int n,
                           input pss_uvm_mem_target t, inout bit [63:0] data, output bit ok);
    uvm_status_e status;
    uvm_reg_data_t value = data;
    if (write && n != t.n_bytes) begin
      m_pss_uvm_mem_error($sformatf(
        "%s writes only part of the register '%s', which has %0d bytes at 'h%0h",
        m_pss_uvm_what(write, addr, n), t.name(), t.n_bytes, t.first));
      ok = 0;
      return;
    end
    if (write) t.rg.write(status, value, UVM_DEFAULT_DOOR, t.map);
    else begin
      t.rg.read(status, value, UVM_DEFAULT_DOOR, t.map);
      data = 64'(value >> (8 * (addr - t.first)));
    end
    ok = m_pss_uvm_check(status, write, addr, n, {"register '", t.name(), "'"});
  endtask

  // uvm_mem transfers whole words, so part of a word is written by reading the
  // word first. Other writes from here to the same word wait meanwhile.
  local task m_pss_uvm_mem(input bit write, input bit [63:0] addr, input int n,
                           input pss_uvm_mem_target t, inout bit [63:0] data, output bit ok);
    uvm_status_e status = UVM_IS_OK;
    uvm_reg_data_t value = data;
    int shift = 8 * int'(addr - t.first);
    if (write) begin
      while (m_pss_uvm_busy.exists(t.first)) @(m_pss_uvm_released);
      m_pss_uvm_busy[t.first] = 1;
    end
    if (!write || n != t.n_bytes)
      t.mem.read(status, uvm_reg_addr_t'(t.index), value, UVM_FRONTDOOR, t.map);
    if (write) begin
      if (n != t.n_bytes) begin
        uvm_reg_data_t mask = uvm_reg_data_t'(m_pss_uvm_mask(n)) << shift;
        value = (value & ~mask) | (uvm_reg_data_t'(data) << shift);
      end
      if (status != UVM_NOT_OK)
        t.mem.write(status, uvm_reg_addr_t'(t.index), value, UVM_FRONTDOOR, t.map);
      m_pss_uvm_busy.delete(t.first);
      ->m_pss_uvm_released;
    end
    else data = 64'(value >> shift);
    ok = m_pss_uvm_check(status, write, addr, n, {"memory '", t.name(), "'"});
  endtask

  // Nothing in a register model at byte 'pos' of the access. Takes as many bytes,
  // up to 'n', as go the same way: to a backend, or by the default route.
  local task m_pss_uvm_unmapped(input bit write, input bit [63:0] addr, input int n_bytes,
                                input int pos, inout int n, inout bit [63:0] data, output bit ok);
    bit [63:0] at = addr + pos;
    pss_uvm_mem_window window = m_pss_uvm_window_at(at);
    pss_uvm_mem_target beside;
    ok = 0;

    // Stop before the next register, or for the bus, before the bus word it is in.
    for (int i = 0; i < n_bytes && m_pss_uvm_maps.size() != 0; i++) begin
      pss_uvm_mem_target t;
      int unsigned bus;
      int start = i;                  // of that bus word, from 'addr'
      if (i == pos) continue;
      if (!m_pss_uvm_locate(addr + i, write, t)) return;
      if (t == null) continue;
      bus = m_pss_uvm_seqr != null ? m_pss_uvm_bus_bytes : t.map.get_n_bytes();
      if (window == null) start -= int'((addr + i) % bus);
      if (window == null && at / bus == (addr + i) / bus) beside = t;
      else if (start > pos && n > start - pos) n = start - pos;
    end

    if (window != null) begin
      m_pss_uvm_backend(write, window, at, n, data);
      ok = 1;
      return;
    end
    if (beside != null) begin         // the rest of its bus word: nothing is there
      n = 1;
      ok = !(write && data[7:0] != 0);
      if (!ok) m_pss_uvm_mem_error($sformatf(
        "%s has data for 'h%0h, which is beside '%s' and in no register",
        m_pss_uvm_what(write, addr, n_bytes), at, beside.name()));
      data = 0;
      return;
    end
    if (m_pss_uvm_strict) begin
      m_pss_uvm_mem_error({m_pss_uvm_what(write, addr, n_bytes),
        " is at no register or memory of a register model and in no backend, and set_strict() is on"});
      return;
    end
    foreach (m_pss_uvm_windows[i])
      if (m_pss_uvm_windows[i].first > at && m_pss_uvm_windows[i].first - at < n)
        n = int'(m_pss_uvm_windows[i].first - at);
    data &= m_pss_uvm_mask(n);
    default_access(write, at, n, data, ok);
  endtask

  // Where an access goes when no register model and no backend has its address:
  // the bus. Override it to send these accesses another way, such as through a
  // sequence of the bench. 'n_bytes' is 1 to 8, and 'addr' has any alignment.
  // The byte at 'addr' is in data[7:0]. Clear 'ok' after reporting a failure.
  virtual task default_access(input bit write, input bit [63:0] addr, input int n_bytes,
                              inout bit [63:0] data, output bit ok);
    uvm_sequencer_base seqr = m_pss_uvm_seqr;
    uvm_reg_adapter adapter = m_pss_uvm_adapter;
    int unsigned unit = 1, bus = m_pss_uvm_bus_bytes;
    bit [63:0] result = 0;
    int pos = 0;
    ok = 0;

    if (seqr == null) begin
      uvm_reg_map map;
      m_pss_uvm_find_maps();
      if (m_pss_uvm_maps.size() == 0) begin
        m_pss_uvm_mem_fatal({m_pss_uvm_what(write, addr, n_bytes),
          " has nowhere to go: no register model to use was found below the root '",
          this.get_root().get_full_name(),
          "'. Name one with use_reg_block(), or a sequencer and adapter with use_bus()",
          m_pss_uvm_unusable});
        return;
      end
      if (m_pss_uvm_maps.size() > 1) begin
        m_pss_uvm_mem_error({m_pss_uvm_what(write, addr, n_bytes),
          " is at no register, and several maps could take it:", m_pss_uvm_list(m_pss_uvm_maps),
          ". Name one with use_reg_block(), or a sequencer and adapter with use_bus()"});
        return;
      end
      map = m_pss_uvm_maps[0];
      if (map.get_endian() != UVM_LITTLE_ENDIAN) begin
        m_pss_uvm_mem_error({m_pss_uvm_what(write, addr, n_bytes),
          " is at no register, and the map '", map.get_full_name(),
          "' is not little-endian. Give a sequencer and adapter with use_bus()"});
        return;
      end
      seqr = map.get_sequencer();
      adapter = map.get_adapter();
      unit = map.get_addr_unit_bytes();
      bus = map.get_n_bytes();
    end

    ok = 1;
    while (ok && pos < n_bytes) begin
      int n = m_pss_uvm_aligned(addr + pos, n_bytes - pos, bus);
      bit [63:0] part = data >> (8 * pos);
      m_pss_uvm_bus(write, addr + pos, n, unit, seqr, adapter, part, ok);
      if (ok) result |= (part & m_pss_uvm_mask(n)) << (8 * pos);
      pos += n;
    end
    if (!write) data = result;
  endtask

  // The largest aligned transfer at 'addr' of up to 'n' and 'widest' bytes.
  local function int m_pss_uvm_aligned(bit [63:0] addr, int n, int unsigned widest);
    int size = widest;
    while (size > n || addr % size != 0) size /= 2;
    return size;
  endfunction

  local function pss_uvm_mem_window m_pss_uvm_window_at(bit [63:0] addr);
    foreach (m_pss_uvm_windows[i])
      if (addr inside {[m_pss_uvm_windows[i].first : m_pss_uvm_windows[i].last]})
        return m_pss_uvm_windows[i];
    return null;
  endfunction

  // One access of a backend, of up to 'n' bytes; sets 'n' to how many it was.
  local task m_pss_uvm_backend(input bit write, input pss_uvm_mem_window window,
                               input bit [63:0] addr, inout int n, inout bit [63:0] data);
    bit [63:0] offset = addr - window.first;
    if (window.last - addr < n) n = int'(window.last - addr) + 1;
    n = m_pss_uvm_aligned(offset, n, 8);
    if (write) window.backend.poke(offset, n, data & m_pss_uvm_mask(n));
    else window.backend.peek(offset, n, data);
  endtask

  // One mem_peek() or mem_poke(): backends only, whatever a register model has.
  local task m_pss_uvm_back_door(input bit write, input bit [63:0] addr, input int size,
                                 inout bit [63:0] data);
    string name = "mem_peek";
    bit [63:0] result = 0;
    int pos = 0;
    if (write) name = "mem_poke";
    if (!(size inside {[1:8]})) begin
      m_pss_uvm_mem_error($sformatf("%s at 'h%0h of %0d bytes: the size must be 1 to 8",
                                    name, addr, size));
      pos = size;
    end
    while (pos < size) begin
      int n = size - pos;
      bit [63:0] part = data >> (8 * pos);
      pss_uvm_mem_window window = m_pss_uvm_window_at(addr + pos);
      if (window == null) begin
        m_pss_uvm_mem_error($sformatf(
          "%s of %0d bytes at 'h%0h: no backend has 'h%0h. Give one with add_backend()",
          name, size, addr, addr + pos));
        break;
      end
      m_pss_uvm_backend(write, window, addr + pos, n, part);
      result |= (part & m_pss_uvm_mask(n)) << (8 * pos);
      pos += n;
    end
    if (!write) data = result;
  endtask

  // One bus transfer, as uvm_reg_map does it.
  local task m_pss_uvm_bus(input bit write, input bit [63:0] addr, input int n,
                           input int unsigned unit, input uvm_sequencer_base seqr,
                           input uvm_reg_adapter adapter, inout bit [63:0] data, output bit ok);
    uvm_reg_bus_op op;
    uvm_sequence_item req;
    uvm_sequence_base seq;
    int lane = int'(addr % unit);
    op.kind = write ? UVM_WRITE : UVM_READ;
    op.addr = addr / unit;
    op.data = write ? uvm_reg_data_t'(data & m_pss_uvm_mask(n)) << (8 * lane) : '0;
    op.n_bits = 8 * (lane + n);
    op.byte_en = uvm_reg_byte_en_t'(((1 << n) - 1) << lane);
    op.status = UVM_IS_OK;
    ok = 0;

    req = adapter.reg2bus(op);
    if (req == null) begin
      m_pss_uvm_mem_fatal({"the adapter '", adapter.get_name(), "' returned no bus item"});
      return;
    end
    // A sequence of its own, so that parallel accesses get their own responses.
    if (adapter.parent_sequence == null) begin
      pss_uvm_bus_seq own = new;
      seq = own;
    end
    else if (!$cast(seq, adapter.parent_sequence.clone())) begin
      m_pss_uvm_mem_fatal({"cannot clone the parent sequence of the adapter '", adapter.get_name(), "'"});
      return;
    end
    seq.set_sequencer(seqr);
    req.set_sequencer(seqr);
    seq.start_item(req);
    seq.finish_item(req);
    begin
      // A pipelined driver ends the item after it has taken the next one.
      uvm_event_pool pool = req.get_event_pool();
      uvm_event #(uvm_object) ended = pool.get("end");
      ended.wait_on();
    end
    if (adapter.provides_responses) begin
      uvm_sequence_item rsp;
      seq.get_base_response(rsp, req.get_transaction_id());
      adapter.bus2reg(rsp, op);
    end
    else adapter.bus2reg(req, op);
    seqr.m_sequence_exiting(seq);

    if (!write) data = 64'(op.data >> (8 * lane));
    ok = m_pss_uvm_check(op.status, write, addr, n, {"sequencer '", seqr.get_full_name(), "'"});
  endtask

  // Sets 't' to what the register models have at 'addr', null for nothing.
  // Returns 0, after an error, when more than one has something.
  local function bit m_pss_uvm_locate(input bit [63:0] addr, input bit write,
                                      output pss_uvm_mem_target t);
    uvm_reg_map hits[$];
    t = null;
    m_pss_uvm_find_maps();
    foreach (m_pss_uvm_maps[i]) begin
      pss_uvm_mem_target found = pss_uvm_mem_target::find(m_pss_uvm_maps[i], addr, write);
      if (found == null) continue;
      hits.push_back(m_pss_uvm_maps[i]);
      t = found;
    end
    if (hits.size() <= 1) return 1;
    m_pss_uvm_mem_error({$sformatf("several maps have something at 'h%0h:", addr),
      m_pss_uvm_list(hits), ". Name one with use_reg_block()"});
    t = null;
    return 0;
  endfunction

  local function void m_pss_uvm_find_maps();
    uvm_reg_block blocks[$];
    uvm_reg_map maps[$];
    if (m_pss_uvm_maps.size() != 0 && m_pss_uvm_maps_root == this.get_root()) return;
    m_pss_uvm_maps.delete();
    m_pss_uvm_maps_root = this.get_root();
    m_pss_uvm_unusable = "";
    if (m_pss_uvm_map != null) maps.push_back(m_pss_uvm_map);
    else begin
      if (m_pss_uvm_block != null) blocks.push_back(m_pss_uvm_block);
      else uvm_reg_block::get_root_blocks(blocks);
      foreach (blocks[i]) begin
        uvm_reg_block below[$];
        blocks[i].get_maps(maps);
        blocks[i].get_blocks(below);
        foreach (below[j]) below[j].get_maps(maps);
      end
    end
    foreach (maps[i]) begin
      uvm_reg_map map = maps[i].get_root_map();
      string why = "";
      if (map inside {m_pss_uvm_maps}) continue;
      if (!map.get_parent().is_locked()) why = "its block is not locked";
      else if (map.get_sequencer() == null || map.get_adapter() == null)
        why = "it has no sequencer and adapter; see uvm_reg_map::set_sequencer()";
      else if (m_pss_uvm_block == null && m_pss_uvm_map == null && !m_pss_uvm_below_root(map.get_sequencer()))
        why = "its sequencer is not below the root";
      if (why == "") m_pss_uvm_maps.push_back(map);
      else m_pss_uvm_unusable = {m_pss_uvm_unusable, ". Not used: '", map.get_full_name(), "', ", why};
    end
  endfunction

  local function bit m_pss_uvm_below_root(uvm_component c);
    while (c != null && c != m_pss_uvm_maps_root) c = c.get_parent();
    return c != null;
  endfunction

  local function string m_pss_uvm_list(ref uvm_reg_map maps[$]);
    m_pss_uvm_list = "";
    foreach (maps[i]) begin
      if (i != 0) m_pss_uvm_list = {m_pss_uvm_list, ","};
      m_pss_uvm_list = {m_pss_uvm_list, " '", maps[i].get_full_name(), "'"};
    end
  endfunction

  local function bit [63:0] m_pss_uvm_mask(int n_bytes);
    return n_bytes >= 8 ? '1 : (64'd1 << (8 * n_bytes)) - 1;
  endfunction

  local function string m_pss_uvm_what(bit write, bit [63:0] addr, int n_bytes);
    string kind = "read";       // not ?: on literals, which pads the shorter one
    if (write) kind = "write";
    return $sformatf("the PSS %0d-bit %s at 'h%0h", 8 * n_bytes, kind, addr);
  endfunction

  local function bit m_pss_uvm_check(uvm_status_e status, bit write, bit [63:0] addr, int n,
                                     string through);
    if (status == UVM_NOT_OK)
      m_pss_uvm_mem_error({m_pss_uvm_what(write, addr, n), " failed on the bus, through ", through});
    else if (status == UVM_HAS_X)
      `uvm_warning_context("PSS_UVM",
        {m_pss_uvm_what(write, addr, n), " returned X bits, through ", through}, this.get_root())
    return status != UVM_NOT_OK;
  endfunction

  local function void m_pss_uvm_mem_error(string text);
    `uvm_error_context("PSS_UVM", text, this.get_root())
  endfunction

  local function void m_pss_uvm_mem_fatal(string text);
    `uvm_fatal_context("PSS_UVM", text, this.get_root())
  endfunction
endclass
