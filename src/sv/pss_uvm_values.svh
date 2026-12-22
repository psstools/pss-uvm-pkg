// Internal part of pss_uvm_imp: configuration values, published by the bench or
// from the uvm_config_db. BaseT provides pss_uvm_root.
class pss_uvm_values #(type BaseT = uvm_object) extends BaseT;
  local int                   m_pss_uvm_ints[string];    // by published name
  local string                m_pss_uvm_strs[string];
  local pss_uvm_int_type_base m_pss_uvm_int_types[$];

  function new(string name = "");
    super.new(name);
    add_int_type(pss_uvm_int_type #(int)::get());
    add_int_type(pss_uvm_int_type #(int unsigned)::get());
    add_int_type(pss_uvm_int_type #(bit)::get());
    add_int_type(pss_uvm_int_type #(logic)::get());
    add_int_type(pss_uvm_int_type #(byte)::get());
    add_int_type(pss_uvm_int_type #(byte unsigned)::get());
    add_int_type(pss_uvm_int_type #(shortint)::get());
    add_int_type(pss_uvm_int_type #(shortint unsigned)::get());
    add_int_type(pss_uvm_int_type #(longint)::get());
    add_int_type(pss_uvm_int_type #(longint unsigned)::get());
    add_int_type(pss_uvm_int_type #(integer)::get());
    add_int_type(pss_uvm_int_type #(bit [7:0])::get());
    add_int_type(pss_uvm_int_type #(bit [15:0])::get());
    add_int_type(pss_uvm_int_type #(bit [31:0])::get());
    add_int_type(pss_uvm_int_type #(bit [63:0])::get());
    add_int_type(pss_uvm_int_type #(logic [7:0])::get());
    add_int_type(pss_uvm_int_type #(logic [15:0])::get());
    add_int_type(pss_uvm_int_type #(logic [31:0])::get());
    add_int_type(pss_uvm_int_type #(logic [63:0])::get());
    add_int_type(pss_uvm_int_type #(uvm_bitstream_t)::get());
    add_int_type(pss_uvm_int_type #(uvm_integral_t)::get());
  endfunction

  // Give PSS a value that is not in the config_db, or replace one that is.
  // 'name' is the path and the field PSS asks for, joined by a dot, or the
  // field alone where the path is "". It is compared as text: PSS must use the
  // same path. A value read in init_down or init_up must be published before
  // the PSS model is created.
  function void publish_int(string name, int value);
    m_pss_uvm_strs.delete(name);
    m_pss_uvm_ints[name] = value;
  endfunction

  function void publish_str(string name, string value);
    m_pss_uvm_ints.delete(name);
    m_pss_uvm_strs[name] = value;
  endfunction

  // Let PSS read config_db values of one more type as an int.
  function void add_int_type(pss_uvm_int_type_base int_type);
    m_pss_uvm_int_types.push_back(int_type);
  endfunction

  virtual function int pss_uvm_cfg_int_s(input string path, input string field, input int dflt);
    string name = m_pss_uvm_cfg_name(path, field);
    uvm_resource_types::rsrc_q_t all, usable = new;
    uvm_resource_base r;
    if (m_pss_uvm_ints.exists(name)) return m_pss_uvm_ints[name];
    if (m_pss_uvm_strs.exists(name)) begin
      m_pss_uvm_cfg_error(path, field, "an int", "was published as a string");
      return dflt;
    end
    all = m_pss_uvm_cfg_lookup(path, field);
    if (all.size() == 0) return dflt;
    for (int i = 0; i < all.size(); i++)
      if (m_pss_uvm_int_type_of(all.get(i)) != null) usable.push_back(all.get(i));
    if (usable.size() == 0) begin
      r = uvm_resource_pool::get_highest_precedence(all);
      m_pss_uvm_cfg_error(path, field, "an int", {"is in the config_db as ", r.convert2string(),
        "; for an enum or another integer type, call add_int_type()"});
      return dflt;
    end
    r = uvm_resource_pool::get_highest_precedence(usable);
    begin
      pss_uvm_int_type_base t = m_pss_uvm_int_type_of(r);
      uvm_bitstream_t v = t.value(r, this.get_root());
      int             as_int = v[31:0];
      uvm_bitstream_t as_signed = as_int, as_unsigned = v[31:0];
      // 32 bits of either sign: PSS may hold the result in a bit[32].
      if (v !== as_signed && v !== as_unsigned || $isunknown(v)) begin
        m_pss_uvm_cfg_error(path, field, "an int", {"does not fit 32 bits: ", r.convert2string()});
        return dflt;
      end
      return as_int;
    end
  endfunction

  virtual function string pss_uvm_cfg_str_s(input string path, input string field, input string dflt);
    string name = m_pss_uvm_cfg_name(path, field);
    uvm_resource_types::rsrc_q_t all, usable = new;
    uvm_resource #(string) typed;
    uvm_resource_base r;
    if (m_pss_uvm_strs.exists(name)) return m_pss_uvm_strs[name];
    if (m_pss_uvm_ints.exists(name)) begin
      m_pss_uvm_cfg_error(path, field, "a string", "was published as an int");
      return dflt;
    end
    all = m_pss_uvm_cfg_lookup(path, field);
    if (all.size() == 0) return dflt;
    for (int i = 0; i < all.size(); i++)
      if ($cast(typed, all.get(i))) usable.push_back(all.get(i));
    if (usable.size() == 0) begin
      r = uvm_resource_pool::get_highest_precedence(all);
      m_pss_uvm_cfg_error(path, field, "a string", {"is in the config_db as ", r.convert2string()});
      return dflt;
    end
    void'($cast(typed, uvm_resource_pool::get_highest_precedence(usable)));
    return typed.read(this.get_root());
  endfunction

  virtual function bit pss_uvm_cfg_has_s(input string path, input string field);
    string name = m_pss_uvm_cfg_name(path, field);
    uvm_resource_types::rsrc_q_t all;
    if (m_pss_uvm_ints.exists(name) || m_pss_uvm_strs.exists(name)) return 1;
    all = m_pss_uvm_cfg_lookup(path, field);
    return all.size() != 0;
  endfunction

  virtual task pss_uvm_cfg_int(output int status, input string path, input string field, input int dflt);
    status = pss_uvm_cfg_int_s(path, field, dflt);
  endtask

  virtual task pss_uvm_cfg_str(output string status, input string path, input string field, input string dflt);
    status = pss_uvm_cfg_str_s(path, field, dflt);
  endtask

  virtual task pss_uvm_cfg_has(output bit status, input string path, input string field);
    status = pss_uvm_cfg_has_s(path, field);
  endtask

  local function string m_pss_uvm_cfg_name(string path, string field);
    if (path == "") return field;
    return {path, ".", field};
  endfunction

  // Every value set for 'field' that the component at 'path' can see, of any
  // type: uvm_config_db #(int)::get finds only what was set as exactly int.
  local function uvm_resource_types::rsrc_q_t m_pss_uvm_cfg_lookup(string path, string field);
    uvm_resource_pool pool = uvm_resource_pool::get();
    return pool.lookup_name(m_pss_uvm_cfg_scope(path), field, null, 0);
  endfunction

  // The full name 'path' stands for. A config_db scope need not be a component:
  // then the longest leading part that is one decides, and if there is none the
  // path is relative to the root.
  local function string m_pss_uvm_cfg_scope(string path);
    uvm_component root = this.get_root();
    if (path == "") return root.get_full_name();
    for (int n = path.len(); n > 0; n--) begin
      uvm_component c;
      if (n < path.len() && path[n] != ".") continue;
      c = this.m_pss_uvm_lookup(path.substr(0, n - 1));
      if (c == null) continue;
      if (n == path.len()) return c.get_full_name();
      return {c.get_full_name(), path.substr(n, path.len() - 1)};
    end
    if (root.get_full_name() == "") return path;
    return {root.get_full_name(), ".", path};
  endfunction

  local function pss_uvm_int_type_base m_pss_uvm_int_type_of(uvm_resource_base r);
    foreach (m_pss_uvm_int_types[i])
      if (m_pss_uvm_int_types[i].holds(r)) return m_pss_uvm_int_types[i];
    return null;
  endfunction

  local function void m_pss_uvm_cfg_error(string path, string field, string kind, string why);
    `uvm_error_context("PSS_UVM", $sformatf(
      "PSS asked for the configuration value '%s' of '%s' as %s, but it %s. PSS gets the default",
      field, m_pss_uvm_cfg_scope(path), kind, why), this.get_root())
  endfunction
endclass
