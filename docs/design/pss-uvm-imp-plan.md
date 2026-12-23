# Plan: implement `pss_uvm_imp`

Design: [pss-side-capabilities.md](pss-side-capabilities.md), §3 and §5 to §8, §11.
This file says what to build, in what order, and where it stands.

## Status

2026-12-22: steps 1 to 8 are done. Lookup in `init_up` needed pssvm's C engine to serve
solve imports while `<root>_rt::create` builds the component tree. The owner
chose to add that here, in `zuspec-rt-eng`, `zuspec-be-bc` and `pssc` under
`packages/` (branch `pss-uvm-imp` in each). The Python engine under SV and the older `sv_vm`
generator do not serve them. String results of imports were added in the same
places, for step 3.

Run the tests with `direnv exec . python -m pytest tests -q`.

| Step | State |
|---|---|
| 1. `pss_uvm_imp`, handles, `uvm_component_c`, test set-up | done |
| 2. Memory router | done; not tested: maps that are not little-endian, adapters with a parent sequence |
| 3. Values | done; not possible: string methods (`size()`, ...) on a value read |
| 4. Events and delays | done; not possible: event names made in PSS from a number (`format()`) |
| 5. pssvm binding | done |
| 6. User documentation | done: [user-guide.md](../user-guide.md) |
| 7. Output | done; not run in SV: the Python engine (`pyhdl-if` is not in this environment) |
| 8. Output of a load that fails: `print`, `message`, `fatal` and `error` texts come before the `PSSVM-ERROR` line | done; not run in SV: the Python engine |

## Landing

Steps 1 to 8 are merged to `main` (2026-12-23, by fast-forward from `pss-uvm-imp`) in five
repos: this one, and `zuspec-ir-core`, `zuspec-be-bc`, `zuspec-rt-eng` and `pssc` under
`packages/`. Nothing is left: the owner chose to remove `dev-ts` (L4).

| Step | State |
|---|---|
| L1. Finish the full pssc run | done: the 9 killed files pass with 2 compiles at a time |
| L2. Compare the failures with `main` | done: no regression; see [the results](pss-uvm-imp-test-results.md) |
| L3. Merge, in order: ir-core, be-bc, rt-eng, pssc, this repo | done: all five fast-forwarded |
| L4. Does the `dev-ts` dep-set of pssc still work with `pssparser` from PyPI? | done: no, it failed on a fresh clone. Nothing used it, so it was removed from pssc; see [the results](pss-uvm-imp-test-results.md) |

Results of the full run are in `build/pssc-full/` (git-ignored): `rc.txt` has the exit code of
each file, and there is one log per file. Killed: `test_m_{array,bool_enum_cast,components,control,ints,library,refusals,registers,struct}.py`.
They ran out of memory: `trace_harness.run_many` starts one compile per `os.cpu_count()`. The rerun logs
(`*.rerun*.log`) and the logs of `main` (`main/`) are beside them.

## Ground rules

- **Environment:** run everything through the repo's `.envrc`, from the repo
  root: `direnv exec . <command>`. It puts this packet's `pssc`, `verilator`
  (5.055) and `python` on `PATH` and sets `IVPM_PACKAGES`. UVM is at
  `packages/uvm/src`; the `uvm` package sets no variable.
- **Commits and pushes** (owner, 2026-12-23): signed off, only to this repo and the four tool
  repos above. No force-push, tag or release.
- **`packages/`:** engine and `pssc` changes this work needs are made in place in
  `pssc`, `zuspec-rt-eng` and `zuspec-be-bc` (owner, 2026-12-22). Those are
  separate repos that also hold the owner's uncommitted changes: keep them.
  Any other problem there is reported, not fixed.
- Target import functions block, with or without a result. That is in the
  `pss-uvm-imp` branches of `pssc` and `zuspec-ir-core` in `packages/`, which `direnv` uses.
  So a target function is an SV `task f(output T status, input ...)`, and a
  solve function is an SV `function`. Check the exact prototype against what
  `pssc sv-api` generates; it must match, argument names included.
- The core (`pss_uvm_pkg.sv`) imports only `uvm_pkg`. Handles are `chandle` (since 2026-12-23).
- The parts are internal. Users see `pss_uvm_imp`, its public configuration
  calls, and `pss_uvm_mem_backend`.
- Build and sim output goes to log files. This job has 2 cores and 6 GB:
  `verilator -j 2`, one UVM build at a time.
- Leave `src/sv/pss_uvm_util.sv`, `RegAdapterMemIF.svh` and the `.core` name as
  they are. Existing users depend on them.

## Layout

```
src/pss/pss_uvm_pkg.pss
src/sv/pss_uvm_pkg.sv            includes the .svh files below
src/sv/pss_uvm_handle_table.svh  src/sv/pss_uvm_root.svh
src/sv/pss_uvm_handles.svh       src/sv/pss_uvm_mem_router.svh  ...
src/sv/pss_uvm_mem_backend.svh   the class users extend for a memory back door
src/sv/pss_uvm_imp.svh           the one class users apply
src/sv/pss_uvm_pssvm_pkg.sv      step 5
tests/                           pytest; each test builds and runs a small bench
```

Tests run a real PSS model in pssvm's native C engine under Verilator with real
UVM. `docs/design/probes/blocking_ret.sh` shows the pssc and Verilator commands
without UVM, `uvm_generic.sv` has a small UVM env with a register model, and
`packages/pssc/examples/fw_wb_dma_uvm` is a full UVM build. Share one compiled
bench between tests where possible; building UVM is the slow part.

## Steps

**1. `pss_uvm_imp`, handles and the component type.**
Handle table (object to integer and back, 0 is null, one entry per object);
`pss_uvm_root` with `set_root`; `pss_uvm_find` and `pss_uvm_find_s`; the PSS
`uvm_component_c` with `fullname` and `component_h`, resolved in `init_up`.
A path that is not found is a `uvm_fatal` naming the path and the root.
*Done when:* a PSS model finds components by relative and by full path at solve
and at target time; the same path twice gives the same handle; a missing path is
reported; two import objects with different roots stay independent; a bench that
sets nothing at all runs; and a generated-style sequence class wrapped *outside*
`pss_uvm_imp` starts a sequence on the sequencer it was handed.

**2. Memory router.** §5's five-step route; `add_backend`, `use_reg_block`, a
way to name sequencer and adapter by hand, the strict option, a virtual default
route; `mem_peek` / `mem_poke` through the backends. Fix the five differences
from UVM that §5 lists for `RegAdapterMemIF`.
*Done when:* each route is tested, with register callbacks seen to run on a
register access; a bus error is a `uvm_error`; several candidate maps with none
named is an error; no map at all fails only on the first bus access; 8, 16, 32
and 64 bit accesses work; and a subclass can override the default route.

**3. Values.** §6: the three `_s` getters and target versions, `publish_int` and
`publish_str`, config_db lookup through the untyped resource.
*Done when:* every type §6 says `config_db#(int)` missed is found, a published
value wins, a default is used for a missing one, and a value of an unusable type
is an error that names the type.

**4. Events and delays.** Wait with timeout, trigger and reset on the global
`uvm_event_pool`; delay by time; delay by clocks on a registered clock.
Write the proposed PSS signatures into the design doc §7 first.
*Done when:* each works from PSS, two waits run in parallel, a timeout is
reported to PSS as a result, and a clock delay with no clock is a `uvm_fatal`.

**5. pssvm binding.** `pss_uvm_pssvm_pkg.sv`: a host sequence that raises an
objection, runs an exported action and reports its status, plus the listener
set-up. Reuse `pssvm_uvm_pkg` from pssc; do not copy it.
*Done when:* a UVM test runs an exported action through it, and a failing PSS
check fails the UVM test exactly once.

**6. User documentation.** A README section and `docs/user-guide.md`, showing
only `pss_uvm_imp`: a complete small bench, the configuration calls, and how to
override memory access. The example in the guide is one of the tests.

**7. Output.** `print`, `message` and `fatal` through `pss_uvm_imp`, as in §8.4,
with the engine and pssc changes listed there.
*Done when:* each PSS level is shown or hidden by `+UVM_VERBOSITY` alone, and by
the root component's own setting; `print` always shows; `fatal` is exactly one
`uvm_fatal` with its status, and the host sequence counts it; `error` is still
exactly one `uvm_error`; output from `init_down` and `init_up` appears before
`create` returns; a bench without UVM gets the pssc defaults; `pssc test` still
runs the tests after one that calls `fatal`.

## Out of scope: stop and ask

- **psslift** changes, a **C/DPI** binding, other simulators.
- A change under `packages/` outside those three repos, or a design decision in §11 that turns out not
  to work. Record what was found and ask, rather than work around it.
