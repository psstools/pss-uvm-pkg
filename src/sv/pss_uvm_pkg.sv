// The UVM side of pss_uvm_pkg.pss. Compile after uvm_pkg.
//
// A bench applies one class, pss_uvm_imp, over the import base generated for
// its PSS model; see pss_uvm_imp.svh. This package depends on uvm_pkg only: it
// works with any PSS tool that calls the imports as SystemVerilog methods.
`include "uvm_macros.svh"

package pss_uvm_pkg;
  timeunit 1ns;            // PSS gives times in ns, whatever unit the bench uses
  timeprecision 1ns;

  import uvm_pkg::*;

  `include "pss_uvm_handle_table.svh"
  `include "pss_uvm_root.svh"
  `include "pss_uvm_mem_backend.svh"
  `include "pss_uvm_mem_router.svh"
  `include "pss_uvm_handles.svh"
  `include "pss_uvm_int_type.svh"
  `include "pss_uvm_values.svh"
  `include "pss_uvm_clock.svh"
  `include "pss_uvm_events.svh"
  `include "pss_uvm_output.svh"
  `include "pss_uvm_imp.svh"
endpackage
