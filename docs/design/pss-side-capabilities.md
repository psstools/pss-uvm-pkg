# What pss_uvm_pkg should expose to PSS: research

2026-12-21. Research and a proposal; nothing here is implemented.

Sources: the wb_dma UVM bench (`/packets/pss-hands-on/pss-bench-up-setup`),
psslift (`/packets/psstools/psslift-setup`), the hand-written PSS glue in
`pss-registers-up-setup`, the PSS 3.0 LRM, and the probes in
[probes/](probes/).

Each claim about behaviour is marked **[probed]** (I ran it), **[read]** (from
source or the LRM) or **[proposed]**.

## 1. Summary

1. **Running a sequence** is one typed import per sequence. A generator such as
   psslift writes both sides: the PSS import, and the UVM task that creates,
   randomizes and starts the sequence. This package supplies the handle that is
   passed, not a sequence API (§4).
2. **Handles also work for C-only tools.** What a solve-first tool rules out is
   *solve-time* lookup, not handles. Look the component up in the `exec body`
   with a target import. A string-only API is then a convenience, not a
   separate architecture.
3. **The register sequencer can be found generically.** UVM's register model
   records the sequencer and adapter for each map. No custom code is needed when
   the bench has a register model that is connected to a sequencer.
4. **Config values are only partly generic.** Scalars and strings in
   `uvm_config_db` are. Fields of a config object are not, and that is where
   this bench keeps them. It needs a small "publish a value" hook.
5. **Also worth having:** memory backdoor access, named events and delays, which
   the bench depends on, and PSS messages as UVM reports.
6. **A bench uses one class, `pss_uvm_imp`.** It implements all of the package's
   part of the import API over the generated base. Inside, it is a stack of
   decorators, one per topic; that is an implementation detail (§8).

## 2. What the bench needs

Counts are from `bench/` in pss-bench-up-setup **[read]**.

| Need | Evidence | Generic? |
|---|---|---|
| Start a virtual sequence on `null` | 39 of 63 `.start()` calls | Yes, but the sequence needs its `env` set first |
| Start a sequence on an agent's sequencer | 24 of 63, 22 of them on `m_hs.m_seqr` | Lookup yes, arguments no |
| Register access | `regs.bank[...]` 176 times, all through the RAL | Yes (§5) |
| Memory backdoor | `peek` 48, `poke` 28 | Interface yes, implementation custom |
| DUT configuration | `dut_cfg.ch_count` 49 times | No: a class member (§6) |
| Wait for clocks | `rst_vif.clk` 26 times | Interface yes, clock custom |
| Memory behaviour knobs | `set_wait` 18, `set_rty` 8, `inject` 2 | No: custom imports |
| Completion events | global `uvm_event_pool`, `wb_dma_ch<N>_done` | Yes |

Two consequences:

- **"Sequencer handle plus parameters" covers the minority of starts here.**
  Virtual sequences want a *context component* (`env`), not a sequencer. The
  API must take either. This is also psslift's gap G7.
- **No class in this bench uses `` `uvm_field_* `` macros**, so UVM's own
  set-field-by-name mechanism does nothing on it.

## 3. Handles

`architecture.md` proposes a chandle/class map. That holds up, with changes.

**Key the map on an integer.** `int` to object, and object to `int`. Integer 0
is null. The PSS type stays `chandle`. How it reaches SV differs by tool:

| Path | SV type of a PSS `chandle` |
|---|---|
| LRM Table D.7 | `chandle` **[read]** |
| pssvm (`pssc sv-api`) | `chandle` since 2026-12-23; before that `bit [63:0]` |
| C | `void *` **[read]** |

**Changed 2026-12-23:** pssvm follows the LRM now, so the package's handles are
`chandle` too. `pss_uvm_pssvm_pkg.sv` makes them with the engine's converter; the
core asks through `pss_uvm_handle_maker` and still needs only `uvm_pkg`.

**Integer to `chandle` without a C file.** This is the `memset` approach:
import a libc function that returns its pointer argument, with length 0.

| Import | Verilator 5.055 |
|---|---|
| `memset` / `memmove` | C++ compile error: conflicts with `<string.h>` |
| `__memset_chk` / `__memmove_chk` | round trip correct |

**[probed]**, `probes/chandle_cast.sv`. The `_chk` names are glibc-specific.
Questa and DSim are installed here but had no licence, so neither is tested.
If the earlier prototype used a different method, compare it before choosing.

**Lifetime.** Components live for the whole simulation, so one entry per
component is fine. Sequences do not get handles; the generated task owns them.

**Lookup.** `uvm_root::find` works for full paths and globs **[probed]**. A miss
returns null with only a `UVM_WARNING`, so the package must raise its own error,
naming the path. Cache by path, as `psslift_find` does.

## 4. Running sequences

### 4.1 The path

A generator (psslift, or a person) writes a matched pair. Nothing in it is
generic, so none of it is in this package.

```pss
import target function void run_my_seq(chandle seqr, bit[32] v1, bit[32] v2);
...
exec body { run_my_seq(comp.component_h, v1, v2); }
```

```systemverilog
class my_seqs_imp #(type BaseT = uvm_object) extends BaseT;   // a decorator (§8.2)
  virtual task run_my_seq(input addr_handle_t seqr, input bit [31:0] v1, input bit [31:0] v2);
    // create my_seq; randomize() with v1, v2 pinned; start on seqr
  endtask
endclass
```

There are two randomizations: PSS solves v1 and v2, UVM the sequence's other
fields. Pinning in `randomize() with` keeps the sequence's own constraints in
force, and a disagreement is reported.

**What the generated task needs from this package:** handle to component, with a
type check and an error naming the handle and expected type. The handle may be a
sequencer, null, or a context component such as `env` for a virtual sequence.

**Writing the generated class as a decorator** lets it wrap `pss_uvm_imp`, lets
several lifted agents each have their own, and keeps it free of the root's name.
**[proposed]** for psslift.

### 4.2 Not planned

`pss_uvm_seq #(SEQ)`, and the earlier tiers 2 and 3 (create a sequence by type
name, set fields by name, run from one string), are dropped: generated typed
tasks cover the need. The finding against by-name setters stands: without
`` `uvm_field_* `` macros, `set_int_local` silently does nothing **[probed]**.

### 4.3 Tools that solve first and emit C

I have taken "Perspec generates only C" from your description and not checked it.

- **Solve imports see no simulation.** The UVM tree does not exist yet, so an
  `exec init_up` lookup fails. Component fields are immutable after construction
  (LRM) **[read]**, so a target exec cannot fill them in later either.
- **So look up in the body**: `chandle h = pss_uvm_find(comp.path);`, once per
  exec, against the cache. After that every handle-based import works.
- **Config cannot steer solving.** The value must be given to the tool another
  way. A target check that the assumed value matches the bench is worth having.
- **Blocking calls need a time-consuming DPI-exported task.** Verilator 5.055
  refuses these: "Unsupported: Timing controls inside DPI-exported tasks"
  **[probed]**. On Verilator this flow would need a request queue served by an
  SV thread.

Each component therefore keeps `path` as the primary field and `h` as a
solve-time optimisation, with a compile-time switch for solve-first tools.

## 5. Register sequencer: yes, generic

`uvm_reg_block::get_root_blocks()` lists every top-level register model.
Each map then gives `get_sequencer()` and `get_adapter()`. From an empty start,
the probe found the block, map, sequencer and adapter, wrote and read a
register, and drove an address that has no register **[probed]**. The two
calls are also declared in the UVM 1.1d and 1.2 sources **[read]**.

The PSS side needs **no new imports**. PSS already has `reg_c`, `read32` and
`write32`. The package supplies the *implementation* of those primitives, in the
`pss_uvm_mem_router` decorator (§8.2):

1. Find the map that covers the address. `get_reg_by_offset` takes the address
   *including* the map's base **[probed]**.
2. A register is there: use `reg.read()` / `reg.write()`.
3. A `uvm_mem` is there: use its front door.
4. A registered memory backend covers the address (§7): use its `peek`/`poke`.
5. Otherwise: a raw bus access through the map's adapter and sequencer. A bus
   error status is a `uvm_error`. With no map to use, or several and none
   named, it is an error.

Step 2 comes first because a raw adapter access skips register callbacks, and this bench
relies on one (`wb_dma_reg_wr_sync_cb` holds each write until the monitor has
predicted it). At an address with no register there are no callbacks to skip, so
step 5 is safe. A strict mode that turns step 5 into an error can be an option.

**Filling a DMA buffer.** The action claims a buffer and writes it with the
ordinary PSS calls; the bench decides how the data gets there:

```pss
exec body {
    addr_handle_t h = make_handle_from_claim(src);
    repeat (i : n_words) { write32(make_handle_from_handle(h, 4*i), pattern + i); }
}
```

```systemverilog
// Backdoor, zero time: one line per memory, where the instance is created
imp.add_backend('h0000, 'h8000, mem0_backend);
imp.add_backend('h8000, 'h8000, mem1_backend);
// Front door: add no backend, and the writes take the default route, the bus
```

The backend wraps the bench's own `peek`/`poke` (`wb_dma_mem_agent` here). PSS
sees one address space, so a bench whose memories overlap, as `mem0` and `mem1`
do, gives each a window; the backend gets the offset within it. The action must
then program the DMA with the *device* address, not the PSS window address.
`pss_run_vseq` in pss-registers-up already works this way, with windows at 0 and
`'h8000`.

**When it still needs the user:**

- several root blocks or maps cover the same address: name the block or map;
- the bench has no register model: supply sequencer and adapter by hand;
- the bench reaches registers through its own sequence: override the hook.

Inspecting a sequencer to decide whether it is "a register sequencer" does not
work: nothing in its type says so. The information is in the map.

**`mem_peek` / `mem_poke`.** The generated import API carries these two as well as
`read8` .. `write64`: they are the back door of pssc's `pssunit_pkg`
**[probed]**. The router implements them from the same backends, and only from
those: at an address with no backend they are an error, even if a register model
has it. Their size is in bytes, 1 to 8.

**Backends** extend `pss_uvm_mem_backend` (`peek`, `poke`). They get aligned
accesses of 1, 2, 4 or 8 bytes. Windows that overlap are a fatal error. Strict
mode allows backends. An access can cross windows, registers and the bus; each
part goes its own way.

**Overriding.** `read8` .. `write64` are virtual. To replace only the last step,
the bus, override `default_access(write, addr, n_bytes, data, ok)`. It gets each
access that no register model and no backend has, before it is split for the bus.

**Sizes that do not match** (`pss_uvm_mem_router`):

- An access wider than a register is split into one access per register. Bytes
  beside a register in its bus word, in no register, read as 0; writing nonzero
  data to them is an error.
- Reading part of a register reads all of it. Writing part of one is an error:
  filling in the rest could set or clear bits PSS never mentioned.
- Writing part of a `uvm_mem` word reads the word first, because `uvm_mem` has
  only whole-word accesses. Other PSS writes to that word wait; the DUT does not.
- An access with no register is split into aligned transfers no wider than the bus.
- Maps that are not little-endian take only accesses of exactly one register or
  memory word.

### `RegAdapterMemIF` today

It already has the decorator shape (`#(type BASE_IF=uvm_object) extends
BASE_IF`), so it is the starting point for the router. It is the raw path only,
and differs from UVM's own `perform_accesses` **[read]**:

- never checks `op.status`, so a bus error is invisible;
- ignores `provides_responses`, so such adapters return the request's data;
- does not set `byte_en`;
- does not wait for the item's `end` event, so a pipelined driver can return
  early;
- does not match pssc's `pss_mem_if`, which puts the read result last.

## 6. Configuration values

`uvm_config_db #(int)::get` finds only values set as exactly `int`. It missed
`int unsigned`, `bit`, `bit[15:0]`, `uvm_bitstream_t` and an enum **[probed]**.
That would be a confusing failure from PSS.

The untyped resource pool does find all of them, with a type name and printed
value **[probed]**. So: look the resource up untyped, try the common types by
cast, and report "exists, but has type X" when none fits. The printing methods
are not public API and differ between UVM versions, so use them only for the
message.

```pss
import solve function int    pss_uvm_cfg_int_s (string path, string field, int dflt);
import solve function bool   pss_uvm_cfg_has_s (string path, string field);
import solve function string pss_uvm_cfg_str_s (string path, string field, string dflt);
```

`architecture.md` has the int and string getters returning `chandle` and taking
no field name; they need the value type, the field and a default.

**Config objects.** The bench's channel count is `env.dut_cfg.ch_count`, and
`hvl_top` never puts `dut_cfg` in the config_db: the env builds it. No generic
lookup can reach it. Give the bench one line to publish it:

```systemverilog
imp.publish_int("ch_count", env.dut_cfg.ch_count);   // imp: see §8.2
```

The getters look there first, then in the config_db. psslift can generate these
lines.

**As built (2026-12-22)**, in `src/sv/pss_uvm_values.svh`:

- A published name is the path and the field joined by a dot, or the field alone
  for the path `""`: `publish_int("ch_count", 2)` answers
  `pss_uvm_cfg_int("", "ch_count", d)`, and `publish_int("agent.ch_count", 2)`
  answers path `"agent"`. It is compared as text, so a published value never
  hides a field of the same name elsewhere in the bench.
- `path` is resolved as for `pss_uvm_find`; `""` is the root. It need not be a
  component, as a config_db scope need not be.
- Where one name has values of several types, the getter takes the one with the
  highest precedence among those it can use.
- The common integer types are known. Any other, an enum included, needs one line:
  `imp.add_int_type(pss_uvm_int_type #(my_mode_e)::get())`. SystemVerilog has no
  way to read an untyped resource of a type nobody names.
- A value of an unusable type, or over 32 bits, is a `uvm_error` naming the type,
  and PSS gets the default. `pss_uvm_cfg_has` is true for a value of any type.
- PSS can store a string value, compare it with `==` and `!=`, print it and pass
  it to an import. Its methods (`size()`, `upper()`, ...) are refused when the
  model is loaded: pssvm's C engine has no heap.
Plusargs could fit behind the same getter; that is not built.

A config value can constrain which channel is picked (`chan.instance_id <
comp.ch_count`).

## 7. What else

| Capability | Why | Priority |
|---|---|---|
| Memory backdoor: a `pss_uvm_mem_backend` class with `peek`/`poke`, registered for an address range | 76 uses here; every DMA-style bench has one | 1 |
| Named events: wait (with timeout), trigger, reset, on the global `uvm_event_pool` | The ISR already publishes completion this way; replaces polling | 1 |
| Delay: time, and clocks on a registered clock | 26 uses | 1 |
| Messages: PSS `print()`, `message()`, `fatal()` as UVM reports (§8.4) | One log, one verbosity control; a PSS error must fail the UVM test | 1 |
| Host sequence: objection, run an export, status | Every user writes it; psslift generates it. Tool-specific, so it belongs in the pssvm binding | 1 |
| Interrupts: call a PSS handler from an event | `pss_run_vseq` hand-codes this. Tool-specific | 2 |
| Register mirror: read the predicted value, no bus access | Checks without side effects (read-to-clear registers) | 2 |
| Factory override by name | A PSS test selects an error-injecting driver | 2 |
| Sequencer lock/grab | PSS resources usually express this better | 3 |
| HDL backdoor (`uvm_hdl_*`) | Needs VPI; these flows build with `UVM_HDL_NO_DPI` | 3 |
| Phase jumps, topology queries | No use found | no |

Knobs such as `set_wait` and `inject` stay custom imports taking a component
handle, generated the same way as sequences (§4.1).

### 7.1 Events and delays

```pss
import target function bool pss_uvm_event_wait(string name, int timeout_ns);
import target function void pss_uvm_event_trigger(string name);
import target function void pss_uvm_event_reset(string name);
import target function void pss_uvm_delay(int ns);
import target function void pss_uvm_delay_clocks(string clock, int cycles);
```

```pss
pss_uvm_event_reset("wb_dma_ch0_done");
...                                             // start the channel
if (!pss_uvm_event_wait("wb_dma_ch0_done", 100000)) { ... }   // timed out
```

- **An event stays triggered until it is reset** (`uvm_event::wait_on`). A wait
  that starts after the interrupt still sees it, so PSS cannot miss a completion
  between starting a transfer and waiting for it. The cost: PSS must reset the
  event before each new use.
- **A wait returns true if the event was triggered, false on a timeout.** The
  timeout is not a UVM error: only PSS knows if it matters.
- **`timeout_ns` 0 looks without waiting; a negative one, by convention -1, has
  no timeout.** 0 is not "no timeout": a timeout computed as 0 would then hang.
- **Times are whole nanoseconds in an `int`**, up to about 2.1 s. PSS has no
  time type to pass, and the simulator's time unit would give a model another
  meaning in each bench. The package sets its own time unit, so the bench's does
  not matter. Something finer than 1 ns is a matter of clocks.
- **Event names are used as they are**, not as the `path` and `field` of
  `pss_uvm_cfg_*`: `uvm_event_pool` is one flat, global table, and the names in
  it are what the bench chose (`wb_dma_ch0_done`). Two PSS models in one bench
  share the events.
- PSS cannot make a name from a channel number here: `format()` is refused by
  pssvm's C engine. Give each component its event name as a string, in
  `init_down` or with `pss_uvm_cfg_str_s`.
- **A clock is an object of the bench**, as a package cannot name the bench's
  interface type. The bench extends `pss_uvm_clock` with one task,
  `wait_cycles(int cycles)`, and calls `set_clock(clock)`, or
  `set_clock(clock, "name")` for more than one. PSS passes that name; "" is the
  clock set without one. A clock that was not set is a `uvm_fatal`.
- A negative delay is a `uvm_error`, and no delay.

## 8. Structure

```
pss_uvm_pkg.pss        imports and uvm_component_c
pss_uvm_pkg.sv         pss_uvm_imp and the parts it is made of (§8.2);
                       depends on uvm_pkg only
pss_uvm_pssvm_pkg.sv   pssvm binding: host sequence, UVM listener glue
(LRM SV / DPI-C)       other bindings, same core
```

The core must not import pssvm, so that the package is useful with other tools.

### 8.0 The host sequence

`pss_uvm_pssvm_pkg` has `pss_uvm_host_seq #(<root>_exp_if)` and `pss_uvm_load`.

- **The user extends the sequence and overrides `run_actions()`**, calling the
  generated methods (`pss.copy_a(16)`). Arguments stay typed, and a wrong name
  is a compile error. For one action without arguments no class is needed: set
  `action` to its name.
- **The sequence raises the objection itself**, on its starting phase, or on the
  run phase when started by hand with `start(null)`. It drops it if killed.
- **`pssvm_uvm_listener` makes the one report** (`uvm_error`, id `PSSVM`). The
  sequence adds it, and never reports a failure again. For this, pssvm's
  `add_listener` now ignores a listener it already has.
- **`passed()` and `failures` come from a second, silent listener**, not from
  `vm.status()`: that has only the last call of the calling process, so a later
  action, or a fork, would hide a failure. A failure in a fork counts for every
  sequence then running on that engine. A `uvm_error` of the bench does not count.
- **PSS `fatal()` is a `uvm_fatal`** of the import object (§8.4). The listener stays
  quiet about it, and the sequence counts it as a failure.
- The member is `pss`, not `top`: in an extending class Verilator takes `top` for
  a module of that name.

### 8.1 The integration model

A PSS instance is made by handing pssvm an **import API** object and getting an
**export API** object back **[read]**:

```
              provides                               returns
UVM bench  ── imp : <root>_imp_if ──> <root>_rt::create(vm, imp) ──> <root>_exp_if
              (extends pss_mem_if)                                   (exported actions)
```

- `<root>_imp_if` holds the model's imports *and*, by extending `pss_mem_if`,
  the memory API. One object implements both.
- There is one root per VM. Two PSS instances are two VMs, each with its own
  import object.
- So all bench-side configuration is **state of the import object**. Nothing in
  this package should be a global setting.

### 8.2 One class for the user: `pss_uvm_imp`

A bench applies the whole `pss_uvm` API. It does not choose parts:

```systemverilog
typedef pss_uvm_imp #(pss_top_imp_base #(uvm_object)) my_imp_t;  // generated base

my_imp_t imp = new("imp");
imp.set_root(env);                            // handles and register discovery
imp.add_backend('h8000, 'h8000, mem1_be);     // optional
top = pss_top_rt::create(vm, imp);            // runs init_down / init_up
top.my_action();
```

- **Everything works unconfigured.** `pss_uvm_imp` constructs and the model runs
  with nothing set. A missing setting (no register map, no clock) is a
  `uvm_fatal` naming the call that supplies it, raised when the model first uses
  that feature, never at construction.
- **`set_root(uvm_component)` serves every part.** Paths are looked up relative
  to it first, then as full names. Register discovery considers only maps whose
  sequencer is below it. Unset, it is `uvm_root`.
- **Replace by extending, not by leaving a part out.** A bench with its own
  memory access extends `pss_uvm_imp` and overrides `write32`, or the default
  route. The outermost class wins.
- **Generated, model-specific code wraps the outside**:
  `my_seqs_imp #(pss_uvm_imp #(pss_top_imp_base #(uvm_object)))`. So do the
  bench's own imports, as a subclass.

#### Inside: a stack of decorators

Each part implements some of the import methods and extends a type parameter.
The parts are separate files, so that each can be tested alone and another
binding can reuse one. They are **internal**: not in the user documentation, and
free to be split, merged or reordered.

```systemverilog
class pss_uvm_mem_router #(type BaseT = uvm_object) extends BaseT;
  function new(string name = ""); super.new(name); endfunction
  virtual task write32(addr_handle_t addr, bit [31:0] data); ... endtask
  ...
endclass

class pss_uvm_imp #(type BaseT = uvm_object) extends
    pss_uvm_handles #(pss_uvm_mem_router #(pss_uvm_root #(BaseT)));
  function new(string name = ""); super.new(name); endfunction
endclass
```

| Part | Implements | Configured with |
|---|---|---|
| `pss_uvm_root` | nothing; holds the settings the parts share | `set_root` |
| `pss_uvm_mem_router` | `read8` .. `write64`, `mem_peek`, `mem_poke` | register block, backends, default route |
| `pss_uvm_handles` | `pss_uvm_find`, `pss_uvm_find_s` | none |
| `pss_uvm_values` | `pss_uvm_cfg_*` | published values; falls back to config_db |
| `pss_uvm_events` | `pss_uvm_event_*`, `pss_uvm_delay*` (§7.1) | `set_clock`, optional |
| `pss_uvm_output` | `pss_print`, `pss_message`, `pss_fatal` (§8.4) | report object, id, verbosity map |

**[probed]**, `probes/decorators.sv`: a hand-made stack of this kind, over the
interface and base that `pssc sv-api` really generates, called through the
interface as the engine does. Every call reaches the right layer on Verilator.
`uvm_object` was a stand-in and no PSS VM ran. `pss_uvm_imp` and `pss_uvm_root`
themselves are not probed.

Rules that follow:

- **The generated base goes innermost.** `pss_top_imp_base` overrides every
  import with a "not implemented" backstop. Stacked outside a decorator, it
  hides it; that compiles, and fails only at run time **[probed]**.
- **`BaseT` must take `new(string name)`.** `uvm_object` and the generated base
  do; a `uvm_component` base does not.
- **Prototypes must match the generated ones exactly**, argument names included.
  The kit's PSS imports and SV methods are therefore one contract. A decorator
  whose import the model never uses just adds an unused method.
- **All layers share one name space.** Prefix internal members; keep the public
  configuration calls distinct (`add_backend`, `publish_int`).
- **A part does not reach into another part.** Shared per-instance settings are
  in `pss_uvm_root`, innermost of ours, which every part may assume. The handle
  table is a package-level class; it holds no per-instance setting, so sharing
  it is safe.
- **Two layers implementing one method: the outer one wins.** With the default
  `BaseT = uvm_object` there is no `super.write32`, so the router cannot pass an
  unclaimed address down the stack. It uses its default route instead, a virtual
  method that a bench can override.

**Configure before `create`.** `create` builds the component tree, so the solve
imports (`pss_uvm_find_s`, `pss_uvm_cfg_*_s`) run inside it. It must also come
after the UVM tree is built.

All settings are per instance: two import objects sent the same address to
different memories **[probed]**, `probes/imp_routing.sv` (stand-ins for generated
code; it predates this section and holds the router as a member).

LRM-style SV imports are plain package tasks with no instance argument. Such a
binding instantiates `pss_uvm_imp #()`, with no generated base, and calls that. Handles are `chandle` there too (§3).

### 8.3 Routing within one instance

The import object separates instances. Within one, address windows are enough
for this bench. When the *issuing agent* matters (two bus masters reaching one
address), the LRM way is an executor per agent: Example 309 is a UVM executor
whose `write8` starts a sequence on the agent named by a path **[read]**. A
`pss_uvm_executor_c` that passes a component handle would fit. pssvm's runtime
tags each access with its executor, but the generated `imp_if` memory tasks do
not receive it **[read]**. The PSS side builds in pssvm (`probes/executor.pss`) **[probed]**, with
one change from the LRM's example: pssc's `write32` has a third parameter,
`mem_access_desc_s`, and an override without it is refused. Later work.

### 8.4 Output: `print`, `message`, `fatal`

Status: implemented (`src/sv/pss_uvm_output.svh`). The owner confirmed that `fatal()`
ends the simulation by default; a bench overrides `pss_fatal` for anything else.

The import object gets three functions, one per PSS output function. pssc's
defaults need no UVM; `pss_uvm_imp` overrides them.

```systemverilog
// pssc_reg_pkg, beside pss_mem_if; each generated <root>_imp_if extends both
interface class pss_out_if;
  pure virtual function void pss_print  (string text);
  pure virtual function void pss_message(int level, string text);  // 0 NONE .. 4 FULL
  pure virtual function void pss_fatal  (int status, string text);
endclass
```

| PSS | Default in `<root>_imp_base` | In `pss_uvm_imp`, id `PSS` |
|---|---|---|
| `print(...)` | `$display` | `uvm_info`, `UVM_NONE`: always shown, as in PSS |
| `message(level, ...)` | `$display` | `uvm_info`; NONE, LOW, MEDIUM, HIGH, FULL become `UVM_NONE` .. `UVM_FULL` |
| `fatal(status, ...)` | `$display` of text and status, then `$finish` | `uvm_fatal`, with the status in the text |

They are functions: output takes no time. The text arrives formatted.

**Names.** `print` cannot be used: the import object is a `uvm_object`, which has
a `print(uvm_printer)` of its own. The prefix also avoids a user's own import
called `message`.

**The exit code.** `$finish(n)` does not set one: `n` (0, 1 or 2) only selects how
much the simulator prints. SystemVerilog has no standard way to choose the exit
code of the process, so the status goes in the log line, and a bench that can do
better overrides `pss_fatal`. `$fatal` usually gives a non-zero exit code, but
not the PSS status, and Verilator drops it in a build with `--no-assert`.

**`error()` gets no function.** It ends the action, and pssvm already reports that
once, with the PSS file and line: `uvm_error` through `pssvm_uvm_listener`.

**UVM reports come from the root component** given to `set_root` (else from
`uvm_root`), so its verbosity and report settings apply.

**One verbosity control.** The engine drops messages above its own level
(default MEDIUM) before SV sees them. `pss_uvm_load` therefore loads with FULL,
and UVM decides. `+pssvm.verbosity` still wins, for runs where formatting unused
messages costs too much.

**One report per `fatal()`.** The engine also ends the action as failed, which
would be a `uvm_error` as well. The event has a flag, `reported`, that says the import
object has reported it: `pssvm_uvm_listener` then stays quiet, and the host sequence
still counts the failure. `pssvm_report_catcher` leaves out a `uvm_fatal` with id `PSS`. This matters where the run goes on after `uvm_fatal`: a
report catcher, or Verilator, which finishes the time step.

#### What was changed

Before, both engines handed SV a severity and the text only. The level was dropped,
and `print` looked like `message(NONE)`.

| Where | Change |
|---|---|
| `zuspec-rt-eng` | the level or status is kept in the message queue; the engine tells `print` from `message` |
| `zuspec-be-bc` | the same for the Python engine, which now also queues `fatal`; a new engine method, `message_level`; the platform class calls one function per kind |
| `pssc` | `pss_out_if`; `sv-api` writes the defaults and forwards; the event flag; output from building the model comes once |
| here | the part `pss_uvm_output`; `pss_uvm_load`; tests; user guide |

Three things to know:

- **Output while the model is built** (`init_down`, `init_up`) is delivered before `create`
  returns.
- **Compatibility.** A bench class that implements `<root>_imp_if` directly must
  add the three functions. One that extends `<root>_imp_base` needs nothing, but
  its log lines lose the `PSSVM-MSG:` prefix, and a PSS `fatal()` now ends its
  simulation instead of only failing the action. `pssc test` runs several tests
  in one simulation and has its own platform class: there `fatal()` keeps
  failing just the one test.
- **A `fatal()` or `error()` while the image loads.** A model without solve imports is
  also built at load. A `fatal()` or `error()` there fails the load. No import object
  exists yet to report it, so the engine package prints what the model said as plain
  lines: its output so far, then `PSS fatal (status 5): bad config` or
  `PSS error: ...`, then the `PSSVM-ERROR` line. `pss_uvm_load` adds its one `uvm_fatal`.
  UVM verbosity does not apply to these lines. Tested on the C engine; the Python
  engine has the same change, but it has not been run under SV.

**What psslift hands over:** `psslift_find`, `psslift_root::map` (retargeting to
another env instance), its `uvm_fatal` memory stubs, the host sequence, and
null-sequencer starts (G7). It keeps generating typed imports and constraints.

Its output getters return a field of the *last* sequence of that class,
whatever the instance. Two parallel reads can therefore see each other's data.
A value-returning import that may block fixes this (§9.1): one call runs the
sequence and returns its data, and the getters go away.

## 9. Limits found on the way

**`architecture.md`:**

- `fullname + ".s1"` is not legal PSS 3.0: no string `+` **[probed]**. Use
  `std_pkg::format` or `join`, or literal paths for pssvm.
- `component X extends Y` should be `component X : Y`.
- It declares `pss_uvm_pkg_find_component_s` but calls `pss_uvm_pkg_find_s`.
- The default `fullname = "uvm_top"` is not a path `find` would match.

**pssvm path** (`pssc build` + `sv-api`; also seen in the newer pssc under
pss-registers-up-setup) **[probed]**. I built images and read the generated API;
I did not run these imports in the VM.

| Limit | Effect here |
|---|---|
| ~~An `import target` that returns a value becomes an SV *function*~~ **Changed 2026-12-21** in `packages/`, uncommitted: §9.1 | A blocking "run read sequence, return data" is one import |
| `output` parameters silently become inputs | Do not use them; worth a pssc bug report |
| No struct, array or list arguments | Flatten, as psslift does |
| ~~No string results in `sv-api`~~ **Added 2026-12-22** in `packages/`, uncommitted, for the C engine too | `pss_uvm_cfg_str` and `pss_uvm_cfg_str_s` work; string methods on the result do not |
| `super;` in `exec init_up` does not lower | A derived component cannot extend the base's lookup; keep user setup in `init_down` |
| `format` does not lower | Literal paths only |
| `message()` text does not reach the import API (§8.4) | PSS messages bypass UVM reporting |

The first two and the last are the ones worth fixing in pssc first.

### 9.1 Value-returning target imports must be able to block

**Requirement** (2026-12-21): an import target function is a pair of calls
between pssvm and the simulator, `start_call() -> id` and `end_call(id)`. The
pssvm SV package runs the task in an SV thread on the start, and notifies the
runtime when the task completes.

**pssvm already has this pair**, under other names **[read]**:

| Step | Today, in `zsp_rt_bc_common.svh` |
|---|---|
| start, with an id | the engine yields a request carrying `req_id` |
| run the task in its own thread | the run loop does `fork serve(h, r, ticket); join_none`, which calls `call_import` |
| end, with the id and result | `engine.complete(h, req_id, v)`, then `->completed` |

The generator and both engines also handle a blocking import with a result: it
becomes `task f(output T status, input ...)`.

**One condition stopped it**, in zuspec-ir-core `xf/pss_lower/lower.py`: only a
*void* target import was marked blocking. **Changed 2026-12-21** in the checkouts
under `packages/` (uncommitted): every target import is blocking. A void call
is still split out of its exec body; a call with a result stays where it stands
and suspends there, because the split form cannot take struct arguments or
`output` parameters.

Confirmed **[probed]**, `probes/blocking_ret.sh` on the C engine under Verilator:

- the import is `task f(output T status, input ...)`, and time passes inside it;
- two parallel reads finished out of order, and each action got its own data;
- two reads inside one expression ran in turn, with the right values.

pssc has tests for the same (`test_sv_api.py`, `test_c_engine_links.py`).

Effects on users of pssc:

- **Benches that implement such an import must change it from a function to a
  task**, `mem_peek` included, and psslift's output getters.
- **It can no longer be called during construction**, where nothing may block.
  Use an import that is not `target` there.
- An image built earlier keeps the function until it is rebuilt.

Still open: a *void* target import called as a statement with a struct argument
is refused ("struct value used where a scalar is needed") **[probed]**. This was
so before the change.

## 10. Suggested order

The working plan, with status, is [pss-uvm-imp-plan.md](pss-uvm-imp-plan.md).
`pss_uvm_imp` exists from step 1, so user code does not change as parts arrive.

1. `pss_uvm_imp` with `pss_uvm_root` and `pss_uvm_handles`; the handle table;
   `uvm_component_c`.
2. `pss_uvm_mem_router` from `RegAdapterMemIF` (§5), with the memory backend.
3. `pss_uvm_values`.
4. `pss_uvm_events`.
5. pssvm binding: host sequence and listener glue.
6. Output: `pss_out_if` in pssc, then `pss_uvm_output` (§8.4).
7. Have psslift generate its sequence tasks as a decorator and drop the glue
   this package replaces. Its dpram example is the test.
8. A C/DPI binding, when there is a tool to test it with.

## 11. Decisions

Settled 2026-12-21:

1. **Naming**: `pss_uvm_*`, plain for target functions, `_s` for solve. The LRM
   maps a PSS function to the same SV name, dropping the package, so the prefix
   is in the name itself.
2. **Memory routing** is configured on the import object, per PSS instance, on
   the UVM side (§8.1). The route for an address nothing claims is a setting;
   the built-in default is the bus.
3. **The user applies one class, `pss_uvm_imp`** (settled 2026-12-22). It is
   built from decorators, `#(type BaseT = uvm_object) extends BaseT`, which are
   internal (§8.2). Messages included. This replaces a stack made by the bench.
4. **No sequence API in the kit.** A generator such as psslift writes the import
   target functions and the matching UVM tasks (§4). This replaces the earlier
   `pss_uvm_seq` and by-name tiers.

5. **Import target functions are start/end call pairs**, run in an SV thread,
   whether or not they return a value (§9.1).
6. **xsim is excluded**: its DPI support is deficient.

## Probes

- `probes/uvm_generic.sv`: lookup, config_db, register discovery, by-name
  sequences. Verilator 5.055, UVM 2020.3.2. `+define+CTASK` adds the refused DPI
  task.
- `probes/chandle_cast.sv`: integer/`chandle` round trip.
- `probes/decorators.sh <workdir>` (`.pss`, `.sv`): stacked decorators over real
  `pssc sv-api` output.
- `probes/blocking_ret.sh <workdir>` (`.pss`, `.sv`): a blocking import with a
  result, run in pssvm. Needs the change in §9.1.
- `probes/imp_routing.sv`: per-instance import object and memory router.
- `probes/executor.pss`: an executor whose `write32` calls an import.
- `probes/imports.pss`: import forms, for `pssc build --api` and `pssc sv-api`.
