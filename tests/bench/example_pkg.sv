// The example of docs/user-guide.md: what a bench adds to run PSS.
`include "uvm_macros.svh"
package example_pkg;
  import uvm_pkg::*;
  import pss_uvm_pkg::*;
  import pss_uvm_pssvm_pkg::*;
  import example_top_rt_pkg::*;        // generated from the PSS model
  import example_env_pkg::*;

  // The import object: pss_uvm_imp, and the imports of this bench.
  class example_imp extends pss_uvm_imp #(example_top_imp_base #(uvm_object));
    function new(string name = ""); super.new(name); endfunction

    virtual task run_fill_seq(input bit [63:0] sqr, input bit [31:0] addr,
                              input int n_words, input bit [31:0] first);
      fill_seq seq = fill_seq::type_id::create("seq");
      seq.addr = addr;
      seq.n_words = n_words;
      seq.first = first;
      seq.start(pss_uvm_handle #(xfer_sequencer)::get(sqr));
    endtask
  endclass

  // The clock that PSS counts with pss_uvm_delay_clocks.
  class bus_clock extends pss_uvm_clock;
    copy_driver drv;
    function new(copy_driver drv); this.drv = drv; endfunction
    virtual task wait_cycles(int cycles); drv.wait_clocks(cycles); endtask
  endclass

  // Which actions to run.
  class copy_seq extends pss_uvm_host_seq #(example_top_exp_if);
    `uvm_object_utils(copy_seq)
    function new(string name = "copy_seq"); super.new(name); endfunction
    virtual task run_actions();
      pss.copy_a(8);
      pss.copy_twice_a();
    endtask
  endclass

  class example_test extends uvm_test;
    `uvm_component_utils(example_test)
    copy_env           env;
    example_top_exp_if pss;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    function void build_phase(uvm_phase phase);
      env = copy_env::type_id::create("env", this);
      uvm_config_db #(int)::set(this, "env", "max_words", 12);
    endfunction

    // A test that needs other settings overrides this.
    virtual function example_imp new_imp();
      example_imp imp = new("imp");
      bus_clock   clock = new(env.drv);
      imp.set_root(env);
      imp.set_clock(clock);
      return imp;
    endfunction

    // The components exist now, and PSS can look them up.
    function void start_of_simulation_phase(uvm_phase phase);
      pss = example_top_rt::create(pss_uvm_load("example_top.zbc"), new_imp());
    endfunction

    task run_phase(uvm_phase phase);
      copy_seq seq = copy_seq::type_id::create("seq");
      seq.pss = pss;
      seq.start(null);                 // it objects to the end of the phase itself
    endtask
  endclass
endpackage
