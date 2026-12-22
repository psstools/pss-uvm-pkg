package hp;
  import "DPI-C" __memset_chk = function chandle uvmx_i2c(input longint unsigned s, input int c, input longint unsigned n, input longint unsigned dl);
  import "DPI-C" __memmove_chk = function longint unsigned uvmx_c2i(input chandle d, input chandle s, input longint unsigned n, input longint unsigned dl);
endpackage
module top; import hp::*;
 initial begin
  automatic chandle c = uvmx_i2c(64'h1234_5678_9abc,0,0,0), d = uvmx_i2c(7,0,0,0), z = uvmx_i2c(0,0,0,0);
`ifdef ASSOC
  automatic int m[chandle]; m[c]=5; m[d]=6; $display("assoc=%0d,%0d", m[c], m[d]);
`endif
  $display("back=%0h d=%0d znull=%0d ne=%0d", uvmx_c2i(c,null,0,0), uvmx_c2i(d,null,0,0), z==null, c!=d);
  $finish; end
endmodule
