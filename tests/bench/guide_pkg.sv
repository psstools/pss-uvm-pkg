// The further snippets of docs/user-guide.md, each used by a test here.
`include "uvm_macros.svh"
package guide_pkg;
  import uvm_pkg::*;
  import pss_uvm_pkg::*;
  import example_top_rt_pkg::*;
  import example_env_pkg::*;
  import example_pkg::*;

  // A back door to the memory in the driver.
  class ram_backend extends pss_uvm_mem_backend;
    copy_driver drv;
    function new(copy_driver drv); this.drv = drv; endfunction
    virtual task peek(input bit [63:0] offset, input int n_bytes, output bit [63:0] data);
      data = 0;
      for (int i = 0; i < n_bytes; i++)
        data[8*i +: 8] = drv.mem[(offset + i) / 4][8*((offset + i) % 4) +: 8];
    endtask
    virtual task poke(input bit [63:0] offset, input int n_bytes, input bit [63:0] data);
      for (int i = 0; i < n_bytes; i++)
        drv.mem[(offset + i) / 4][8*((offset + i) % 4) +: 8] = data[8*i +: 8];
    endtask
  endclass

  // Memory through the back door, and nothing through a raw bus access.
  class guide_backend_test extends example_test;
    `uvm_component_utils(guide_backend_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function example_imp new_imp();
      example_imp imp = super.new_imp();
      ram_backend ram = new(env.drv);
      imp.add_backend('h0, 'h1000, ram);
      imp.set_strict();
      return imp;
    endfunction
    function void check_phase(uvm_phase phase);
      if (env.drv.mem_reads != 0) `uvm_error("CHECK", "memory was read over the bus")
    endfunction
  endclass

  // Accesses at no register and no backend: log them, then do as usual.
  class logging_imp extends example_imp;
    int count;
    function new(string name = ""); super.new(name); endfunction
    virtual task default_access(input bit write, input bit [63:0] addr, input int n_bytes,
                                inout bit [63:0] data, output bit ok);
      super.default_access(write, addr, n_bytes, data, ok);
      count++;
      `uvm_info("MEM", $sformatf("%s 'h%0h: 'h%0h", write ? "W" : "R", addr, data), UVM_HIGH)
    endtask
  endclass

  class guide_override_test extends example_test;
    `uvm_component_utils(guide_override_test)
    logging_imp imp;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function example_imp new_imp();
      bus_clock clock = new(env.drv);
      imp = new("imp");
      imp.set_root(env);
      imp.set_clock(clock);
      return imp;
    endfunction
    function void check_phase(uvm_phase phase);
      if (imp.count == 0 || imp.count != env.drv.mem_reads)
        `uvm_error("CHECK", $sformatf("%0d accesses, %0d reads", imp.count, env.drv.mem_reads))
    endfunction
  endclass

  // Settings the example leaves out.
  typedef enum {SLOW, FAST} speed_e;

  class guide_config_test extends example_test;
    `uvm_component_utils(guide_config_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function example_imp new_imp();
      example_imp imp = super.new_imp();
      uvm_config_db #(speed_e)::set(this, "env", "speed", FAST);
      imp.use_reg_block(env.regs);
      imp.use_bus(env.sqr, env.adapter);
      imp.publish_int("max_words", 8);
      imp.publish_str("sqr.label", "main bus");
      imp.add_int_type(pss_uvm_int_type #(speed_e)::get());
      if (imp.pss_uvm_cfg_int_s("", "max_words", 0) != 8
          || imp.pss_uvm_cfg_int_s("", "speed", 0) != FAST
          || imp.pss_uvm_cfg_str_s("sqr", "label", "") != "main bus")
        `uvm_error("CHECK", "a setting did not arrive")
      return imp;
    endfunction
  endclass

  // The failure the guide shows.
  class guide_failure_test extends example_test;
    `uvm_component_utils(guide_failure_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void start_of_simulation_phase(uvm_phase phase);
      super.start_of_simulation_phase(phase);
      env.drv.broken = 1;
    endfunction
  endclass
endpackage
