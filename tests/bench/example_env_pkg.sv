// The bench of docs/user-guide.md as it is before PSS: a bus agent with a
// register model. To need no RTL, the driver also plays the copy engine.
`include "uvm_macros.svh"
package example_env_pkg;
  import uvm_pkg::*;

  class bus_xfer extends uvm_sequence_item;
    bit        write;
    bit [31:0] addr, data;
    `uvm_object_utils(bus_xfer)
    function new(string name = "bus_xfer"); super.new(name); endfunction
  endclass

  typedef uvm_sequencer #(bus_xfer) xfer_sequencer;

  // Memory from 0; registers src, dst, len and start from 'h1000.
  class copy_driver extends uvm_driver #(bus_xfer);
    `uvm_component_utils(copy_driver)
    bit        clk;
    bit [31:0] mem[bit [31:0]];        // by word address
    bit [31:0] regs[4];
    int        mem_reads;              // over the bus
    bit        broken;                 // copy one word too few
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    task run_phase(uvm_phase phase);
      fork
        forever #5 clk = !clk;
      join_none
      forever begin
        seq_item_port.get_next_item(req);
        @(posedge clk);
        if (req.addr >= 'h1000) begin
          if (req.write) regs[req.addr[3:2]] = req.data;
          else req.data = regs[req.addr[3:2]];
          if (req.write && req.addr[3:2] == 3) fork run_engine(); join_none
        end
        else if (req.write) mem[req.addr / 4] = req.data;
        else begin
          mem_reads++;
          req.data = mem[req.addr / 4];
        end
        seq_item_port.item_done();
      end
    endtask

    task run_engine();
      int n = regs[2];
      uvm_event #(uvm_object) done = uvm_event_pool::get_global("copy_done");
      wait_clocks(n);
      if (broken) n--;
      for (int i = 0; i < n; i++) mem[regs[1] / 4 + i] = mem[regs[0] / 4 + i];
      done.trigger();                  // a real bench: from the interrupt monitor
    endtask

    task wait_clocks(int n);
      repeat (n) @(posedge clk);
    endtask
  endclass

  class copy_adapter extends uvm_reg_adapter;
    `uvm_object_utils(copy_adapter)
    function new(string name = "copy_adapter"); super.new(name); endfunction
    virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
      bus_xfer it = new("it");
      it.write = rw.kind == UVM_WRITE;
      it.addr = rw.addr;
      it.data = rw.data;
      return it;
    endfunction
    virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
      bus_xfer it;
      void'($cast(it, bus_item));
      rw.kind = it.write ? UVM_WRITE : UVM_READ;
      rw.addr = it.addr;
      rw.data = it.data;
      rw.status = UVM_IS_OK;
    endfunction
  endclass

  // Writes first, first + 1, ... to n_words words from addr.
  class fill_seq extends uvm_sequence #(bus_xfer);
    `uvm_object_utils(fill_seq)
    bit [31:0] addr, first;
    int        n_words;
    function new(string name = "fill_seq"); super.new(name); endfunction
    virtual task body();
      for (int i = 0; i < n_words; i++) begin
        req = bus_xfer::type_id::create("req");
        start_item(req);
        req.write = 1;
        req.addr = addr + 4 * i;
        req.data = first + i;
        finish_item(req);
      end
    endtask
  endclass

  class word_reg extends uvm_reg;
    uvm_reg_field value;
    function new(string name); super.new(name, 32, UVM_NO_COVERAGE); endfunction
    virtual function void build();
      value = new("value");
      value.configure(this, 32, 0, "RW", 0, 0, 1, 0, 1);
    endfunction
  endclass

  class copy_reg_block extends uvm_reg_block;
    word_reg regs[4];
    function new(string name); super.new(name, UVM_NO_COVERAGE); endfunction
    virtual function void build();
      string names[4] = '{"src", "dst", "len", "start"};
      default_map = create_map("map", 'h1000, 4, UVM_LITTLE_ENDIAN);
      foreach (regs[i]) begin
        regs[i] = new(names[i]);
        regs[i].configure(this);
        regs[i].build();
        default_map.add_reg(regs[i], 4 * i);
      end
      lock_model();
    endfunction
  endclass

  class copy_env extends uvm_env;
    `uvm_component_utils(copy_env)
    xfer_sequencer  sqr;
    copy_driver     drv;
    copy_adapter    adapter;
    copy_reg_block regs;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
      sqr = new("sqr", this);
      drv = new("drv", this);
      adapter = new("adapter");
      regs = new("copy_regs");
      regs.build();
    endfunction
    function void connect_phase(uvm_phase phase);
      drv.seq_item_port.connect(sqr.seq_item_export);
      regs.default_map.set_sequencer(sqr, adapter);
      regs.default_map.set_auto_predict(1);
    endfunction
  endclass
endpackage
