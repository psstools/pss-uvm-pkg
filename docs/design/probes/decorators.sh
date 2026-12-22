#!/bin/sh
# usage: decorators.sh <workdir>. Needs pssc and verilator on PATH.
set -e
here=$(cd "$(dirname "$0")" && pwd); mkdir -p "$1"; cd "$1"
pssc build -o d.zbc --root pss_top --api --export-action '*' "$here/decorators.pss" </dev/null
pssc sv-api -o d_pkg.sv d.zbc </dev/null
{ echo 'package gen_pkg; import pssc_reg_pkg::*;'
  echo '  class pssvm_void; function new(string name = ""); endfunction endclass'
  sed -n '/interface class pss_top_imp_if/,/^  endclass/p;/virtual class pss_top_imp_base/,/^  endclass/p' d_pkg.sv
  echo 'endpackage'; } > gen_pkg.sv
reg=$(python3 -c 'import pssc,os;print(os.path.dirname(pssc.__file__))')/share/sv/pssc_reg_pkg.sv
src="$reg gen_pkg.sv $here/decorators.sv"
verilator --binary --timing -Wno-fatal --timescale 1ns/1ns -j 2 --top top $src > v.log 2>&1 && ./obj_dir/Vtop
