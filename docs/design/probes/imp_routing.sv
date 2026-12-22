// Shape check: routing is state of the import object, one per PSS instance.
// `*_gen` stands in for what `pssc sv-api` generates.
package gen_pkg;
  typedef bit [63:0] addr_handle_t;
  interface class pss_mem_if;
    pure virtual task write32(addr_handle_t addr, bit [31:0] data);
    pure virtual task read32 (addr_handle_t addr, output bit [31:0] data);
  endclass
  interface class top_imp_if extends pss_mem_if;
    pure virtual task run_my_seq(input addr_handle_t seqr, input bit [31:0] v1);
  endclass
  class void_c; function new(string name = ""); endfunction endclass
  virtual class top_imp_base #(type BaseT = void_c) extends BaseT implements top_imp_if;
    function new(string name = ""); super.new(name); endfunction
    virtual task write32(addr_handle_t addr, bit [31:0] data); $display("backstop"); endtask
    virtual task read32(addr_handle_t addr, output bit [31:0] data); $display("backstop"); data = 0; endtask
    virtual task run_my_seq(input addr_handle_t seqr, input bit [31:0] v1); $display("backstop"); endtask
  endclass
endpackage

package pss_uvm_core;
  virtual class mem_backend;
    pure virtual task write32(bit [63:0] offs, bit [31:0] data);
    pure virtual task read32 (bit [63:0] offs, output bit [31:0] data);
  endclass
  // Tool-independent: implements the memory API's behaviour.
  class mem_router;
    protected bit [63:0]  m_base[$], m_size[$];
    protected mem_backend m_be[$];
    mem_backend dflt;                          // the bus, by default
    function void add_backend(bit [63:0] base, bit [63:0] size, mem_backend be);
      m_base.push_back(base); m_size.push_back(size); m_be.push_back(be);
    endfunction
    protected function mem_backend at(bit [63:0] a, output bit [63:0] o);
      foreach (m_be[i]) if (a >= m_base[i] && a - m_base[i] < m_size[i]) begin o = a - m_base[i]; return m_be[i]; end
      o = a; return dflt;
    endfunction
    virtual task write32(bit [63:0] a, bit [31:0] d); bit [63:0] o; mem_backend b = at(a, o); b.write32(o, d); endtask
    virtual task read32(bit [63:0] a, output bit [31:0] d); bit [63:0] o; mem_backend b = at(a, o); b.read32(o, d); endtask
  endclass
  // The binding: a mixin over the generated import base.
  virtual class pss_uvm_imp #(type BASE) extends BASE;
    mem_router mem;
    function new(string name = ""); super.new(name); mem = new; endfunction
    virtual task write32(bit [63:0] addr, bit [31:0] data); mem.write32(addr, data); endtask
    virtual task read32(bit [63:0] addr, output bit [31:0] data); mem.read32(addr, data); endtask
  endclass
endpackage

module top;
  import gen_pkg::*; import pss_uvm_core::*;
  class be_c extends mem_backend;
    string n; bit [31:0] m[bit [63:0]];
    function new(string n); this.n = n; endfunction
    virtual task write32(bit [63:0] offs, bit [31:0] data); m[offs] = data; $display("%s W %0h=%0h", n, offs, data); endtask
    virtual task read32(bit [63:0] offs, output bit [31:0] data); data = m[offs]; $display("%s R %0h=%0h", n, offs, data); endtask
  endclass
  class my_imp extends pss_uvm_imp #(top_imp_base #(void_c));
    function new(string name = ""); super.new(name); endfunction
    virtual task run_my_seq(input addr_handle_t seqr, input bit [31:0] v1); $display("seq on %0d v1=%0h", seqr, v1); endtask
  endclass
  // As the engine does: only the interface is visible.
  task automatic engine(top_imp_if imp); bit [31:0] d;
    imp.write32('h8010, 'h55); imp.read32('h8010, d); imp.write32('h20, 'h66); imp.run_my_seq(3, 'h77);
  endtask
  initial begin
    automatic my_imp a = new("a"), b = new("b");
    automatic be_c bus = new("bus"), m0 = new("m0"), m1 = new("m1");
    a.mem.dflt = bus; b.mem.dflt = bus;
    a.mem.add_backend('h8000, 'h8000, m0);     // same address, different place
    b.mem.add_backend('h8000, 'h8000, m1);
    engine(a); engine(b); $finish;
  end
endmodule
