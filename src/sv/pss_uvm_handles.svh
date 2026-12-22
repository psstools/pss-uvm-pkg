// Internal part of pss_uvm_imp: pss_uvm_find and pss_uvm_find_s.
// BaseT provides pss_uvm_root.
class pss_uvm_handles #(type BaseT = uvm_object) extends BaseT;
  function new(string name = "");
    super.new(name);
  endfunction

  virtual function bit [63:0] pss_uvm_find_s(input string path);
    uvm_component c = this.m_pss_uvm_lookup(path);
    if (c == null) begin
      uvm_component root = this.get_root();
      string where;
      if (root == uvm_root::get()) where = "no root was given to set_root(), so it must be a full name";
      else where = $sformatf("looked below the root '%s', then for that full name", root.get_full_name());
      `uvm_fatal_context("PSS_UVM", $sformatf(
        "PSS asked for the component '%s', which does not exist: %s", path, where), root)
    end
    return pss_uvm_handle_table::to_handle(c);
  endfunction

  virtual task pss_uvm_find(output bit [63:0] status, input string path);
    status = pss_uvm_find_s(path);
  endtask
endclass
