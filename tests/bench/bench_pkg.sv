// A UVM bench with two identical environments, for tests that run PSS models.
`include "uvm_macros.svh"
package bench_pkg;
  import uvm_pkg::*;
  import pss_uvm_pkg::*;

  class item extends uvm_sequence_item;
    rand bit [31:0] addr, data;
    bit [31:0] status;
    `uvm_object_utils(item)
    function new(string name = "item"); super.new(name); endfunction
  endclass

  typedef uvm_sequencer #(item) sequencer;

  class driver extends uvm_driver #(item);
    `uvm_component_utils(driver)
    int count;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_phase(uvm_phase phase);
      forever begin
        seq_item_port.get_next_item(req);
        #10 req.status = req.addr + req.data;
        count++;
        seq_item_port.item_done();
      end
    endtask
  endclass

  class agent extends uvm_agent;
    `uvm_component_utils(agent)
    sequencer sqr;
    driver    drv;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      sqr = new("sqr", this);
      drv = new("drv", this);
    endfunction
    function void connect_phase(uvm_phase phase);
      drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
  endclass

  class env extends uvm_env;
    `uvm_component_utils(env)
    bench_pkg::agent agent;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      agent = new("agent", this);
    endfunction
  endclass

  class wr_seq extends uvm_sequence #(item);
    `uvm_object_utils(wr_seq)
    rand bit [31:0] addr, data;
    bit [31:0] status;
    function new(string name = "wr_seq"); super.new(name); endfunction
    task body();
      req = item::type_id::create("req");
      start_item(req);
      req.addr = addr;
      req.data = data;
      finish_item(req);
      status = req.status;
    endtask
  endclass

  // ---- A bus with a register model, for the memory-access tests ----
  class bus_item extends uvm_sequence_item;
    bit [31:0] addr, data;
    bit [3:0]  be;
    int        n_bits;
    bit        wr, ok = 1;
    `uvm_object_utils(bus_item)
    function new(string name = "bus_item"); super.new(name); endfunction
  endclass

  typedef uvm_sequencer #(bus_item) bus_sequencer;
  typedef enum {SIMPLE, RESPONSES, PIPELINED} bus_mode_e;

  // Byte memory. An address in 'hexxx gives a bus error.
  class bus_driver extends uvm_driver #(bus_item);
    `uvm_component_utils(bus_driver)
    bus_mode_e mode;
    bit [7:0]  mem[bit [31:0]];
    int        writes, reads;
    string     log;                 // "w<addr>/<bits> r<addr>/<bits> ..."
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_phase(uvm_phase phase);
      if (mode == PIPELINED) seq_item_port.disable_auto_item_recording();
      forever begin
        bus_item it;
        seq_item_port.get_next_item(it);
        if (mode == PIPELINED) begin
          void'(begin_tr(it));
          seq_item_port.item_done();        // the result comes later
          #10 transfer(it, it);
          end_tr(it);
        end
        else if (mode == RESPONSES) begin
          bus_item rsp = new("rsp");
          #10 transfer(it, rsp);
          rsp.set_id_info(it);
          seq_item_port.item_done(rsp);
        end
        else begin
          #10 transfer(it, it);
          seq_item_port.item_done();
        end
      end
    endtask
    function void transfer(bus_item it, bus_item res);
      bit [31:0] data;
      log = {log, $sformatf("%s%0h/%0d ", it.wr ? "w" : "r", it.addr, it.n_bits)};
      if (it.wr) writes++; else reads++;
      for (int i = 0; i < 4; i++) begin
        if (!it.be[i]) continue;
        if (it.wr) mem[it.addr + i] = it.data[8*i +: 8];
        else if (mem.exists(it.addr + i)) data[8*i +: 8] = mem[it.addr + i];
      end
      if (!it.wr) res.data = data;
      res.addr = it.addr;
      res.wr = it.wr;
      res.ok = it.addr[15:12] != 'he;
    endfunction
  endclass

  class bus_adapter extends uvm_reg_adapter;
    `uvm_object_utils(bus_adapter)
    function new(string name = "bus_adapter");
      super.new(name);
      supports_byte_enable = 1;
    endfunction
    virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
      bus_item it = new("it");
      it.addr = rw.addr;
      it.data = rw.data;
      it.be = rw.byte_en;
      it.n_bits = rw.n_bits;
      it.wr = rw.kind == UVM_WRITE;
      return it;
    endfunction
    virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
      bench_pkg::bus_item it;
      void'($cast(it, bus_item));
      rw.addr = it.addr;
      rw.data = it.data;
      rw.kind = it.wr ? UVM_WRITE : UVM_READ;
      rw.status = it.ok ? UVM_IS_OK : UVM_NOT_OK;
    endfunction
  endclass

  // For a map addressed in 32-bit words, on the same byte-addressed bus.
  class word_adapter extends bus_adapter;
    `uvm_object_utils(word_adapter)
    function new(string name = "word_adapter"); super.new(name); endfunction
    virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
      bus_item it;
      void'($cast(it, super.reg2bus(rw)));
      it.addr *= 4;
      return it;
    endfunction
  endclass

  // A byte memory with a back door.
  class mem_backend extends pss_uvm_pkg::pss_uvm_mem_backend;
    bit [7:0] mem[bit [63:0]];
    string    log;                  // "w<offset>/<bytes> r<offset>/<bytes> ..."
    virtual task peek(input bit [63:0] offset, input int n_bytes, output bit [63:0] data);
      log = {log, $sformatf("r%0h/%0d ", offset, n_bytes)};
      data = '1;                    // the bytes not asked for are not used
      for (int i = 0; i < n_bytes; i++)
        data[8*i +: 8] = mem.exists(offset + i) ? mem[offset + i] : 8'h0;
    endtask
    virtual task poke(input bit [63:0] offset, input int n_bytes, input bit [63:0] data);
      log = {log, $sformatf("w%0h/%0d ", offset, n_bytes)};
      for (int i = 0; i < n_bytes; i++) mem[offset + i] = data[8*i +: 8];
    endtask
  endclass

  class simple_reg extends uvm_reg;
    uvm_reg_field f;
    function new(string name, int bits); super.new(name, bits, UVM_NO_COVERAGE); endfunction
    virtual function void build();
      f = new("f");
      f.configure(this, get_n_bits(), 0, "RW", 0, 0, 1, 1, 1);
    endfunction
  endclass

  class count_cb extends uvm_reg_cbs;
    int writes, reads;
    function new(string name = "count_cb"); super.new(name); endfunction
    virtual task pre_write(uvm_reg_item rw); writes++; endtask
    virtual task post_read(uvm_reg_item rw); reads++; endtask
  endclass

  // On a 32-bit bus, from 'h1000: ctrl 'h10, wide (64 bits) 'h20, narrow
  // (8 bits) 'h30, buffer (64 x 32 bits) 'h100; bad at 'he000.
  class reg_block extends uvm_reg_block;
    simple_reg ctrl, wide, narrow, bad;
    uvm_mem    buffer;
    bit        byte_addressing = 1;
    bit        lock = 1;            // 0: a block above will do it
    function new(string name); super.new(name, UVM_NO_COVERAGE); endfunction
    function simple_reg add(string name, int bits, uvm_reg_addr_t offset);
      add = new(name, bits);
      add.configure(this);
      add.build();
      default_map.add_reg(add, offset);
    endfunction
    virtual function void build();
      default_map = create_map("map", 'h1000, 4, UVM_LITTLE_ENDIAN, byte_addressing);
      ctrl = add("ctrl", 32, 'h10);
      wide = add("wide", 64, 'h20);
      narrow = add("narrow", 8, 'h30);
      bad = add("bad", 32, 'hd000);
      buffer = new("buffer", 64, 32);
      buffer.configure(this);
      default_map.add_mem(buffer, 'h100);
      if (lock) lock_model();
    endfunction
  endclass

  // A reg_block at 'h4000 of a map of its own.
  class outer_block extends uvm_reg_block;
    reg_block inner;
    function new(string name); super.new(name, UVM_NO_COVERAGE); endfunction
    virtual function void build();
      default_map = create_map("map", 0, 4, UVM_LITTLE_ENDIAN);
      inner = new("inner");
      inner.lock = 0;
      inner.configure(this);
      inner.build();
      default_map.add_submap(inner.default_map, 'h4000);
      lock_model();
    endfunction
  endclass

  class reg_env extends uvm_env;
    `uvm_component_utils(reg_env)
    bus_sequencer sqr;
    bus_driver    drv;
    bus_adapter   adapter;
    reg_block     regs;
    count_cb      cb;
    bit           has_model = 1;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      sqr = new("sqr", this);
      drv = new("drv", this);
      adapter = new("adapter");
      if (!has_model) return;
      regs = new({get_name(), "_regs"});
      regs.build();
      cb = new;
      uvm_reg_cb::add(regs.ctrl, cb);
    endfunction
    function void connect_phase(uvm_phase phase);
      drv.seq_item_port.connect(sqr.seq_item_export);
      if (has_model) begin
        regs.default_map.set_sequencer(sqr, adapter);
        regs.default_map.set_auto_predict(1);
      end
    endfunction
    function void set_mode(bus_mode_e mode);
      drv.mode = mode;
      adapter.provides_responses = mode == RESPONSES;
    endfunction
  endclass

  // What a sequence generator writes: a decorator that knows nothing of the
  // class it is wrapped around.
  class my_seqs_imp #(type BaseT = uvm_object) extends BaseT;
    function new(string name = ""); super.new(name); endfunction
    virtual task run_wr_seq(output bit [31:0] status, input bit [63:0] seqr,
                            input bit [31:0] addr, input bit [31:0] data);
      wr_seq seq = wr_seq::type_id::create("seq");
      sequencer s = pss_uvm_handle #(sequencer)::get(seqr);
      seq.addr = addr;
      seq.data = data;
      seq.start(s);
      status = seq.status;
    endtask
  endclass

  // The checks the models call.
  class checks_imp #(type BaseT = uvm_object) extends BaseT;
    int    checks;
    string last_name;
    function new(string name = ""); super.new(name); endfunction
    virtual task check_name(input bit [63:0] h, input string expected);
      uvm_component c = pss_uvm_handle #(uvm_component)::get(h);
      string below = {this.get_root().get_full_name(), ".", expected};
      checks++;
      last_name = c == null ? "<null>" : c.get_full_name();
      if (expected != "" && last_name != expected && last_name != below)
        `uvm_error("CHECK", $sformatf("'%s' gave '%s'", expected, last_name))
    endtask
    virtual task check_val(input bit [63:0] got, input bit [63:0] expected);
      checks++;
      if (got != expected) `uvm_error("CHECK", $sformatf("read %0h, not %0h", got, expected))
    endtask
    virtual task check_int(input string what, input int got, input int expected);
      checks++;
      if (got != expected) `uvm_error("CHECK", $sformatf("%s: %0d, not %0d", what, got, expected))
    endtask
    virtual task now_ns(output int status);
      status = int'($realtime / 1ns);
    endtask
    virtual task check_str(input string what, input string got, input string expected);
      checks++;
      if (got != expected) `uvm_error("CHECK", $sformatf("%s: '%s', not '%s'", what, got, expected))
    endtask
    virtual task check_same(input bit [63:0] a, input bit [63:0] b);
      checks++;
      if (a != b || a == 0) `uvm_error("CHECK", $sformatf("handles %0d and %0d", a, b))
    endtask
    virtual task check_status(input bit [31:0] status, input bit [31:0] expected);
      checks++;
      if (status != expected) `uvm_error("CHECK", $sformatf("status %0h, not %0h", status, expected))
    endtask
  endclass
endpackage
