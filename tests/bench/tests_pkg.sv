// The UVM tests, one per behaviour; test_*.py runs them by name.
`include "uvm_macros.svh"
package tests_pkg;
  import uvm_pkg::*;
  import pssvm_pkg::*;
  import pssvm_uvm_pkg::*;
  import pss_uvm_pkg::*;
  import pss_uvm_pssvm_pkg::*;
  import bench_pkg::*;
  import pss_top_rt_pkg::*;
  import plain_top_rt_pkg::*;
  import solve_top_rt_pkg::*;
  import mem_top_rt_pkg::*;
  import val_top_rt_pkg::*;
  import evt_top_rt_pkg::*;
  import host_top_rt_pkg::*;

  typedef checks_imp #(my_seqs_imp #(pss_uvm_imp #(pss_top_imp_base   #(uvm_object)))) top_imp_t;
  typedef checks_imp #(my_seqs_imp #(pss_uvm_imp #(plain_top_imp_base #(uvm_object)))) plain_imp_t;
  typedef checks_imp #(pss_uvm_imp #(solve_top_imp_base #(uvm_object))) solve_imp_t;
  typedef checks_imp #(pss_uvm_imp #(mem_top_imp_base #(uvm_object))) mem_imp_t;

  typedef checks_imp #(pss_uvm_imp #(val_top_imp_base #(uvm_object))) val_imp_t;
  typedef checks_imp #(pss_uvm_imp #(evt_top_imp_base #(uvm_object))) evt_imp_t;
  typedef checks_imp #(pss_uvm_imp #(host_top_imp_base #(uvm_object))) host_imp_t;
  typedef enum bit [2:0] {MODE_A = 1, MODE_B = 5} mode_e;

  virtual class base_test extends uvm_test;
    env env0, env1;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      env0 = new("env0", this);
      env1 = new("env1", this);
    endfunction
    // Engines in one simulation need different names.
    function pssvm_if load(string image, string name);
      pssvm_if vm = pssvm::load_as(name, image);
      if (vm == null) `uvm_fatal("BENCH", {"cannot load ", image})
      vm.add_listener(pssvm_uvm_listener::get());
      return vm;
    endfunction
    function pss_top_exp_if create_top(top_imp_t imp);
      pss_top_exp_if top = pss_top_rt::create(load("pss_top.zbc", imp.get_name()), imp);
      if (top == null) `uvm_fatal("BENCH", "pss_top was not created")
      return top;
    endfunction
    function void expect_int(string what, int got, int expected);
      if (got != expected) `uvm_error("CHECK", $sformatf("%s: %0d, not %0d", what, got, expected))
    endfunction
    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      body();
      `uvm_info("BENCH", "body finished", UVM_NONE)
      phase.drop_objection(this);
    endtask
    pure virtual task body();
  endclass

  // uvm_component_c: handles ready once the PSS component tree is built.
  class component_test extends base_test;
    `uvm_component_utils(component_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      solve_imp_t imp = new("imp");
      solve_top_exp_if top;
      imp.set_root(env0);
      top = solve_top_rt::create(load("solve_top.zbc", "vm"), imp);
      top.run_a();
      expect_int("checks", imp.checks, 3);
    endtask
  endclass

  // Relative and full names, while solving and while running.
  class find_test extends base_test;
    `uvm_component_utils(find_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      top_imp_t imp = new("imp");
      pss_top_exp_if top;
      imp.set_root(env0);
      top = create_top(imp);
      top.find_a();
      top.same_a();
      expect_int("checks", imp.checks, 5);
    endtask
  endclass

  // One path, two import objects, two components.
  class two_roots_test extends base_test;
    `uvm_component_utils(two_roots_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      top_imp_t imp0 = new("imp0"), imp1 = new("imp1");
      pss_top_exp_if top0, top1;
      imp0.set_root(env0);
      imp1.set_root(env1);
      top0 = create_top(imp0);
      top1 = create_top(imp1);
      fork
        top0.rel_a();
        top1.rel_a();
      join
      expect_int("checks", imp0.checks + imp1.checks, 2);
      if (imp0.last_name != "uvm_test_top.env0.agent.sqr") `uvm_error("CHECK", imp0.last_name)
      if (imp1.last_name != "uvm_test_top.env1.agent.sqr") `uvm_error("CHECK", imp1.last_name)
      top1.seq_a();
      expect_int("env0 items", env0.agent.drv.count, 0);
      expect_int("env1 items", env1.agent.drv.count, 1);
    endtask
  endclass

  // Nothing configured at all.
  class unconfigured_test extends base_test;
    `uvm_component_utils(unconfigured_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      plain_imp_t imp = new("imp");
      plain_top_exp_if top = plain_top_rt::create(load("plain_top.zbc", "vm"), imp);
      top.run_a();
      expect_int("checks", imp.checks, 3);
      expect_int("env0 items", env0.agent.drv.count, 1);
    endtask
  endclass

  // A sequence started on the sequencer PSS was given.
  class sequence_test extends base_test;
    `uvm_component_utils(sequence_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      top_imp_t imp = new("imp");
      pss_top_exp_if top;
      imp.set_root(env0);
      top = create_top(imp);
      top.seq_a();
      expect_int("checks", imp.checks, 1);
      expect_int("env0 items", env0.agent.drv.count, 1);
      if ($time < 10) `uvm_error("CHECK", "the sequence took no time")
    endtask
  endclass

  // Actions started at once overlap in their imports: those on two agents take
  // the time of one, and those on one sequencer share it.
  class overlap_test extends base_test;
    `uvm_component_utils(overlap_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      top_imp_t imp = new("imp");
      pss_top_exp_if top;
      int start, one;
      imp.set_root(env0);
      top = create_top(imp);
      start = $time;
      top.seq_a();
      one = $time - start;
      start = $time;
      fork
        top.seq_a();
        top.far_a();
      join
      if (one == 0) `uvm_error("CHECK", "the sequence took no time")
      expect_int("both agents took", $time - start, one);
      expect_int("env0 items", env0.agent.drv.count, 2);
      expect_int("env1 items", env1.agent.drv.count, 1);
      fork
        top.seq_a();
        top.near_a();
      join
      expect_int("env0 items", env0.agent.drv.count, 4);
      expect_int("checks", imp.checks, 5);
    endtask
  endclass

  // Expected to end in a fatal error: see test_handles.py.
  class missing_target_test extends base_test;
    `uvm_component_utils(missing_target_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      top_imp_t imp = new("imp");
      pss_top_exp_if top;
      imp.set_root(env0);
      top = create_top(imp);
      top.missing_a();
    endtask
  endclass

  class missing_solve_test extends base_test;
    `uvm_component_utils(missing_solve_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      top_imp_t imp = new("imp");       // no set_root: 'agent.sqr' is not a full name
      pss_top_exp_if top = create_top(imp);
      top.find_a();
    endtask
  endclass

  class wrong_type_test extends base_test;
    `uvm_component_utils(wrong_type_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      void'(pss_uvm_handle #(sequencer)::get(pss_uvm_handle_table::to_handle(env0)));
    endtask
  endclass

  class bad_handle_test extends base_test;
    `uvm_component_utils(bad_handle_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      if (pss_uvm_handle #(sequencer)::get(null) != null) `uvm_error("CHECK", "null is not null")
      void'(pss_uvm_handle #(sequencer)::get(
        zsp_rt_bc_pkg::zsp_rt_bc_to_handle('hdead)));
    endtask
  endclass

  // ---- Memory accesses: see test_mem_router.py ----

  // One bus with a register model, bus0; +BUS_MODE=<n> selects how it answers.
  virtual class mem_test extends base_test;
    reg_env   bus0;
    mem_imp_t imp;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      bus0 = new("bus0", this);
      imp = new("imp");
    endfunction
    function void start_of_simulation_phase(uvm_phase phase);
      int mode;
      if ($value$plusargs("BUS_MODE=%d", mode)) bus0.set_mode(bus_mode_e'(mode));
    endfunction
    function mem_top_exp_if create_mem();
      mem_top_exp_if top = mem_top_rt::create(load("mem_top.zbc", "vm"), imp);
      if (top == null) `uvm_fatal("BENCH", "mem_top was not created")
      return top;
    endfunction
    function void expect_log(reg_env bus, string expected);
      if (bus.drv.log != expected)
        `uvm_error("CHECK", $sformatf("bus had '%s', not '%s'", bus.drv.log, expected))
      bus.drv.log = "";
    endfunction
    function void expect_val(string what, bit [63:0] got, bit [63:0] expected);
      if (got != expected) `uvm_error("CHECK", $sformatf("%s: %0h, not %0h", what, got, expected))
    endfunction
  endclass

  class mem_widths_test extends mem_test;
    `uvm_component_utils(mem_widths_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      mem_top_exp_if top = create_mem();
      top.widths_a();
      expect_int("checks", imp.checks, 10);
    endtask
  endclass

  class mem_reg_test extends mem_test;
    `uvm_component_utils(mem_reg_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      mem_top_exp_if top = create_mem();
      top.reg_a();
      expect_int("checks", imp.checks, 1);
      expect_int("callback writes", bus0.cb.writes, 1);
      expect_int("callback reads", bus0.cb.reads, 1);
      expect_val("mirror", bus0.regs.ctrl.get_mirrored_value(), 'hcafe);
      expect_log(bus0, "w1010/32 r1010/32 ");
    endtask
  endclass

  // How each access is split, and which registers it reaches.
  class mem_split_test extends mem_test;
    `uvm_component_utils(mem_split_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      bit [63:0] d;
      bit [31:0] w;
      bit [7:0]  b;
      imp.write64('h1020, 64'h1122334455667788);     // one 64-bit register
      expect_val("wide", bus0.regs.wide.get_mirrored_value(), 64'h1122334455667788);
      expect_log(bus0, "w1020/32 w1024/32 ");
      imp.read32('h1024, w);
      expect_val("half of wide", w, 'h11223344);
      imp.write32('h1010, 'ha1b2c3d4);
      imp.read8('h1012, b);
      expect_val("byte of ctrl", b, 'hb2);
      bus0.drv.log = "";
      imp.write32('h1030, 'h5a);                     // 8 bits in a 32-bit word
      imp.read32('h1030, w);
      expect_val("narrow", w, 'h5a);
      expect_log(bus0, "w1030/8 r1030/8 ");
      imp.write64('h2004, 64'h1);                    // no register
      imp.write16('h2002, 16'h2);
      imp.write8('h2001, 8'h3);
      expect_log(bus0, "w2004/32 w2008/32 w2002/16 w2001/8 ");
      imp.read64('h2000, d);
      expect_val("unmapped", d, 64'h0000000100020300);
      fork                                           // bytes of one memory word
        imp.write8('h1140, 8'h11);
        imp.write8('h1141, 8'h22);
        imp.write16('h1142, 16'h4433);
      join
      imp.read32('h1140, w);
      expect_val("memory word", w, 'h44332211);
    endtask
  endclass

  // Accesses in parallel each get their own data.
  class mem_parallel_test extends mem_test;
    `uvm_component_utils(mem_parallel_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      bit [31:0] a, b;
      imp.write32('h2000, 'haaaa);
      imp.write32('h2004, 'hbbbb);
      fork
        imp.read32('h2000, a);
        imp.read32('h2004, b);
      join
      expect_val("a", a, 'haaaa);
      expect_val("b", b, 'hbbbb);
    endtask
  endclass

  // Two register models: the root picks one, and so does use_reg_block().
  class mem_select_test extends mem_test;
    `uvm_component_utils(mem_select_test)
    reg_env bus1;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      bus1 = new("bus1", this);
    endfunction
    task body();
      imp.set_root(bus1);
      imp.write32('h1010, 1);
      imp.write32('h2000, 2);
      expect_log(bus1, "w1010/32 w2000/32 ");
      imp.set_root(this);
      imp.use_reg_block(bus0.regs);
      imp.write32('h1010, 3);
      expect_log(bus0, "w1010/32 ");
      imp.use_reg_block(null, bus1.regs.default_map);
      imp.write32('h2000, 4);
      expect_log(bus1, "w2000/32 ");
      // The named bus takes what no register model has, and only that.
      imp.use_reg_block(bus0.regs);
      imp.use_bus(bus1.sqr, bus1.adapter, 2);
      imp.write32('h1010, 5);
      imp.write32('h2000, 6);
      expect_log(bus0, "w1010/32 ");
      expect_log(bus1, "w2000/16 w2002/16 ");
    endtask
  endclass

  // Two memories that overlap on the bus, each in a window of its own.
  class mem_backend_test extends mem_test;
    `uvm_component_utils(mem_backend_test)
    mem_backend a, b;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void expect_logs(string for_a, string for_b);
      if (a.log != for_a || b.log != for_b)
        `uvm_error("CHECK", $sformatf("backends had '%s' and '%s', not '%s' and '%s'",
                                      a.log, b.log, for_a, for_b))
      a.log = "";
      b.log = "";
    endfunction
    task body();
      mem_top_exp_if top = create_mem();
      bit [63:0] d;
      realtime start = $realtime;
      a = new;
      b = new;
      imp.add_backend('h4000, 'h4000, a);
      imp.add_backend('h8000, 'h4000, b);
      top.fill_a();
      expect_int("checks", imp.checks, 3);
      expect_logs("w0/4 w4/4 w8/4 wc/4 r4/4 ", "w0/4 w4/4 w8/4 wc/4 w4/2 r4/4 r8/1 ");

      imp.write64('h7ffc, 64'h1122334455667788);     // across the two windows
      expect_logs("w3ffc/4 ", "w0/4 ");
      imp.read64('h7ffc, d);
      expect_val("across", d, 64'h1122334455667788);
      imp.mem_peek(d, 'h7ffe, 5);
      expect_val("peek across", d, 40'h2233445566);
      expect_logs("r3ffc/4 r3ffe/2 ", "r0/4 r0/2 r2/1 ");
      imp.write64('h4002, 64'h1122334455667788);     // not aligned
      expect_logs("w2/2 w4/4 w8/2 ", "");
      if ($realtime != start) `uvm_error("CHECK", "backend accesses took time")
      expect_log(bus0, "");

      imp.write64('h3ffc, 64'haaaaaaaabbbbbbbb);     // the bus, then a window
      expect_logs("w0/4 ", "");
      expect_log(bus0, "w3ffc/32 ");
      imp.write64('hbffe, 64'h1);                    // a window, then the bus
      expect_logs("", "w3ffe/2 ");
      expect_log(bus0, "wc000/32 wc004/16 ");
    endtask
  endclass

  // A register or uvm_mem inside a window is still reached through its model.
  class mem_backend_reg_test extends mem_test;
    `uvm_component_utils(mem_backend_reg_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      mem_top_exp_if top = create_mem();
      mem_backend a = new;
      bit [63:0] d;
      imp.add_backend('h1000, 'h1000, a);
      imp.set_strict();                              // backends are allowed
      top.reg_a();
      expect_int("callback writes", bus0.cb.writes, 1);
      imp.write32('h1100, 7);
      expect_log(bus0, "w1010/32 r1010/32 w1100/32 ");
      imp.write64('h100c, 64'h2222222211111111);     // the backend, then ctrl
      expect_log(bus0, "w1010/32 ");
      expect_val("ctrl", bus0.regs.ctrl.get_mirrored_value(), 'h22222222);
      imp.write64('h1010, 64'h4444444433333333);     // ctrl, then the backend
      expect_log(bus0, "w1010/32 ");
      imp.read64('h1010, d);
      expect_val("both", d, 64'h4444444433333333);
      if (a.log != "wc/4 w14/4 r14/4 ")
        `uvm_error("CHECK", {"backend had '", a.log, "'"})
    endtask
  endclass

  // Backends need no register model and no bus.
  class mem_backend_only_test extends mem_test;
    `uvm_component_utils(mem_backend_only_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      bus0.has_model = 0;
    endfunction
    task body();
      mem_top_exp_if top = create_mem();
      mem_backend a = new;
      imp.add_backend(0, 'h10000, a);
      top.widths_a();
      top.reg_a();
      expect_int("checks", imp.checks, 11);
    endtask
  endclass

  // A user's class replaces one access, or everything that no model has.
  class my_write32_imp extends mem_imp_t;
    int writes;
    function new(string name = ""); super.new(name); endfunction
    virtual task write32(input bit [63:0] addr, input bit [31:0] data);
      writes++;
      super.write32(addr, data + 1);
    endtask
  endclass

  class my_route_imp extends mem_imp_t;
    bit [7:0] mem[bit [63:0]];
    string    log;
    function new(string name = ""); super.new(name); endfunction
    virtual task default_access(input bit write, input bit [63:0] addr, input int n_bytes,
                                inout bit [63:0] data, output bit ok);
      string kind = "r";
      if (write) kind = "w";
      log = {log, $sformatf("%s%0h/%0d ", kind, addr, n_bytes)};
      if (!write) data = 0;
      for (int i = 0; i < n_bytes; i++)
        if (write) mem[addr + i] = data[8*i +: 8];
        else data[8*i +: 8] = mem[addr + i];
      ok = 1;
    endtask
  endclass

  class mem_override_test extends mem_test;
    `uvm_component_utils(mem_override_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      my_write32_imp w32 = new("w32");
      my_route_imp   route = new("route");
      mem_top_exp_if top;
      bit [63:0] d;
      w32.write32('h2000, 5);
      w32.read64('h2000, d);
      expect_int("write32 calls", w32.writes, 1);
      expect_val("write32", d, 6);
      bus0.drv.log = "";

      imp = route;
      top = create_mem();
      top.widths_a();
      top.reg_a();
      expect_int("checks", imp.checks, 11);
      expect_int("callback writes", bus0.cb.writes, 1);
      foreach (bus0.drv.mem[a])
        if (a >= 'h2008) `uvm_error("CHECK", $sformatf("the bus had 'h%0h", a))
      expect_val("bus at 'h2000", bus0.drv.mem['h2000], 6);
      route.log = "";
      imp.write64('h2003, 1);                        // not split for the bus
      imp.write64('h102c, 0);                        // up to a register's bus word
      if (route.log != "w2003/8 w102c/4 ")
        `uvm_error("CHECK", {"the default route had '", route.log, "'"})
    endtask
  endclass

  // A map addressed in words: PSS addresses are still in bytes.
  class mem_word_map_test extends mem_test;
    `uvm_component_utils(mem_word_map_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      bus0.has_model = 0;
    endfunction
    task body();
      reg_block regs = new("word_regs");
      word_adapter adapter = new;
      bit [31:0] w;
      bit [63:0] d;
      regs.byte_addressing = 0;
      regs.build();
      regs.default_map.set_sequencer(bus0.sqr, adapter);
      regs.default_map.set_auto_predict(1);
      imp.write32('h4040, 'ha1b2c3d4);               // word 'h1010
      expect_val("ctrl", regs.ctrl.get_mirrored_value(), 'ha1b2c3d4);
      expect_log(bus0, "w4040/32 ");
      imp.write64('h4080, 64'h1122334455667788);
      expect_val("wide", regs.wide.get_mirrored_value(), 64'h1122334455667788);
      imp.read32('h4084, w);
      expect_val("half of wide", w, 'h11223344);
      imp.write16('h4406, 'hbeef);                   // the second word of buffer
      imp.read64('h4400, d);
      expect_val("buffer", d, 64'hbeef000000000000);
      bus0.drv.log = "";
      imp.write32('h2000, 'h44332211);               // no register
      imp.write8('h2002, 'h55);
      imp.read16('h2002, w[15:0]);
      expect_val("unmapped", w[15:0], 'h4455);
      expect_val("driver", bus0.drv.mem['h2002], 'h55);
    endtask
  endclass

  // Registers in a block below the one with the sequencer.
  class mem_sub_block_test extends mem_test;
    `uvm_component_utils(mem_sub_block_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      bus0.has_model = 0;
    endfunction
    task body();
      outer_block regs = new("outer");
      bit [31:0] w;
      regs.build();
      regs.default_map.set_sequencer(bus0.sqr, bus0.adapter);
      regs.default_map.set_auto_predict(1);
      imp.write32('h4010, 'hcafe);
      expect_val("ctrl", regs.inner.ctrl.get_mirrored_value(), 'hcafe);
      imp.write32('h4104, 'hbeef);
      imp.read32('h4104, w);
      expect_val("buffer", w, 'hbeef);
      imp.use_reg_block(regs.inner);                 // its map has the outer sequencer
      imp.write32('h4010, 'hf00d);
      expect_val("ctrl", regs.inner.ctrl.get_mirrored_value(), 'hf00d);
      expect_log(bus0, "w4010/32 w4104/32 r4104/32 w4010/32 ");
    endtask
  endclass

  // A bench without a register model.
  class mem_by_hand_test extends mem_test;
    `uvm_component_utils(mem_by_hand_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      bus0.has_model = 0;
    endfunction
    task body();
      mem_top_exp_if top = create_mem();
      imp.use_bus(bus0.sqr, bus0.adapter);
      top.widths_a();
      top.reg_a();
      expect_int("checks", imp.checks, 11);
    endtask
  endclass

  // Each of these is expected to report: +CASE=<name>.
  class mem_error_test extends mem_test;
    `uvm_component_utils(mem_error_test)
    reg_env bus1;
    string  name;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      void'($value$plusargs("CASE=%s", name));
      super.build_phase(phase);
      if (name == "no_map") bus0.has_model = 0;
      if (name inside {"several_regs", "several_bus"}) bus1 = new("bus1", this);
    endfunction
    task body();
      bit [31:0] w;
      bit [63:0] d;
      mem_backend a = new;
      case (name)
        "raw_error":     imp.write32('he100, 1);
        "reg_error":     imp.read32('he000, w);
        "several_regs":  imp.write32('h1010, 1);
        "several_bus":   imp.write32('h2000, 1);
        "strict":        begin
          imp.set_strict();
          imp.write32('h1010, 1);
          imp.write32('h1100, 1);
          imp.write32('h2000, 1);
        end
        "part_of_reg":   imp.write8('h1011, 1);
        "beside_reg":    imp.write32('h1030, 'h100);
        "no_backend":    imp.mem_poke('h1010, 1, 4);
        "past_backend":  begin
          imp.add_backend('h4000, 'h100, a);
          imp.mem_peek(d, 'h40fe, 4);
          expect_val("peek", d, 0);
        end
        "peek_size":     imp.mem_peek(d, 'h4000, 16);
        "overlap":       begin
          imp.add_backend('h4000, 'h100, a);
          imp.add_backend('h4100, 'h100, a);
          imp.add_backend('h3f00, 'h101, a);
        end
        "backend_size":  imp.add_backend(64'hffff_ffff_ffff_f000, 'h1001, a);
        "no_map":        begin
          mem_top_exp_if top = create_mem();
          `uvm_info("BENCH", "model created", UVM_NONE)
          imp.write32('h1010, 1);
        end
        "wrong_root":    begin
          imp.set_root(env0);
          imp.write32('h1010, 1);
        end
      endcase
      expect_int("bus writes", bus0.drv.writes, name inside {"raw_error", "beside_reg"} ? 1 : name == "strict" ? 2 : 0);
    endtask
  endclass

  // Configuration values: env0.agent has one of each type in the config_db.
  virtual class val_test extends base_test;
    val_imp_t imp;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      string a = "env0.agent";
      super.build_phase(phase);
      uvm_config_db #(int)::set(this, a, "f_int", -11);
      uvm_config_db #(int unsigned)::set(this, a, "f_uint", 12);
      uvm_config_db #(bit)::set(this, a, "f_bit", 1);
      uvm_config_db #(bit [15:0])::set(this, a, "f_bit16", 'h8055);
      uvm_config_db #(uvm_bitstream_t)::set(this, a, "f_bitstream", 14);
      uvm_config_db #(mode_e)::set(this, a, "f_enum", MODE_B);
      uvm_config_db #(byte)::set(this, a, "f_byte", -3);
      uvm_config_db #(longint)::set(this, a, "f_longint", -4);
      uvm_config_db #(logic [7:0])::set(this, a, "f_logic8", 'ha5);
      uvm_config_db #(string)::set(this, a, "f_str", "hello");
      uvm_config_db #(uvm_object)::set(this, a, "f_obj", this);
      uvm_config_db #(longint)::set(this, a, "f_big", 64'h1_0000_0000);
      uvm_config_db #(bit [31:0])::set(this, a, "f_high", 'hf000_0000);
      // One name, two types; and a general value beside an exact one.
      uvm_config_db #(int)::set(this, a, "f_two", 21);
      uvm_config_db #(string)::set(this, a, "f_two", "two");
      uvm_config_db #(int)::set(this, "env0.agent", "f_exact", 31);
      uvm_config_db #(int)::set(this, "env0", "f_root", 41);
      uvm_config_db #(int)::set(this, "env0.no_such", "f_scope", 51);
      imp = new("imp");
      imp.set_root(env0);
    endfunction
    function val_top_exp_if create_val();
      val_top_exp_if top = val_top_rt::create(load("val_top.zbc", "vm"), imp);
      if (top == null) `uvm_fatal("BENCH", "val_top was not created")
      return top;
    endfunction
    function void expect_str(string what, string got, string expected);
      if (got != expected) `uvm_error("CHECK", $sformatf("%s: '%s', not '%s'", what, got, expected))
    endfunction
  endclass

  class val_types_test extends val_test;
    `uvm_component_utils(val_types_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      val_top_exp_if top;
      imp.add_int_type(pss_uvm_int_type #(mode_e)::get());
      top = create_val();
      top.int_a();
      expect_int("checks", imp.checks, 11);
    endtask
  endclass

  class val_str_test extends val_test;
    `uvm_component_utils(val_str_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      val_top_exp_if top = create_val();
      top.str_a();
      expect_int("checks", imp.checks, 5);
    endtask
  endclass

  class val_missing_test extends val_test;
    `uvm_component_utils(val_missing_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      val_top_exp_if top = create_val();
      top.missing_a();
      expect_int("checks", imp.checks, 7);
    endtask
  endclass

  // Published values, one of them read while the component tree is built.
  class val_published_test extends val_test;
    `uvm_component_utils(val_published_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      val_top_exp_if top;
      imp.publish_int("ch_count", 2);
      imp.publish_int("agent.f_int", 100);
      imp.publish_str("agent.f_str", "bye");
      top = create_val();
      top.published_a();
      top.chan_a();
      expect_int("checks", imp.checks, 14);
    endtask
  endclass

  // Which value a path reaches, and strings (PSS cannot take those yet).
  class val_lookup_test extends val_test;
    `uvm_component_utils(val_lookup_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      string s;
      expect_int("full name", imp.pss_uvm_cfg_int_s("uvm_test_top.env0.agent", "f_exact", -1), 31);
      expect_int("the root", imp.pss_uvm_cfg_int_s("", "f_root", -1), 41);
      expect_int("not a component", imp.pss_uvm_cfg_int_s("no_such", "f_scope", -1), 51);
      expect_int("not a component, full",
                 imp.pss_uvm_cfg_int_s("uvm_test_top.env0.no_such", "f_scope", -1), 51);
      expect_int("not visible", imp.pss_uvm_cfg_int_s("agent.sqr", "f_exact", -1), -1);
      expect_int("bit 31", imp.pss_uvm_cfg_int_s("agent", "f_high", -1), 'hf000_0000);
      expect_int("int of two", imp.pss_uvm_cfg_int_s("agent", "f_two", -1), 21);
      expect_str("string of two", imp.pss_uvm_cfg_str_s("agent", "f_two", "none"), "two");
      expect_int("has an object", imp.pss_uvm_cfg_has_s("agent", "f_obj"), 1);
      expect_str("string", imp.pss_uvm_cfg_str_s("agent", "f_str", "none"), "hello");
      expect_str("no string", imp.pss_uvm_cfg_str_s("agent", "nope", "none"), "none");
      imp.publish_str("agent.f_str", "published");
      imp.pss_uvm_cfg_str(s, "agent", "f_str", "none");
      expect_str("published string", s, "published");
      imp.set_root(null);
      expect_int("no root", imp.pss_uvm_cfg_int_s("uvm_test_top.env0.agent", "f_exact", -1), 31);
    endtask
  endclass

  // Each of these is one error, and gives the default: +CASE=<name>.
  class val_error_test extends val_test;
    `uvm_component_utils(val_error_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      string name;
      void'($value$plusargs("CASE=%s", name));
      imp.publish_int("p_int", 1);
      imp.publish_str("p_str", "x");
      case (name)
        "int_of_str":  expect_int(name, imp.pss_uvm_cfg_int_s("agent", "f_str", 7), 7);
        "int_of_obj":  expect_int(name, imp.pss_uvm_cfg_int_s("agent", "f_obj", 7), 7);
        "int_of_enum": expect_int(name, imp.pss_uvm_cfg_int_s("agent", "f_enum", 7), 7);
        "too_big":     expect_int(name, imp.pss_uvm_cfg_int_s("agent", "f_big", 7), 7);
        "int_of_published_str": expect_int(name, imp.pss_uvm_cfg_int_s("", "p_str", 7), 7);
        "str_of_int":  expect_str(name, imp.pss_uvm_cfg_str_s("agent", "f_int", "d"), "d");
        "str_of_published_int": expect_str(name, imp.pss_uvm_cfg_str_s("", "p_int", "d"), "d");
        default:       `uvm_fatal("BENCH", {"no such case: ", name})
      endcase
    endtask
  endclass

  // Events and delays. The names are those of events.pss.
  class test_clock extends pss_uvm_clock;
    bit clk;
    int period;
    function new(int period); this.period = period; endfunction
    task run(); forever #(period / 2) clk = !clk; endtask
    virtual task wait_cycles(int cycles); repeat (cycles) @(posedge clk); endtask
  endclass

  virtual class evt_test extends base_test;
    evt_imp_t      imp;
    evt_top_exp_if top;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    // A class may set the clocks first.
    virtual function void configure(); endfunction
    task body();
      imp = new("imp");
      imp.set_root(env0);
      configure();
      top = evt_top_rt::create(load("evt_top.zbc", "vm"), imp);
      if (top == null) `uvm_fatal("BENCH", "evt_top was not created")
      run_checks();
    endtask
    pure virtual task run_checks();
    // As an interrupt handler of the bench does it.
    task trigger_at(int delay, string name);
      uvm_event #(uvm_object) e = uvm_event_pool::get_global(name);
      #(delay) e.trigger();
    endtask
    function int waiters(string name);
      uvm_event #(uvm_object) e = uvm_event_pool::get_global(name);
      return e.get_num_waiters();
    endfunction
  endclass

  class evt_wait_test extends evt_test;
    `uvm_component_utils(evt_wait_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_checks();
      fork
        trigger_at(50, "done_0");
        trigger_at(300, "done_1");
        top.waits_a();
      join
      expect_int("checks", imp.checks, 13);
      expect_int("waiters after a timeout", waiters("done_0"), 0);
    endtask
  endclass

  // PSS triggers and resets, the bench waits.
  class evt_trigger_test extends evt_test;
    `uvm_component_utils(evt_trigger_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_checks();
      uvm_event #(uvm_object) e = uvm_event_pool::get_global("go");
      int start = $time;
      int seen = -1;
      fork
        begin e.wait_on(); seen = $time - start; end
        top.trigger_a();
      join
      expect_int("seen at", seen, 40);
      expect_int("on after the reset", e.is_on(), 0);
      expect_int("checks", imp.checks, 0);
    endtask
  endclass

  // Waits in parallel end in the order of the events, one of them by a timeout.
  class evt_parallel_test extends evt_test;
    `uvm_component_utils(evt_parallel_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_checks();
      int start = $time;
      fork
        trigger_at(40, "done_0");
        trigger_at(20, "done_1");
        top.parallel_a();
      join
      expect_int("took", $time - start, 40);
      expect_int("checks", imp.checks, 6);
    endtask
  endclass

  // One PSS action triggers what another waits for.
  class evt_between_test extends evt_test;
    `uvm_component_utils(evt_between_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_checks();
      top.between_a();
      expect_int("checks", imp.checks, 2);
    endtask
  endclass

  class evt_delay_test extends evt_test;
    `uvm_component_utils(evt_delay_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual function void configure();
      test_clock fast = new(10), slow = new(100);
      imp.set_clock(fast);
      imp.set_clock(slow, "slow");
      fork
        fast.run();
        slow.run();
      join_none
    endfunction
    task run_checks();
      top.delay_a();
      expect_int("checks", imp.checks, 4);
    endtask
  endclass

  // Each of these is one report: +CASE=<name>.
  class evt_error_test extends evt_test;
    `uvm_component_utils(evt_error_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_checks();
      string     name;
      test_clock clock = new(10);
      void'($value$plusargs("CASE=%s", name));
      case (name)
        "no_clock":        top.clock_a();
        "no_named_clock":  begin imp.set_clock(clock); top.slow_clock_a(); end
        "negative_ns":     imp.pss_uvm_delay(-1);
        "negative_cycles": begin imp.set_clock(clock); imp.pss_uvm_delay_clocks("", -2); end
        default:           `uvm_fatal("BENCH", {"no such case: ", name})
      endcase
    endtask
  endclass

  class two_actions_seq extends pss_uvm_host_seq #(host_top_exp_if);
    `uvm_object_utils(two_actions_seq)
    function new(string name = "two_actions_seq"); super.new(name); endfunction
    virtual task run_actions();
      pss.pass_a();
      pss.pass_a();
    endtask
  endclass

  class fail_then_pass_seq extends pss_uvm_host_seq #(host_top_exp_if);
    `uvm_object_utils(fail_then_pass_seq)
    function new(string name = "fail_then_pass_seq"); super.new(name); endfunction
    virtual task run_actions();
      pss.fail_a();
      pss.pass_a();
    endtask
  endclass

  class forked_fail_seq extends pss_uvm_host_seq #(host_top_exp_if);
    `uvm_object_utils(forked_fail_seq)
    function new(string name = "forked_fail_seq"); super.new(name); endfunction
    virtual task run_actions();
      fork
        pss.fail_a();
        pss.pass_a();
      join
    endtask
  endclass

  class idle_seq extends pss_uvm_host_seq #(host_top_exp_if);
    `uvm_object_utils(idle_seq)
    function new(string name = "idle_seq"); super.new(name); endfunction
    virtual task run_actions(); #1000000; endtask
  endclass

  // These tests raise no objection: the sequence must. The end of the run
  // phase is checked in extract_phase.
  virtual class host_test extends uvm_test;
    typedef pss_uvm_host_seq #(host_top_exp_if) seq_t;
    host_imp_t      imp;
    host_top_exp_if top;
    int             end_ns;      // expected end of the run phase
    bit             done;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void start_of_simulation_phase(uvm_phase phase);
      imp = new("imp");
      top = host_top_rt::create(pss_uvm_load("host_top.zbc"), imp);
    endfunction
    function void expect_int(string what, int got, int expected);
      if (got != expected) `uvm_error("CHECK", $sformatf("%s: %0d, not %0d", what, got, expected))
    endfunction
    task run_phase(uvm_phase phase);
      body();
      done = 1;
    endtask
    pure virtual task body();
    function void extract_phase(uvm_phase phase);
      expect_int("run_phase completed", done, 1);
      expect_int("end of run_phase", $time, end_ns);
      if (done) `uvm_info("BENCH", "body finished", UVM_NONE)
    endfunction
  endclass

  // One action by name, then a sequence of two; one sequence object twice.
  class host_pass_test extends host_test;
    `uvm_component_utils(host_pass_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      seq_t           one = new("one");
      two_actions_seq two = new("two");
      end_ns = 400;
      one.pss = top;
      one.action = "pass_a";
      expect_int("passed before the start", one.passed(), 0);
      one.start(null);
      expect_int("one", one.passed(), 1);
      two.pss = top;
      two.start(null);
      expect_int("two", two.passed(), 1);
      one.start(null);
      expect_int("one again", one.passed(), 1);
      expect_int("checks", imp.checks, 4);
    endtask
  endclass

  // As the default sequence of a phase: the sequence has a starting phase.
  class host_default_seq_test extends host_test;
    `uvm_component_utils(host_default_seq_test)
    uvm_sequencer   sqr;
    two_actions_seq two;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase); sqr = new("sqr", this); endfunction
    function void start_of_simulation_phase(uvm_phase phase);
      super.start_of_simulation_phase(phase);
      two = new("two");
      two.pss = top;
      end_ns = 200;
      uvm_config_db #(uvm_sequence_base)::set(this, "sqr.main_phase", "default_sequence", two);
    endfunction
    task body(); endtask
    function void check_phase(uvm_phase phase); expect_int("two", two.passed(), 1); endfunction
  endclass

  // Each has one report: +CASE=<name>.
  class pss_fatal_demoter extends uvm_report_catcher;
    function new(string name = "pss_fatal_demoter"); super.new(name); endfunction
    virtual function action_e catch();
      if (get_severity() == UVM_FATAL && get_id() == "PSS") set_severity(UVM_WARNING);
      return THROW;
    endfunction
  endclass

  // A PSS fatal() that does not end the simulation.
  class go_on_imp extends host_imp_t;
    function new(string name = ""); super.new(name); endfunction
    virtual function void pss_fatal(int status, string text);
      `uvm_error("PSS", $sformatf("fatal (status %0d): %s", status, text))
    endfunction
  endclass

  class host_fail_test extends host_test;
    `uvm_component_utils(host_fail_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_seq(seq_t s, int failures);
      s.pss = top;
      s.start(null);
      expect_int("failures", s.failures.size(), failures);
      expect_int("passed", s.passed(), failures == 0);
    endtask
    task body();
      string             name;
      seq_t              by_name = new("by_name"), other = new("other");
      fail_then_pass_seq in_turn = new("in_turn");
      forked_fail_seq    forked = new("forked");
      void'($value$plusargs("CASE=%s", name));
      end_ns = 10;
      case (name)
        "by_name": begin
          by_name.action = "fail_a";
          run_seq(by_name, 1);
        end
        // The later action that passes does not hide the failure.
        "in_turn": begin end_ns = 110; run_seq(in_turn, 1); end
        // (Actions started at once overlap: the run ends with the longer one.)
        "forked":  begin end_ns = 100; run_seq(forked, 1); end
        // A bench that added the listener itself still gets one report.
        "listener_twice": begin
          pssvm_if vm = top.vm();
          vm.add_listener(pssvm_uvm_listener::get());
          by_name.action = "fail_a";
          run_seq(by_name, 1);
        end
        // Two sequences at once: the failure is of the one that ran the action.
        "parallel": begin
          end_ns = 100;
          by_name.action = "fail_a";
          other.action = "pass_a";
          fork
            run_seq(by_name, 1);
            run_seq(other, 0);
          join
        end
        "bench_error": begin
          by_name.action = "bench_fail_a";
          run_seq(by_name, 0);
        end
        "bench_error_catcher": begin
          void'(pssvm_report_catcher::install());
          by_name.action = "bench_fail_a";
          run_seq(by_name, 0);
        end
        "unknown": begin
          end_ns = 0;
          by_name.action = "nothing_a";
          run_seq(by_name, 1);
        end
        "fatal":     begin end_ns = 0; by_name.action = "fatal_a"; run_seq(by_name, 1); end
        "fatal_catcher": begin
          void'(pssvm_report_catcher::install());
          end_ns = 0;
          by_name.action = "fatal_a";
          run_seq(by_name, 1);
        end
        // The bench lets the run go on after a PSS fatal(): the sequence still fails.
        "fatal_demoted": begin
          pss_fatal_demoter demoter = new("demoter");
          uvm_report_cb::add(null, demoter);
          end_ns = 0;
          by_name.action = "fatal_a";
          run_seq(by_name, 1);
        end
        "fatal_override": begin
          go_on_imp go_on = new("go_on");
          top = host_top_rt::create(pss_uvm_load("host_top.zbc", "go_on"), go_on);
          end_ns = 0;
          by_name.action = "fatal_a";
          run_seq(by_name, 1);
        end
        "no_action": run_seq(by_name, 0);
        "no_top":    by_name.start(null);
        "bad_image": void'(pss_uvm_load("nothing.zbc", "other"));
        "bad_config": void'(pss_uvm_load("bad_top.zbc", "other"));
        default:     `uvm_fatal("BENCH", {"no such case: ", name})
      endcase
    endtask
  endclass

  // PSS output comes from the component `model`, whose own verbosity is
  // +MODEL_VERBOSITY=<n> if given. "created" marks the return of create().
  class host_output_test extends host_test;
    `uvm_component_utils(host_output_test)
    env model;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      int verbosity;
      model = new("model", this);
      if ($value$plusargs("MODEL_VERBOSITY=%d", verbosity))
        model.set_report_verbosity_level(verbosity);
    endfunction
    function void start_of_simulation_phase(uvm_phase phase);
      imp = new("imp");
      imp.set_root(model);
      top = host_top_rt::create(pss_uvm_load("host_top.zbc"), imp);
      `uvm_info("BENCH", "created", UVM_NONE)
    endfunction
    task body();
      seq_t s = new("s");
      s.pss = top;
      s.action = "output_a";
      s.start(null);
      expect_int("passed", s.passed(), 1);
    endtask
  endclass

  // A killed sequence lets the phase end, and has not passed.
  class host_kill_test extends host_test;
    `uvm_component_utils(host_kill_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task body();
      idle_seq s = new("s");
      end_ns = 50;
      s.pss = top;
      fork
        s.start(null);
        begin #50; s.kill(); end
      join
      expect_int("passed", s.passed(), 0);
    endtask
  endclass
endpackage
