// Running a PSS model from UVM with pssvm, the PSS engine of pssc. Compile after
// pssvm_uvm_pkg and pss_uvm_pkg; a bench that uses another PSS tool leaves this
// file out.
//
//   class dma_seq extends pss_uvm_host_seq #(pss_top_exp_if);
//     `uvm_object_utils(dma_seq)
//     function new(string name = "dma_seq"); super.new(name); endfunction
//     virtual task run_actions();
//       pss.copy_a();                  // an exported action of the model
//     endtask
//   endclass
//
//   vm      = pss_uvm_load("pss_top.zbc");
//   seq.pss = pss_top_rt::create(vm, imp);
//   seq.start(null);                   // in run_phase; the sequence objects
//
// An action that fails is one uvm_error, id "PSSVM", and makes seq.passed() 0.
// PSS fatal() is one uvm_fatal, id "PSS", from pss_uvm_imp. Where the run goes on
// after it (a report catcher), the action has failed and passed() is 0.
`include "uvm_macros.svh"

package pss_uvm_pssvm_pkg;
  import uvm_pkg::*;
  import pssvm_pkg::*;
  import pssvm_uvm_pkg::*;

  // The handles of UVM objects, made by the engine's converter.
  class pss_uvm_pssvm_handle_maker extends pss_uvm_pkg::pss_uvm_handle_maker;
    virtual function chandle make(longint unsigned n);
      return zsp_rt_bc_pkg::zsp_rt_bc_to_handle(n);
    endfunction
    static function bit set();
      pss_uvm_pssvm_handle_maker maker = new;
      pss_uvm_pkg::pss_uvm_handle_table::set_maker(maker);
      return 1;
    endfunction
  endclass
  // Before any process starts, so that a bench has nothing to call.
  bit pss_uvm_handles_ready = pss_uvm_pssvm_handle_maker::set();

  typedef class pss_uvm_host_seq_base;

  // Tells the running sequences of one engine which failures are theirs. It
  // reports nothing: pssvm_uvm_listener does.
  class pss_uvm_host_tracker implements pssvm_listener;
    static local pss_uvm_host_tracker all[$];
    local pssvm_if              vm;
    local pss_uvm_host_seq_base active[$];

    static function pss_uvm_host_tracker get(pssvm_if vm);
      pss_uvm_host_tracker t;
      foreach (all[i]) if (all[i].vm == vm) return all[i];
      t = new();
      t.vm = vm;
      all.push_back(t);
      vm.add_listener(pssvm_uvm_listener::get());
      vm.add_listener(t);
      return t;
    endfunction

    function void enter(pss_uvm_host_seq_base s);
      active.push_back(s);
    endfunction

    function void leave(pss_uvm_host_seq_base s);
      foreach (active[i]) if (active[i] == s) begin
        active.delete(i);
        return;
      end
    endfunction

    // The process that ran the action calls this. When no sequence owns it (an
    // action run in a fork), the failure counts for each running sequence:
    // better one too many than one missed.
    local function void failed(pssvm_event e);
      process p = process::self();
      foreach (active[i]) if (active[i].runs_in(p)) begin
        active[i].add_failure(e);
        return;
      end
      foreach (active[i]) active[i].add_failure(e);
    endfunction

    virtual function void on_error(pssvm_event e); failed(e); endfunction
    virtual function void on_fatal(pssvm_event e); failed(e); endfunction
  endclass

  // What does not depend on the model; extend pss_uvm_host_seq instead.
  virtual class pss_uvm_host_seq_base extends uvm_sequence;
    // The PSS failures of the last run, "<action>: <file>:<line>: <message>".
    string failures[$];

    local bit                  finished;
    local process              proc;
    local uvm_phase            objected;
    local pss_uvm_host_tracker tracker;

    function new(string name = "");
      super.new(name);
    endfunction

    // 1 once the sequence has run to its end and no PSS action failed. A
    // uvm_error of the bench does not count here.
    function bit passed();
      return finished && failures.size() == 0;
    endfunction

    // The engine that runs the model; null if there is no model.
    pure virtual function pssvm_if get_vm();
    pure virtual task run_actions();

    virtual task body();
      pssvm_if vm = get_vm();
      finished = 0;
      failures.delete();
      if (vm == null) begin
        `uvm_fatal("PSS_UVM", {"Sequence '", get_name(), "' has no PSS model. Set its ",
          "`pss` to what <root>_rt::create() returned (null if that failed)."})
        return;
      end
      proc = process::self();
      tracker = pss_uvm_host_tracker::get(vm);
      tracker.enter(this);
      // Started by hand, a sequence has no starting phase: hold the run phase.
      objected = get_starting_phase();
      if (objected == null)
        objected = uvm_domain::get_common_domain().find(uvm_run_phase::get());
      objected.raise_objection(this, "PSS actions");
      run_actions();
      finished = 1;
      `uvm_info("PSS_UVM", $sformatf("Sequence '%s': %s", get_name(),
        passed() ? "PSS actions passed" : $sformatf("%0d PSS failure(s)", failures.size())),
        UVM_MEDIUM)
      release_phase();
    endtask

    // UVM calls this when the sequence is killed.
    virtual function void do_kill();
      release_phase();
    endfunction

    local function void release_phase();
      if (objected == null) return;
      tracker.leave(this);
      objected.drop_objection(this, "PSS actions");
      objected = null;
    endfunction

    // For pss_uvm_host_tracker.
    function bit runs_in(process p);
      return p == proc;
    endfunction
    function void add_failure(pssvm_event e);
      failures.push_back($sformatf("%s: %s", e.action, e.located()));
    endfunction
  endclass

  // Runs exported actions of a PSS model and holds the phase meanwhile. TopT is
  // the generated <root>_exp_if. Set `pss`, then either set `action` to run one
  // action by name, or extend the class and override run_actions().
  class pss_uvm_host_seq #(type TopT) extends pss_uvm_host_seq_base;
    `uvm_object_param_utils(pss_uvm_host_seq #(TopT))
    // Not named `top`: Verilator takes that for a module `top` of the bench.
    TopT   pss;
    string action;

    function new(string name = "pss_uvm_host_seq");
      super.new(name);
    endfunction

    virtual function pssvm_if get_vm();
      if (pss == null) return null;
      return pss.vm();
    endfunction

    virtual task run_actions();
      pssvm_if vm = get_vm();
      if (action == "")
        `uvm_fatal("PSS_UVM", {"Sequence '", get_name(), "' has nothing to run. Set its ",
          "`action`, or override run_actions()."})
      else
        vm.traverse(action);
    endtask
  endclass

  // Load a PSS image, with the engine's failures reported to UVM. A second model
  // in the simulation needs a `name`. The image "" is the one of +pssvm.img.
  // The engine passes on every PSS message(), and the UVM verbosity decides what
  // is shown; +pssvm.verbosity=<0..4> makes the engine itself leave out more.
  function automatic pssvm_if pss_uvm_load(string image = "", string name = "");
    pssvm_if vm = pssvm::load_as(name, image, "verbosity=4");
    if (vm == null)
      `uvm_fatal("PSS_UVM", {"Cannot load the PSS image '", image,
        "'. The PSSVM-ERROR line above says why."})
    else
      vm.add_listener(pssvm_uvm_listener::get());
    return vm;
  endfunction
endpackage
