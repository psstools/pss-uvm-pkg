# Installing

pss-uvm-pkg is PSS and SystemVerilog source: there is nothing to build, and it is
not on PyPI. You need

- [pssc](https://psstools.github.io/pssc/), newer than release 0.8.0;
- a UVM library;
- a simulator. Verilator is the one that has been tested.

[IVPM](https://github.com/fvutils/ivpm) fetches all of them, and
[direnv](https://direnv.net) puts them on your `PATH`.

## In your own project

Name the package in `ivpm.yaml`. `dep-set: dev` also brings pssc from source, UVM
and Verilator:

```yaml
package:
  name: my-bench
  dep-sets:
    - name: default-dev
      deps:
        - name: pss-uvm-pkg
          url: https://github.com/psstools/pss-uvm-pkg.git
          dep-set: dev
```

Load the tools' environment in `.envrc`:

```sh
source_env packages/packages.envrc
```

Then fetch everything and check:

```console
$ ivpm update
$ direnv allow .
$ which pssc verilator
```

Both must be below your project's `packages/`. Do not go by `pssc --version`: the
current source still reports `0.8.0`, like the release that is too old.

The sources are now in `packages/`. For the commands of the
[user guide](user-guide.md#compiling-and-running), set:

```sh
export PSS_UVM=$PWD/packages/pss-uvm-pkg
export UVM=$PWD/packages/uvm/src
```

If you have your own pssc, UVM and simulator, use `dep-set: use`, which fetches
this package alone, or clone the repository.

## Which files to compile

| File | Give it to |
|---|---|
| `src/pss/pss_uvm_pkg.pss` | `pssc build`, before your model |
| `src/sv/pss_uvm_pkg.sv` | the simulator, after UVM |
| `src/sv/pss_uvm_pssvm_pkg.sv` | the simulator, after `pss_uvm_pkg.sv` and pssc's packages |

Both SystemVerilog files need `src/sv` on the include path. The user guide has the
full command, with pssc's own files in the right order.

## Running the package's tests

The tests build one UVM bench with Verilator, which takes a minute or two, and run
the example of the user guide in it:

```console
$ git clone https://github.com/psstools/pss-uvm-pkg
$ cd pss-uvm-pkg
$ ivpm update
$ direnv allow .
$ direnv exec . python -m pytest tests -q
```

Logs are in `build/tests/`.
