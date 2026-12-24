# pss-uvm-pkg

pss-uvm-pkg lets a model in the Accellera Portable Test and Stimulus Standard
(PSS) drive the UVM bench you already have. PSS actions can find UVM components,
start sequences on them, access registers and memory through the UVM register
model, read configuration values, and wait for events and clocks. It is for
verification engineers who have a UVM environment and want to write scenarios
for it in PSS.

This action, shortened from the [user guide](user-guide.md), tests a small copy
engine. The bench's own sequence fills the memory, and the register writes go
through the UVM register model:

```pss
component copy_engine_c : uvm_component_c {
    copy_regs_c regs;

    action copy_a {
        rand int in [1..64] n_words;

        exec body {
            run_fill_seq(comp.component_h, 0x0, n_words, 0xc0de0000);

            comp.regs.src.write_val(0x0);
            comp.regs.dst.write_val(0x800);
            comp.regs.len.write_val(n_words);

            pss_uvm_event_reset("copy_done");
            comp.regs.start.write_val(1);
            if (!pss_uvm_event_wait("copy_done", 5000)) {
                error("no copy_done event");
            }
        }
    }
}
```

A UVM sequence chooses what to run. A PSS failure is a `uvm_error` in the log:

```systemverilog
virtual task run_actions();
  pss.copy_a(8);
  pss.copy_twice_a();
endtask
```

## Before you start

- **pssc must be newer than 0.8.0**, the release on PyPI. That release stops with
  `a string result has no typed SV form here yet`. [Installing](install.md) sets
  up the current source.
- The package has been tested with Verilator only. The guide lists the other
  [limits](user-guide.md#limits).

## Where to go next

- [Installing](install.md): get the package and its tools, and run its tests.
- [User guide](user-guide.md): a complete example, then registers, back doors,
  configuration, events, your own imports and error reports.

```{toctree}
:maxdepth: 2
:hidden:

install
user-guide
```

## Related tools

- [pssc](https://psstools.github.io/pssc/): compiles the PSS model and generates
  its SystemVerilog package. pss-uvm-pkg needs it.
- [psslift](https://psstools.github.io/psslift/): reads a UVM testbench
  and writes a PSS model of it.
- [peakrdl-pss](https://psstools.github.io/peakrdl-pss/): generates a PSS
  register model from SystemRDL.
- [agent-skills-pss](https://psstools.github.io/agent-skills-pss/): teaches AI
  coding agents to write PSS models.
- [All psstools projects](https://psstools.github.io/)
