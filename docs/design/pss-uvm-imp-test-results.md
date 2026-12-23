# pss_uvm_imp: full pssc test run, compared with main

The full `pssc` suite (548 files) on branch `pss-uvm-imp`, and every failing file again with
`zuspec-ir-core`, `zuspec-be-bc`, `zuspec-rt-eng` and `pssc` all at `origin/main` (2026-12-23).

**No regression.** 28 of the 33 failures also occur on `main` with the same messages. Four came from
running out of memory and pass when fewer compiles run at once. One depends only on where
the `pssc` checkout is.

## Setup

- Branch: `packages/` in this repo. One pytest process per file.
- Main: `git archive origin/main` of the four repos in a copy of the workspace, with links to the other
  packages. Each log ends with the module paths, all in the copy.
  Commits: ir-core `e681d74`, be-bc `cfa5971`, rt-eng `9339295`, pssc `d7428dc`.
- Messages were compared by their `E` lines, with paths and temporary folder numbers removed.
- `os.cpu_count()` was set to 2 for the reruns and for main. The matrix tests start one compile per CPU,
  32 on this machine, and the job has 2 cores and 6 GB.

## Files that were killed (exit 137), run again on the branch

| File | Result |
|---|---|
| `test_m_array.py` | 151 passed, 11 xfailed |
| `test_m_bool_enum_cast.py` | 150 passed |
| `test_m_components.py` | 200 passed, 4 xfailed |
| `test_m_control.py` | 126 passed |
| `test_m_ints.py` | 335 passed, 2 xfailed |
| `test_m_library.py` | 146 passed, 16 xfailed |
| `test_m_refusals.py` | 336 passed |
| `test_m_registers.py` | 204 passed, 28 xfailed |
| `test_m_struct.py` | 168 passed, 18 xfailed |

## Failures

| Test (under `packages/pssc/tests`) | Branch | Main | Cause |
|---|---|---|---|
| `dvflow/test_build_tasks.py::test_opmodelpy_with_root[sync, async]` | 2 fail | same | expects `pssc_rt.py`, which is not in the output |
| `progseq/matrix/test_m_channels.py` (3, `sv`) | fail, then pass | pass | out of memory: `cc1plus` was killed. Passes on the branch with 2 compiles |
| `progseq/matrix/test_m_match.py` (1, `sv`) | fail, then pass | pass | the same |
| `progseq/matrix/test_m_functions.py`, "an override with another signature" (6) | fail | same | the error text differs from the one expected |
| `progseq/matrix/test_m_neg.py`, "a chained assignment" (6) | fail | same | the parser's error text differs from the one expected |
| `progseq/test_body_walker.py::test_the_two_emitters_render_the_same_statement_kinds` | fail | same | `StmtSuper` and `StmtTargetCode` are in one emitter only |
| `progseq/test_emitter_kind_registry.py` (2) | fail | same | IR kinds with no row in the table; `StmtSuper` |
| `progseq/test_example_sync.py::test_op_model_copy_matches_upstream` | fail | skipped | location, see below |
| `progseq/test_large_if_chain.py` (2) | fail | same | `pss_top::initialize has no entry` |
| `progseq/test_large_offset_match.py::test_interleaved_register_arrays` | fail | same | `LoweringError`: register access only through a named instance |
| `progseq/test_numbered_reg_members.py::...[pyvm]` | fail | same | the same `LoweringError` |
| `progseq/test_op_model_order.py` (2) | fail | same | object counts differ with file order (same counts on main) |
| `unit/test_lrm_sweep.py` (2) | fail | same | needs `pssc/packages/pss-corpus`; absent when pssc is itself a package |
| `unit/test_pssunit_pytest_plugin.py` (3) | fail | same | the inner pytest prints nothing; listed in pssc's `KNOWN_TEST_FAILURES.md` |

`test_example_sync.py` takes `../../src/pss` above `pssc` to be the fw-wb-dma model. This repo now has a `src/pss`
of its own, which `main` does not, so the test compares the wrong files. With `FW_WB_DMA_SRC` set to this repo's
`src/pss`, pssc at `main` fails in the same way.

Four other files (`test_01_hello_world`, `test_pad_assignment`, `test_pattern_integration`, `test_helpers`)
exit with code 5: they have no tests to run here.

## The dev-ts dep-set of pssc (L4)

**Removed from pssc on 2026-12-23**, by the owner's decision: nothing used it, and pssparser's own `ts-build`
dep-set, in a pssparser checkout, does the same job. The rest of this section is the record from before that.

It no longer works on a fresh clone. Tried in scratch copies, without installing Python packages:

| `ivpm.yaml` | `ivpm update`, then `ivpm update -d dev-ts --force` |
|---|---|
| branch (`pssparser` from PyPI) | fails: `file not found: .../packages/pssparser/ivpm.yaml` |
| `main` (`pssparser` from git) | works; `emsdk` is fetched |

Proposed fix, not used: take the sources in `dev-ts` only, in place of the `pssparser-ts-build` entry.

```yaml
  - name: dev-ts
    uses: [dev]
    deps:
    - name: pssparser
      url: https://github.com/psstools/pssparser.git
      dep-set: ts-build
```

In a scratch copy, one `ivpm update -d dev-ts` then fetched the `pssparser` sources, its build dependencies
and `emsdk`, so the first plain update is not needed. `ts-build` also brings the npm dependencies, which
`dev-ts` leaves out today. The WebAssembly build itself was not run.
