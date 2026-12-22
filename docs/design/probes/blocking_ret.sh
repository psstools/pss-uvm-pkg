#!/bin/sh
# usage: blocking_ret.sh <workdir>. Needs pssc and verilator on PATH.
set -e
here=$(cd "$(dirname "$0")" && pwd); mkdir -p "$1"; cd "$1"; export PSSC_NO_DAEMON=1
pssc build -o b.zbc --root pss_top --api --export-action '*' --native "$here/blocking_ret.pss" </dev/null
pssc sv-api -o b_pkg.sv b.zbc </dev/null
grep 'pure virtual.*run_rd_seq' b_pkg.sv
V=$(pssc sv-pssvm-path); I=$(pssc sv-pssvm-path --rt-bc-incdir); L=$(pssc sv-pssvm-path --lib)
verilator --binary --timing -Wno-fatal --timescale 1ns/1ns -j 2 --top top +incdir+$I \
  "$(pssc sv-pssvm-path --rt-bc c)" $V/pssvm_pkg.sv $V/pssc_reg_pkg.sv b_pkg.sv "$here/blocking_ret.sv" \
  -LDFLAGS "$L -Wl,-rpath,$(dirname $L)" > v.log 2>&1 || { grep -A3 '%Error' v.log | head; exit 1; }
./obj_dir/Vtop
