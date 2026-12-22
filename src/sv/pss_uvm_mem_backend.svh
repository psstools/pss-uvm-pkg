// A memory that PSS accesses reach directly, without the bus. Extend it to call
// the bench's own back door, and register it with pss_uvm_imp's add_backend():
//
//   class mem0_backend extends pss_uvm_mem_backend;
//     virtual task peek(input bit [63:0] offset, input int n_bytes, output bit [63:0] data);
//       data = agent.peek(offset, n_bytes);
//     endtask
//     ...
//
// 'offset' is from the start of the window given to add_backend(). 'n_bytes' is
// 1, 2, 4 or 8, 'offset' is a multiple of it, and the byte at 'offset' is in
// data[7:0]. A back door that cannot do an access reports that itself.
virtual class pss_uvm_mem_backend;
  pure virtual task peek(input bit [63:0] offset, input int n_bytes, output bit [63:0] data);
  pure virtual task poke(input bit [63:0] offset, input int n_bytes, input bit [63:0] data);
endclass
