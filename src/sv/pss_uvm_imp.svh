// The bench side of the whole pss_uvm API. Apply it over the import base
// generated for the PSS model, configure it, then create the model:
//
//   typedef pss_uvm_imp #(pss_top_imp_base #(uvm_object)) imp_t;
//   imp_t imp = new("imp");
//   imp.set_root(env);
//   top = pss_top_rt::create(vm, imp);
//
// Every setting is optional and belongs to this object, so each PSS model in a
// bench has its own. Create the model once the UVM components exist (from
// end_of_elaboration on): its component lookups run inside create().
//
// The bench's own imports go in a class that extends this one. To replace a
// behaviour, override its method there.
class pss_uvm_imp #(type BaseT = uvm_object) extends
    pss_uvm_output #(pss_uvm_events #(pss_uvm_values #(pss_uvm_handles #(
        pss_uvm_mem_router #(pss_uvm_root #(BaseT))))));
  function new(string name = "");
    super.new(name);
  endfunction
endclass
