// A clock PSS can count (pss_uvm_delay_clocks). Extend it around the bench's own
// interface and give the object to pss_uvm_imp::set_clock:
//
//   class bus_clock extends pss_uvm_clock;
//     virtual bus_if vif;
//     virtual task wait_cycles(int cycles);
//       repeat (cycles) @(posedge vif.clk);
//     endtask
//   endclass
virtual class pss_uvm_clock;
  // Return after 'cycles' cycles, 1 or more. Several calls can be active at once.
  pure virtual task wait_cycles(int cycles);
endclass
