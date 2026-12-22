// A PSS chandle for a UVM object: an integer, the same one each time the same
// object is asked for. 0 is null. Entries are never removed, so this is for
// objects that live as long as the simulation, such as components.
class pss_uvm_handle_table;
  local static bit [63:0] m_handles[uvm_object];
  local static uvm_object m_objects[bit [63:0]];
  local static bit [63:0] m_last;

  static function bit [63:0] to_handle(uvm_object obj);
    if (obj == null) return 0;
    if (!m_handles.exists(obj)) begin
      m_last++;
      m_handles[obj]    = m_last;
      m_objects[m_last] = obj;
    end
    return m_handles[obj];
  endfunction

  // null for 0 and for an integer that is not a handle.
  static function uvm_object to_object(bit [63:0] handle);
    if (!m_objects.exists(handle)) return null;
    return m_objects[handle];
  endfunction

  static function bit is_handle(bit [63:0] handle);
    return handle == 0 || m_objects.exists(handle);
  endfunction
endclass

// For the import tasks a bench or a generator writes: the object of type T
// that a PSS chandle refers to.
//
//   my_sequencer s = pss_uvm_handle #(my_sequencer)::get(seqr);
//
// null for a null handle. Anything else that is not a T is a fatal error.
class pss_uvm_handle #(type T = uvm_component);
  static function T get(bit [63:0] handle);
    uvm_object obj = pss_uvm_handle_table::to_object(handle);
    T result;
    if (!pss_uvm_handle_table::is_handle(handle))
      `uvm_fatal_context("PSS_UVM", $sformatf(
        "0x%0h is not a handle from pss_uvm_find; expected one for a %s",
        handle, $typename(T)), uvm_root::get())
    else if (obj != null && !$cast(result, obj))
      `uvm_fatal_context("PSS_UVM", $sformatf(
        "handle %0d refers to '%s' of type %s; expected a %s",
        handle, obj.get_full_name(), obj.get_type_name(), $typename(T)), uvm_root::get())
    return result;
  endfunction
endclass
