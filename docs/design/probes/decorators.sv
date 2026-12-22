// Decorators stacked over the import base that `pssc sv-api` generates.
// gen_pkg.sv holds that generated interface and base, copied unedited (see
// decorators.sh); uvm_object here is a stand-in, and no PSS VM runs.
package kit_pkg;
  import pssc_reg_pkg::*;
  class uvm_object; string n; function new(string name = ""); n = name; endfunction endclass

  class pss_uvm_mem_router #(type BaseT = uvm_object) extends BaseT;
    bit [31:0] m_mem[bit [63:0]];
    function new(string name = ""); super.new(name); endfunction
    virtual task write32(addr_handle_t addr, bit [31:0] data);
      m_mem[addr] = data; $display("%s: router W %0h=%0h", n, addr, data);
    endtask
    virtual task read32(addr_handle_t addr, output bit [31:0] data);
      data = m_mem[addr]; $display("%s: router R %0h=%0h", n, addr, data);
    endtask
  endclass

  class pss_uvm_handles #(type BaseT = uvm_object) extends BaseT;
    function new(string name = ""); super.new(name); endfunction
    virtual function addr_handle_t pss_uvm_find_s(input string path);
      $display("%s: find %s", n, path); return 7;
    endfunction
  endclass
endpackage

// What a generator (psslift) would write: also a decorator.
package lifted_pkg;
  import pssc_reg_pkg::*; import kit_pkg::*;
  class my_seqs_imp #(type BaseT = uvm_object) extends BaseT;
    function new(string name = ""); super.new(name); endfunction
    virtual task run_my_seq(input addr_handle_t seqr, input bit [31:0] v1, input bit [31:0] v2);
      #5 $display("%s: seq on %0d v1=%0h v2=%0h t=%0t", this.n, seqr, v1, v2, $time);
    endtask
  endclass
endpackage

module top;
  import pssc_reg_pkg::*; import kit_pkg::*; import lifted_pkg::*; import gen_pkg::*;

  // Generated base innermost, decorators over it.
  typedef my_seqs_imp #(pss_uvm_handles #(pss_uvm_mem_router #(
            pss_top_imp_base #(uvm_object)))) good_t;
  // Wrong way round: the generated backstops sit on top.
  class bad_t extends pss_top_imp_base #(pss_uvm_mem_router #(uvm_object));
    function new(string name = ""); super.new(name); endfunction
  endclass

  task automatic engine(pss_top_imp_if imp);   // sees the interface only
    bit [31:0] d; addr_handle_t h;
    h = imp.pss_uvm_find_s("env.a");
    imp.write32('h8010, 'h55); imp.read32('h8010, d);
    imp.run_my_seq(h, 1, d);
  endtask

  initial begin
    automatic good_t a = new("good");
    automatic pss_uvm_mem_router #() alone = new("alone");
    automatic bad_t b = new("bad");
    engine(a);
    alone.write32(4, 5);
    $display("-- wrong order"); engine(b);
    $finish;
  end
endmodule
