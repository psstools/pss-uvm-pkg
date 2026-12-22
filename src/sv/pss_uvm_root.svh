// Internal part of pss_uvm_imp: the settings its other parts share, and
// component lookup by path.
class pss_uvm_root #(type BaseT = uvm_object) extends BaseT;
  local uvm_component m_pss_uvm_root;                // null: uvm_root
  local uvm_component m_pss_uvm_found[string];       // since the last set_root

  function new(string name = "");
    super.new(name);
  endfunction

  // Where this import object looks: PSS paths are tried relative to 'root'
  // first, then as full names. Without this call, only full names work.
  // Call it before creating the PSS model.
  function void set_root(uvm_component root);
    m_pss_uvm_root = root;
    m_pss_uvm_found.delete();
  endfunction

  function uvm_component get_root();
    if (m_pss_uvm_root == null) return uvm_root::get();
    return m_pss_uvm_root;
  endfunction

  // The component at 'path', or null.
  protected function uvm_component m_pss_uvm_lookup(string path);
    uvm_component c;
    if (m_pss_uvm_found.exists(path)) return m_pss_uvm_found[path];
    c = m_pss_uvm_descend(get_root(), path);
    if (c == null) c = m_pss_uvm_descend(uvm_root::get(), path);
    if (c != null) m_pss_uvm_found[path] = c;
    return c;
  endfunction

  // Not uvm_root::find: that warns about each miss, and a miss below the root
  // is normal for a full name. A component's own name may contain dots.
  local function uvm_component m_pss_uvm_descend(uvm_component from, string path);
    uvm_component c;
    if (path == "") return null;
    if (from.has_child(path)) return from.get_child(path);
    for (int i = 0; i < path.len(); i++) begin
      if (path[i] != ".") continue;
      if (i == 0 || !from.has_child(path.substr(0, i - 1))) continue;
      if (i == path.len() - 1) continue;
      c = m_pss_uvm_descend(from.get_child(path.substr(0, i - 1)),
                            path.substr(i + 1, path.len() - 1));
      if (c != null) return c;
    end
    return null;
  endfunction
endclass
