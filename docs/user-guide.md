# User guide: running PSS actions in a UVM bench

With this package, a PSS model can use the UVM bench it runs in. PSS actions can

- find UVM components, and start the bench's sequences on them;
- access registers and memory, through the bench's UVM register model;
- read the bench's configuration values;
- wait for UVM events, clocks and time.

A UVM test runs the actions from a sequence, and a PSS failure is a `uvm_error`.

There are two parts to know:

| Where | What |
|---|---|
| PSS | `import pss_uvm_pkg::*;` gives the functions and `uvm_component_c` ([source](https://github.com/psstools/pss-uvm-pkg/blob/main/src/pss/pss_uvm_pkg.pss)) |
| UVM | the class `pss_uvm_imp`, which implements them for your bench ([source](https://github.com/psstools/pss-uvm-pkg/blob/main/src/sv/pss_uvm_imp.svh)) |

## The example

The bench has a small copy engine: it copies `len` words from `src` to `dst`
when `start` is written, then triggers the UVM event `copy_done`. The memory is
at 0, and the four registers are at `'h1000`.

Before PSS, the bench is ordinary UVM: an environment `env` with a sequencer
`sqr`, a driver, a register model, and a sequence `fill_seq`. It is in
[example_env_pkg.sv](https://github.com/psstools/pss-uvm-pkg/blob/main/tests/bench/example_env_pkg.sv), and nothing in it
knows about PSS.

### The PSS model

<!-- from tests/bench/example.pss -->
```pss
// The example of docs/user-guide.md: tests for a small copy engine.
import std_pkg::*;
import addr_reg_pkg::*;
import pss_uvm_pkg::*;

// An import of this bench: runs its fill sequence on the sequencer 'sqr'.
import target function void run_fill_seq(chandle sqr, bit[32] addr, int n_words, bit[32] first);

pure component word_reg_c : reg_c<bit[32], READWRITE, 32> {}

pure component copy_regs_c : reg_group_c {
    word_reg_c src;
    word_reg_c dst;
    word_reg_c len;       // in words
    word_reg_c start;

    function bit[64] get_offset_of_instance(string name) {
        if (name == "src") { return 0x0; }
        if (name == "dst") { return 0x4; }
        if (name == "len") { return 0x8; }
        return 0xc;
    }
}

// uvm_component_c makes 'component_h' the handle of the UVM component 'fullname'.
component copy_engine_c : uvm_component_c {
    copy_regs_c   regs;
    addr_handle_t mem;
    int           max_words;

    action copy_a {
        rand int in [1..64] n_words;
        constraint n_words <= comp.max_words;

        exec body {
            // The bench's own sequence fills the source.
            run_fill_seq(comp.component_h, 0x0, n_words, 0xc0de0000);

            // Register accesses go through the UVM register model.
            comp.regs.src.write_val(0x0);
            comp.regs.dst.write_val(0x800);
            comp.regs.len.write_val(n_words);
            pss_uvm_delay_clocks("", 2);

            pss_uvm_event_reset("copy_done");
            comp.regs.start.write_val(1);
            if (!pss_uvm_event_wait("copy_done", 5000)) {
                error("no copy_done event");
            }

            // Memory accesses go to the bus, or to a back door if the bench has one.
            repeat (i : n_words) {
                bit[32] got = read32(make_handle_from_handle(comp.mem, 0x800 + 4*i));
                if (got != 0xc0de0000 + i) {
                    error("word %d is 0x%x", i, got);
                }
            }
        }
    }
}

component example_top {
    transparent_addr_space_c<> sys;
    copy_engine_c              engine;

    exec init_down {
        transparent_addr_region_s<> r;
        addr_handle_t               base;
        r.addr = 0;
        r.size = 0x10000;
        base = sys.add_nonallocatable_region(r);

        engine.fullname  = "sqr";          // below the root the bench sets
        engine.mem       = base;
        engine.max_words = pss_uvm_cfg_int_s("", "max_words", 16);
        engine.regs.set_handle(make_handle_from_handle(base, 0x1000));
    }

    action copy_twice_a {
        activity {
            repeat (2) { do copy_engine_c::copy_a; }
        }
    }
}

// Lets the bench choose the length: pss.copy_a(8).
export copy_engine_c::copy_a(int n_words);
```

- `uvm_component_c` is the PSS counterpart of a UVM component. The parent sets
  `fullname` in `init_down`; `component_h` is then the handle of that component,
  from `init_up` on. A name that finds nothing is a fatal error. To look up a
  component yourself, call `pss_uvm_find(path)`, or `pss_uvm_find_s(path)` where
  PSS is solving or building components.
- Register and memory accesses are plain PSS. No import is needed for them.
- Functions whose names end in `_s` are for solving and building
  (`init_down`, `init_up`, `pre_solve`, `post_solve`). The others are for `body`.

### What the bench adds

<!-- from tests/bench/example_pkg.sv -->
```systemverilog
// The example of docs/user-guide.md: what a bench adds to run PSS.
`include "uvm_macros.svh"
package example_pkg;
  import uvm_pkg::*;
  import pss_uvm_pkg::*;
  import pss_uvm_pssvm_pkg::*;
  import example_top_rt_pkg::*;        // generated from the PSS model
  import example_env_pkg::*;

  // The import object: pss_uvm_imp, and the imports of this bench.
  class example_imp extends pss_uvm_imp #(example_top_imp_base #(uvm_object));
    function new(string name = ""); super.new(name); endfunction

    virtual task run_fill_seq(input chandle sqr, input bit [31:0] addr,
                              input int n_words, input bit [31:0] first);
      fill_seq seq = fill_seq::type_id::create("seq");
      seq.addr = addr;
      seq.n_words = n_words;
      seq.first = first;
      seq.start(pss_uvm_handle #(xfer_sequencer)::get(sqr));
    endtask
  endclass

  // The clock that PSS counts with pss_uvm_delay_clocks.
  class bus_clock extends pss_uvm_clock;
    copy_driver drv;
    function new(copy_driver drv); this.drv = drv; endfunction
    virtual task wait_cycles(int cycles); drv.wait_clocks(cycles); endtask
  endclass

  // Which actions to run.
  class copy_seq extends pss_uvm_host_seq #(example_top_exp_if);
    `uvm_object_utils(copy_seq)
    function new(string name = "copy_seq"); super.new(name); endfunction
    virtual task run_actions();
      pss.copy_a(8);
      pss.copy_twice_a();
    endtask
  endclass

  class example_test extends uvm_test;
    `uvm_component_utils(example_test)
    copy_env           env;
    example_top_exp_if pss;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    function void build_phase(uvm_phase phase);
      env = copy_env::type_id::create("env", this);
      uvm_config_db #(int)::set(this, "env", "max_words", 12);
    endfunction

    // A test that needs other settings overrides this.
    virtual function example_imp new_imp();
      example_imp imp = new("imp");
      bus_clock   clock = new(env.drv);
      imp.set_root(env);
      imp.set_clock(clock);
      return imp;
    endfunction

    // The components exist now, and PSS can look them up.
    function void start_of_simulation_phase(uvm_phase phase);
      pss = example_top_rt::create(pss_uvm_load("example_top.zbc"), new_imp());
    endfunction

    task run_phase(uvm_phase phase);
      copy_seq seq = copy_seq::type_id::create("seq");
      seq.pss = pss;
      seq.start(null);                 // it objects to the end of the phase itself
    endtask
  endclass
endpackage
```

The names that start with `example_top_` are generated from the PSS model, whose
root component is `example_top`:

| Name | What it is |
|---|---|
| `example_top_imp_base` | the class with a method for each import of the model; `pss_uvm_imp` goes over it |
| `example_top_exp_if` | the actions you can run, one method each |
| `example_top_rt::create` | builds the model on an import object |

Create the model when the UVM components exist: in `end_of_elaboration_phase` or
later. Configure the import object before that, because the model looks up
components and reads values while it is built.

### Compiling and running

First compile the PSS model, and generate its SystemVerilog package. Here
`$PSS_UVM` is this repository.

```sh
pssc build -o example_top.zbc --root example_top --api --export-action '*' --native \
    $PSS_UVM/src/pss/pss_uvm_pkg.pss $PSS_UVM/tests/bench/example.pss
pssc sv-api -o example_top_rt_pkg.sv example_top.zbc
```

`--export-action '*'` makes every action callable from UVM. An `export`
statement in PSS does the same for one action, and is needed to pass arguments.

Then compile the bench. The order of the files matters. `$UVM` is the `src`
directory of UVM, and `top.sv` is your top module, which imports `example_pkg`
and calls `run_test()`.

```sh
SV=$(pssc sv-pssvm-path)
LIB=$(pssc sv-pssvm-path --lib)
verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style --timescale 1ns/1ns \
    --top top +define+UVM_NO_DPI \
    +incdir+$UVM +incdir+$(pssc sv-pssvm-path --rt-bc-incdir) +incdir+$PSS_UVM/src/sv \
    $UVM/uvm_pkg.sv \
    $(pssc sv-pssvm-path --rt-bc c) $SV/pssvm_pkg.sv $SV/pssc_reg_pkg.sv $SV/pssvm_uvm_pkg.sv \
    $PSS_UVM/src/sv/pss_uvm_pkg.sv $PSS_UVM/src/sv/pss_uvm_pssvm_pkg.sv \
    example_top_rt_pkg.sv \
    $PSS_UVM/tests/bench/example_env_pkg.sv $PSS_UVM/tests/bench/example_pkg.sv top.sv \
    -LDFLAGS "$LIB -Wl,-rpath,$(dirname $LIB)"
./obj_dir/Vtop +UVM_TESTNAME=example_test
```

The simulation reads `example_top.zbc` when it starts, from the path given to
`pss_uvm_load`. It ends with this line, and no errors:

```text
Sequence 'seq': PSS actions passed
```

In this repository, `direnv exec . python -m pytest tests -q -k guide` builds and
runs the example and the other snippets of this guide.

## Setting up the import object

Every call is optional, and belongs to one import object. If a bench has two PSS
models, each has its own object and its own settings.

| Call | What it does | Without it |
|---|---|---|
| `set_root(component)` | PSS paths are looked up below this component first, then as full names | only full names work |
| `set_clock(clock, name = "")` | the clock that `pss_uvm_delay_clocks(name, n)` counts | such a delay is a fatal error |
| `use_reg_block(block, map = null)` | use this register model, or just this map of it | every register model whose sequencer is below the root |
| `use_bus(sequencer, adapter, n_bytes = 4)` | the bus for addresses that no register model has, and its width | the one register map in use supplies them |
| `add_backend(base, size, backend)` | a back door for this range of addresses | memory is accessed over the bus |
| `set_strict()` | an access that no register model and no back door has is an error | it goes to the bus |
| `publish_int(name, value)`, `publish_str(name, value)` | give PSS a configuration value | PSS sees the `uvm_config_db` only |
| `add_int_type(type)` | let PSS read `uvm_config_db` values of another type | the usual integer types work; an enum does not |

This test of the example sets the ones that `example_test` leaves out:

<!-- from tests/bench/guide_pkg.sv -->
```systemverilog
typedef enum {SLOW, FAST} speed_e;
```

<!-- from tests/bench/guide_pkg.sv -->
```systemverilog
uvm_config_db #(speed_e)::set(this, "env", "speed", FAST);
imp.use_reg_block(env.regs);
imp.use_bus(env.sqr, env.adapter);
imp.publish_int("max_words", 8);
imp.publish_str("sqr.label", "main bus");
imp.add_int_type(pss_uvm_int_type #(speed_e)::get());
```

## Registers and memory

An address that PSS reads or writes goes to the first of these that has it:

1. a register of the register model, with `reg.read()` or `reg.write()`, so
   callbacks and prediction work;
2. a `uvm_mem` of the register model, by its front door;
3. a back door from `add_backend`;
4. the bus, through the sequencer and adapter of the register map or of `use_bus`.

An access that is wider than a register or the bus is split. Reading part of a
register reads all of it. Writing part of a register is an error, because the
rest would have to be made up.

If the bench has several register maps, name one with `use_reg_block`, or the bus
with `use_bus`. Otherwise PSS cannot know where to send step 4, and the access is
an error.

### A back door

Extend `pss_uvm_mem_backend` around the back door that your bench has:

<!-- from tests/bench/guide_pkg.sv -->
```systemverilog
class ram_backend extends pss_uvm_mem_backend;
  copy_driver drv;
  function new(copy_driver drv); this.drv = drv; endfunction
  virtual task peek(input bit [63:0] offset, input int n_bytes, output bit [63:0] data);
    data = 0;
    for (int i = 0; i < n_bytes; i++)
      data[8*i +: 8] = drv.mem[(offset + i) / 4][8*((offset + i) % 4) +: 8];
  endtask
  virtual task poke(input bit [63:0] offset, input int n_bytes, input bit [63:0] data);
    for (int i = 0; i < n_bytes; i++)
      drv.mem[(offset + i) / 4][8*((offset + i) % 4) +: 8] = data[8*i +: 8];
  endtask
endclass
```

`offset` counts from the start of the range. `n_bytes` is 1, 2, 4 or 8, and
`offset` is a multiple of it. Then add it to the import object:

<!-- from tests/bench/guide_pkg.sv -->
```systemverilog
ram_backend ram = new(env.drv);
imp.add_backend('h0, 'h1000, ram);
imp.set_strict();
```

Now PSS reads the memory in no simulation time. Ranges must not overlap. Because
of `set_strict`, an access outside the registers and the back door is an error.

### Replacing how an access is made

Accesses that reach step 4 go through `default_access`. Override it to send them
another way, such as with a sequence of your own, or to add something:

<!-- from tests/bench/guide_pkg.sv -->
```systemverilog
class logging_imp extends example_imp;
  int count;
  function new(string name = ""); super.new(name); endfunction
  virtual task default_access(input bit write, input bit [63:0] addr, input int n_bytes,
                              inout bit [63:0] data, output bit ok);
    super.default_access(write, addr, n_bytes, data, ok);
    count++;
    `uvm_info("MEM", $sformatf("%s 'h%0h: 'h%0h", write ? "W" : "R", addr, data), UVM_HIGH)
  endtask
endclass
```

`n_bytes` is 1 to 8, and `addr` can have any alignment. The byte at `addr` is
`data[7:0]`. If the access fails, report it and set `ok` to 0.

To replace every access, registers included, override `read8`, `read16`,
`read32`, `read64` and `write8` to `write64`.

## Configuration values

```text
pss_uvm_cfg_int(path, field, default)      pss_uvm_cfg_int_s(path, field, default)
pss_uvm_cfg_str(path, field, default)      pss_uvm_cfg_str_s(path, field, default)
pss_uvm_cfg_has(path, field)               pss_uvm_cfg_has_s(path, field)
```

`path` is a component, as for `pss_uvm_find`, and `""` is the root. PSS gets the
value that the bench published. If there is none, it gets what the component at
`path` would get from the `uvm_config_db`, and otherwise the default.

The name to publish is the path and the field joined by a dot, `"sqr.label"`, or
the field alone if the path is `""`. It is compared as text, so PSS must use the
same path.

A value of the wrong kind, or one that does not fit an `int`, is a `uvm_error`.
It is not silently replaced by the default.

## Events and delays

| PSS function | What it does |
|---|---|
| `pss_uvm_event_wait(name, timeout_ns)` | waits until the event is triggered; false if the time passes first |
| `pss_uvm_event_trigger(name)` | triggers the event |
| `pss_uvm_event_reset(name)` | resets the event |
| `pss_uvm_delay(ns)` | waits for a time |
| `pss_uvm_delay_clocks(clock, cycles)` | waits for cycles of a clock from `set_clock` |

The events are those of the global `uvm_event_pool`, under the names your bench
uses.

- **An event stays triggered until it is reset.** So PSS cannot miss an event that
  comes before the wait. Reset it before you start what triggers it, as `copy_a`
  does.
- **A timeout is not a UVM error.** Check the result in PSS.
- A timeout of 0 looks without waiting, and -1 waits without a limit.

## Your own imports

To let PSS run a sequence of the bench, declare an import function in PSS, and
write a task of the same name in the class that extends `pss_uvm_imp`. In the
example this is `run_fill_seq`. A target function is a task, and can take time.
A solve function is a function.

A UVM object is a `chandle` in PSS and in the task.
`pss_uvm_handle #(T)::get(handle)` gives the object back. It is null for a null
handle. A handle of an object that is not a `T` is a fatal error.

Actions started at the same time overlap, so an import task can be called again
before an earlier call has returned. Keep what belongs to one call in the task's own
variables, not in the import object. `pssvm::get_context()` and `pssvm::stim_id()`
tell which scenario and which action made the call.

## Running actions

Extend `pss_uvm_host_seq` with the generated `example_top_exp_if`, and call the
actions in `run_actions()`, as `copy_seq` does. Set the sequence's `pss` to what
`create` returned, then start it with `start(null)` or as a default sequence.

- The sequence holds the phase while it runs. You need no objection.
- Actions called in a `fork` overlap, as do those of two sequences. Each works on a
  state of its own, which starts as `init_down` and `init_up` left it.
- To run one action without arguments, no class is needed: set `action` to its
  name in a `pss_uvm_host_seq #(example_top_exp_if)`.
- After the run, `passed()` tells whether every action passed, and `failures`
  lists what failed. A `uvm_error` from the bench does not count there.
- A second PSS model in the same simulation needs a name:
  `pss_uvm_load("other.zbc", "other")`.

## When an action fails

`guide_failure_test` makes the copy engine leave out the last word. The log shows
(paths shortened):

<!-- log of guide_failure_test -->
```text
PSSVM-MSG: word 7 is 0x0
UVM_ERROR packages/pssc/src/pssc/share/sv/pssvm_uvm_pkg.sv(31) @ 295: reporter [PSSVM] copy_engine_c::copy_a: tests/bench/example.pss:55: error: word 7 is 0x0
PSSVM-MSG: word 10 is 0x0
UVM_ERROR packages/pssc/src/pssc/share/sv/pssvm_uvm_pkg.sv(31) @ 685: reporter [PSSVM] example_top::copy_twice_a: tests/bench/example.pss:55: error: word 10 is 0x0
UVM_INFO src/sv/pss_uvm_pssvm_pkg.sv(118) @ 685: reporter@@seq [PSS_UVM] Sequence 'seq': 2 PSS failure(s)
```

Each failed action is one `uvm_error` with the id `PSSVM`, which names the action,
the PSS file and line, and the message given to `error()`. The failure ends that
action. The next one in `run_actions()` still runs, and here it fails too.

## Output from PSS

PSS `print()`, `message()` and `fatal()` are UVM reports with the id `PSS`. They
come from the component given to `set_root`, so its verbosity and report settings
apply to them, as do those of the whole test.

| PSS | UVM report |
|---|---|
| `print(...)` | `uvm_info` at `UVM_NONE`: always shown |
| `message(level, ...)` | `uvm_info`; `NONE`, `LOW`, `MEDIUM`, `HIGH` and `FULL` become `UVM_NONE` to `UVM_FULL` |
| `fatal(status, ...)` | `uvm_fatal`, with the status in the text: the simulation ends |
| `error(...)` | one `uvm_error` with the id `PSSVM`, as shown above; only the action ends |

So `+UVM_VERBOSITY=UVM_HIGH` also shows the `HIGH` messages of PSS. In a run where
formatting unused messages costs too much time, `+pssvm.verbosity=<n>`, 0 (`NONE`)
to 4 (`FULL`), makes the PSS engine leave out messages above that level before UVM
sees them.

To go on after a PSS `fatal()`, override `pss_fatal` in the class that extends
`pss_uvm_imp`:

<!-- from tests/bench/tests_pkg.sv -->
```systemverilog
virtual function void pss_fatal(int status, string text);
  `uvm_error("PSS", $sformatf("fatal (status %0d): %s", status, text))
endfunction
```

The action that called `fatal()` has failed in any case, and the sequence counts
it. `pss_print(text)` and `pss_message(level, text)` can be overridden in the same
way.

If `init_down` or `init_up` calls `fatal()` or `error()`, the model may already fail
in `pss_uvm_load`, before there is a component to report from. Its output is then in
the log as plain lines, whatever the UVM verbosity, just before the `uvm_fatal` of
`pss_uvm_load`:

```
PSS fatal (status 5): bad config
```

## Limits

- A string that PSS reads can be compared with `==`, printed, and passed on. Other
  string functions, such as `size()`, are refused when the model is loaded. PSS
  can also not make an event name from a number with `format()`; give each
  component its event name as a string.
- Register maps that are not little-endian take only accesses of exactly one
  register or memory word. This has not been tested.
- Adapters that use a parent sequence have not been tested.
- The package is tested with Verilator and pssc's C engine only.
