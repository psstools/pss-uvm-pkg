// Makes the values of the handles: a chandle that is not null, and another one for
// each 'n' (1, 2, ...). SystemVerilog cannot do that, a PSS tool can. The file
// for pssvm, pss_uvm_pssvm_pkg.sv, sets one; for another tool, extend this class
// and call pss_uvm_handle_table::set_maker before PSS looks up a component.
virtual class pss_uvm_handle_maker;
  pure virtual function chandle make(longint unsigned n);
endclass

// A PSS chandle for a UVM object: the same one each time the same object is
// asked for. Entries are never removed, so this is for objects that live as long
// as the simulation, such as components.
class pss_uvm_handle_table;
  local static chandle              m_handles[uvm_object];
  local static uvm_object           m_objects[chandle];
  local static longint unsigned     m_last;
  local static pss_uvm_handle_maker m_maker;

  static function void set_maker(pss_uvm_handle_maker maker);
    m_maker = maker;
  endfunction

  static function chandle to_handle(uvm_object obj);
    if (obj == null) return null;
    if (!m_handles.exists(obj)) begin
      chandle h;
      if (m_maker == null) begin
        `uvm_fatal_context("PSS_UVM", {"No handle can be made for '", obj.get_full_name(),
          "': compile pss_uvm_pssvm_pkg.sv, or call pss_uvm_handle_table::set_maker()"},
          uvm_root::get())
        return null;
      end
      m_last++;
      h = m_maker.make(m_last);
      m_handles[obj] = h;
      m_objects[h]   = obj;
    end
    return m_handles[obj];
  endfunction

  // null for null and for a chandle that is not from to_handle.
  static function uvm_object to_object(chandle handle);
    if (handle == null || !m_objects.exists(handle)) return null;
    return m_objects[handle];
  endfunction

  static function bit is_handle(chandle handle);
    return handle == null || m_objects.exists(handle);
  endfunction
endclass

// For the import tasks a bench or a generator writes: the object of type T
// that a PSS chandle refers to.
//
//   my_sequencer s = pss_uvm_handle #(my_sequencer)::get(seqr);
//
// null for a null handle. Anything else that is not a T is a fatal error.
class pss_uvm_handle #(type T = uvm_component);
  static function T get(chandle handle);
    uvm_object obj = pss_uvm_handle_table::to_object(handle);
    T result;
    if (!pss_uvm_handle_table::is_handle(handle))
      `uvm_fatal_context("PSS_UVM", $sformatf(
        "PSS passed a chandle that is not a handle from pss_uvm_find; expected one for a %s",
        $typename(T)), uvm_root::get())
    else if (obj != null && !$cast(result, obj))
      `uvm_fatal_context("PSS_UVM", $sformatf(
        "a handle refers to '%s' of type %s; expected a %s",
        obj.get_full_name(), obj.get_type_name(), $typename(T)), uvm_root::get())
    return result;
  endfunction
endclass
