`include "uvm_macros.svh"
package tp; import uvm_pkg::*;
class it extends uvm_sequence_item; rand bit[31:0] addr,data; rand bit wr; bit ok=1; `uvm_object_utils(it) function new(string name="it"); super.new(name); endfunction endclass
class drv extends uvm_driver#(it); `uvm_component_utils(drv) bit[31:0] mem[bit[31:0]];
 function new(string n, uvm_component p); super.new(n,p); endfunction
 task run_phase(uvm_phase phase); forever begin seq_item_port.get_next_item(req); #10; if(req.wr) mem[req.addr]=req.data; else req.data=mem.exists(req.addr)?mem[req.addr]:32'hbad;
  $display("  DRV %s %s a=%0h d=%0h @%0t", get_full_name(), req.wr?"W":"R", req.addr, req.data, $time); seq_item_port.item_done(); end endtask endclass
class ad extends uvm_reg_adapter; `uvm_object_utils(ad) function new(string name="ad"); super.new(name); endfunction
 function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw); it i=new("ri"); i.addr=rw.addr; i.data=rw.data; i.wr=(rw.kind==UVM_WRITE); return i; endfunction
 function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw); it i; void'($cast(i,bus_item)); rw.addr=i.addr; rw.data=i.data; rw.status=UVM_IS_OK; rw.kind=i.wr?UVM_WRITE:UVM_READ; endfunction endclass
class rg extends uvm_reg; `uvm_object_utils(rg) uvm_reg_field f; function new(string name="rg"); super.new(name,32,UVM_NO_COVERAGE); endfunction
 function void build(); f=uvm_reg_field::type_id::create("f"); f.configure(this,32,0,"RW",0,0,1,1,1); endfunction endclass
class blk extends uvm_reg_block; `uvm_object_utils(blk) rg r0; function new(string name="blk"); super.new(name,UVM_NO_COVERAGE); endfunction
 function void build(); r0=rg::type_id::create("r0"); r0.configure(this); r0.build(); default_map=create_map("map",'h1000,4,UVM_LITTLE_ENDIAN); default_map.add_reg(r0,'h10); endfunction endclass
class wseq extends uvm_sequence#(it); rand bit[31:0] addr; rand int len; string tag; `uvm_object_utils_begin(wseq) `uvm_field_int(addr,UVM_ALL_ON) `uvm_field_int(len,UVM_ALL_ON) `uvm_field_string(tag,UVM_ALL_ON) `uvm_object_utils_end
 function new(string name="wseq"); super.new(name); endfunction task body(); $display("  wseq addr=%0h len=%0d tag=%s", addr,len,tag); endtask endclass
class nseq extends uvm_sequence#(it); rand bit[31:0] addr=7; `uvm_object_utils(nseq) function new(string name="nseq"); super.new(name); endfunction task body(); $display("  nseq addr=%0h", addr); endtask endclass
typedef enum {A0,B0,C0} en;
class env_c extends uvm_env; `uvm_component_utils(env_c) uvm_sequencer#(it) s; drv d; blk regs; ad a; function new(string n, uvm_component p); super.new(n,p); endfunction
 function void build_phase(uvm_phase phase); s=new("s",this); d=new("d",this); regs=blk::type_id::create("regs"); regs.configure(null,""); regs.build(); regs.lock_model(); a=new; endfunction
 function void connect_phase(uvm_phase phase); d.seq_item_port.connect(s.seq_item_export); regs.default_map.set_sequencer(s,a); endfunction endclass
class cfgo extends uvm_object; int n=5; `uvm_object_utils_begin(cfgo) `uvm_field_int(n,UVM_ALL_ON) `uvm_object_utils_end function new(string name=""); super.new(name); endfunction endclass
`ifdef CTASK
import "DPI-C" context task c_main();
export "DPI-C" task uvmx_sv_wait;
task uvmx_sv_wait(input int n); $display("  sv_wait in %0t",$time); #(n); $display("  sv_wait out %0t",$time); endtask
`endif
class tst extends uvm_test; `uvm_component_utils(tst) env_c env; function new(string n, uvm_component p); super.new(n,p); endfunction
 function void build_phase(uvm_phase phase); cfgo o=new("o"); env=new("env",this);
  uvm_config_db#(int)::set(null,"uvm_test_top.env","i",11); uvm_config_db#(int unsigned)::set(null,"*","u",12); uvm_config_db#(bit)::set(null,"*","b",1);
  uvm_config_db#(uvm_bitstream_t)::set(null,"*","bs",14); uvm_config_db#(string)::set(null,"*","st","hello"); uvm_config_db#(en)::set(null,"*","en",C0); uvm_config_db#(bit[15:0])::set(null,"*","b16",16'h55);
  uvm_config_db#(cfgo)::set(null,"*","ob",o); uvm_config_db#(uvm_object)::set(null,"*","ob2",o); endfunction
 function void cfg(string f); uvm_resource_types::rsrc_q_t q; uvm_resource_base r; int v; bit ok; ok=uvm_config_db#(int)::get(env,"",f,v);
  q=uvm_resource_pool::get().lookup_name("uvm_test_top.env",f,null,0); if(q.size()) r=uvm_resource_pool::get_highest_precedence(q);
  if(r==null) $display("cfg %s int_get=%0d none",f,ok); else $display("cfg %-4s int_get=%0d | untyped: type=%s str=%s",f,ok,r.m_value_type_name(),r.m_value_as_string()); endfunction
 task run_phase(uvm_phase phase); uvm_reg_block bl[$]; phase.raise_objection(this);
  begin uvm_root tp=uvm_root::get(); uvm_component c=tp.find("uvm_test_top.env.s"), c2=tp.find("*.env"), c3=tp.find("uvm_test_top.nope"); uvm_sequencer_base sb; $display("find %s glob=%s missing=%0d isseqr=%0d", c.get_full_name(), c2==null?"null":c2.get_full_name(), c3==null, $cast(sb,c)); end
  cfg("i");cfg("u");cfg("b");cfg("bs");cfg("st");cfg("en");cfg("b16");cfg("ob");cfg("ob2");cfg("zz");
  uvm_reg_block::get_root_blocks(bl); foreach(bl[i]) begin uvm_reg_map m[$]; bl[i].get_maps(m); foreach(m[j]) begin uvm_sequencer_base s=m[j].get_sequencer(); uvm_reg_adapter a=m[j].get_adapter();
    $display("regblk %s map %s base=%0h seqr=%s adapter=%s", bl[i].get_full_name(), m[j].get_full_name(), m[j].get_base_addr(), s==null?"-":s.get_full_name(), a==null?"-":a.get_type_name());
    begin uvm_reg r=m[j].get_reg_by_offset('h10), r2=m[j].get_reg_by_offset('h1010); uvm_status_e st; uvm_reg_data_t v; $display(" by offs 10:%0d 1010:%0d", r!=null, r2!=null); if(r==null) r=r2; r.write(st,'hcafe); r.read(st,v); $display(" rd %0h mirror %0h st %s",v,r.get_mirrored_value(),st.name()); end
    begin uvm_reg_bus_op op; uvm_sequence_item bi; uvm_sequence_base sq=new("raw"); op.kind=UVM_WRITE; op.addr='h2000; op.data='h77; op.n_bits=32; op.byte_en='1; bi=a.reg2bus(op); bi.set_sequencer(s); sq.set_sequencer(s); sq.start_item(bi); sq.finish_item(bi); a.bus2reg(bi,op); $display(" raw access at an address with no register: st=%s",op.status.name()); end
  end end
  begin uvm_factory f=uvm_factory::get(); uvm_object o; uvm_sequence_base s; string n[2]='{"wseq","nseq"}; foreach(n[i]) begin o=f.create_object_by_name(n[i],"","x"); void'($cast(s,o)); s.set_int_local("addr",'h40); s.set_string_local("tag","T"); s.start(env.s); end
   $display("registered nosuch=%0d", f.is_type_name_registered("nosuch")); end
  begin int h[uvm_object]; uvm_object bo[int]; h[env]=1; bo[1]=env; $display("handle %0d %s", h[env], bo[1].get_name()); end
`ifdef CTASK
  c_main(); $display("c_main back %0t",$time);
`endif
  phase.drop_objection(this); endtask endclass
endpackage
module top; import uvm_pkg::*; import tp::*; initial run_test("tst"); endmodule
