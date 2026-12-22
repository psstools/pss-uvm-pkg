// Internal part of pss_uvm_imp: PSS print(), message() and fatal() as UVM
// reports with the id "PSS". They come from the component given to set_root()
// (else uvm_root), so its verbosity and report settings apply. The text arrives
// formatted. BaseT provides pss_uvm_root.
class pss_uvm_output #(type BaseT = uvm_object) extends BaseT;
  function new(string name = "");
    super.new(name);
  endfunction

  // Always shown, as in PSS.
  virtual function void pss_print(string text);
    uvm_component c = this.get_root();
    c.uvm_report_info("PSS", text, UVM_NONE);
  endfunction

  // 'level' is 0 NONE, 1 LOW, 2 MEDIUM, 3 HIGH or 4 FULL; UVM_NONE .. UVM_FULL
  // are the same steps of 100.
  virtual function void pss_message(int level, string text);
    uvm_component c = this.get_root();
    c.uvm_report_info("PSS", text, level * UVM_LOW);
  endfunction

  // Override this for a PSS fatal() that must not end the simulation. The PSS
  // action that called it fails in any case.
  virtual function void pss_fatal(int status, string text);
    uvm_component c = this.get_root();
    c.uvm_report_fatal("PSS", $sformatf("fatal (status %0d): %s", status, text));
  endfunction
endclass
