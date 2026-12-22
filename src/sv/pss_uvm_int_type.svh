// A config_db value type that PSS can read as an int. The common integer types
// are known already; name any other, such as an enum, to pss_uvm_imp:
//
//   imp.add_int_type(pss_uvm_int_type #(my_mode_e)::get());
//
// T is the type given to uvm_config_db #(T)::set.
virtual class pss_uvm_int_type_base;
  // Whether 'r' holds a value of this type.
  pure virtual function bit holds(uvm_resource_base r);
  // The value of 'r', for which holds() is true.
  pure virtual function uvm_bitstream_t value(uvm_resource_base r, uvm_object accessor);
endclass

class pss_uvm_int_type #(type T = int) extends pss_uvm_int_type_base;
  local static pss_uvm_int_type #(T) m_self;

  static function pss_uvm_int_type #(T) get();
    if (m_self == null) m_self = new;
    return m_self;
  endfunction

  virtual function bit holds(uvm_resource_base r);
    uvm_resource #(T) typed;
    return $cast(typed, r);
  endfunction

  virtual function uvm_bitstream_t value(uvm_resource_base r, uvm_object accessor);
    uvm_resource #(T) typed;
    T v;
    void'($cast(typed, r));
    v = typed.read(accessor);
    return v;                          // extended by the sign of T
  endfunction
endclass
