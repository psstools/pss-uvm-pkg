// Runs in pssvm (C engine). The first read takes longer, so they finish out of order.
module top;
  import zsp_rt_bc_pkg::*; import pssvm_pkg::*; import pssc_reg_pkg::*; import pss_top_rt_pkg::*;
  int checks, bad;
  class my_imp extends pss_top_imp_base #(pssvm_void);
    virtual task run_rd_seq(output bit [31:0] status, input addr_handle_t seqr, input bit [31:0] addr);
      $display("%0t start rd %0h", $time, addr);
      #(addr * 10) status = addr + 'h100;
      $display("%0t end   rd %0h", $time, addr);
    endtask
    virtual task check_rd(input bit [31:0] addr, input bit [31:0] data);
      checks++; if (data != addr + 'h100) bad++;
      $display("%0t check %0h: %0h", $time, addr, data);
    endtask
  endclass
  initial begin
    automatic my_imp imp = new;
    automatic pssvm_if vm = pssvm::load("b.zbc");
    automatic pss_top_exp_if t = pss_top_rt::create(vm, imp);
    t.par_a();
    $display("%s: checks=%0d bad=%0d end=%0t", (checks == 3 && bad == 0 && $time > 0) ? "PASS" : "FAIL", checks, bad, $time);
    $finish;
  end
endmodule
