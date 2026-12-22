// Internal part of pss_uvm_imp: events of the global uvm_event_pool, and delays.
// BaseT provides pss_uvm_root.
class pss_uvm_events #(type BaseT = uvm_object) extends BaseT;
  local pss_uvm_clock m_pss_uvm_clocks[string];      // by name

  function new(string name = "");
    super.new(name);
  endfunction

  // The clock PSS counts with pss_uvm_delay_clocks(name, ...). A bench with one
  // clock needs no name: PSS then passes "".
  function void set_clock(pss_uvm_clock clock, string name = "");
    if (clock == null) m_pss_uvm_clocks.delete(name);
    else m_pss_uvm_clocks[name] = clock;
  endfunction

  virtual task pss_uvm_event_wait(output bit status, input string name, input int timeout_ns);
    uvm_event #(uvm_object) e = uvm_event_pool::get_global(name);
    if (e.is_on() || timeout_ns == 0) begin
      status = e.is_on();
      return;
    end
    if (timeout_ns < 0) begin
      e.wait_on();
      status = 1;
      return;
    end
    status = 0;
    // The outer fork keeps 'disable fork' away from the caller's other threads.
    fork
      begin
        bit triggered;       // the event may be reset again before this resumes
        fork
          begin
            e.wait_on();
            triggered = 1;
          end
          #(timeout_ns * 1ns);
        join_any
        disable fork;
        status = triggered || e.is_on();
        if (!status) e.cancel();
      end
    join
  endtask

  virtual task pss_uvm_event_trigger(input string name);
    uvm_event #(uvm_object) e = uvm_event_pool::get_global(name);
    e.trigger();
  endtask

  virtual task pss_uvm_event_reset(input string name);
    uvm_event #(uvm_object) e = uvm_event_pool::get_global(name);
    e.reset();
  endtask

  virtual task pss_uvm_delay(input int ns);
    if (ns < 0) m_pss_uvm_delay_error($sformatf("%0d ns", ns));
    else if (ns > 0) #(ns * 1ns);
  endtask

  virtual task pss_uvm_delay_clocks(input string clock, input int cycles);
    if (!m_pss_uvm_clocks.exists(clock)) begin
      string call = "set_clock(clock)";
      if (clock != "") call = {"set_clock(clock, \"", clock, "\")"};
      `uvm_fatal_context("PSS_UVM", $sformatf(
        "PSS asked for a delay of %0d cycles of clock '%s', but the bench did not set it. Call %s on the import object",
        cycles, clock, call), this.get_root())
      return;
    end
    if (cycles < 0) m_pss_uvm_delay_error($sformatf("%0d cycles", cycles));
    else if (cycles > 0) m_pss_uvm_clocks[clock].wait_cycles(cycles);
  endtask

  local function void m_pss_uvm_delay_error(string delay);
    `uvm_error_context("PSS_UVM", {"PSS asked for a delay of ", delay, ". It gets no delay"},
                       this.get_root())
  endfunction
endclass
