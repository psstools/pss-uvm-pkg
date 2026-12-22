"""Builds one UVM bench for the whole session and runs tests of it by name.

Everything goes to build/tests in the repo; logs are build/tests/*.log.
"""
import hashlib
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parent.parent
BENCH = REPO / "tests" / "bench"
BUILD = REPO / "build" / "tests"
UVM = REPO / "packages" / "uvm" / "src"
MODELS = {"pss_top": ["handles.pss"], "plain_top": ["handles.pss"], "solve_top": ["solve.pss"],
          "mem_top": ["mem.pss"], "val_top": ["values.pss"],
          "evt_top": ["events.pss"], "host_top": ["host.pss"],
          "example_top": ["example.pss"],
          "bad_top": ["bad.pss"]}  # root: sources
# Loaded only. Verilator cannot compile a generated package that no class uses.
IMAGE_ONLY = {"bad_top"}


def _run(cmd, log, timeout):
    env = dict(os.environ, PSSC_NO_DAEMON="1")
    with open(log, "w") as f:
        rc = subprocess.run([str(c) for c in cmd], cwd=BUILD, env=env, stdin=subprocess.DEVNULL,
                            stdout=f, stderr=subprocess.STDOUT, timeout=timeout).returncode
    return rc, Path(log).read_text()


def _must(cmd, name, timeout=1800):
    log = BUILD / f"{name}.log"
    rc, out = _run(cmd, log, timeout)
    if rc:
        errors = [ln for ln in out.splitlines() if "rror" in ln][:20]
        pytest.fail(f"{name} failed, see {log}\n" + "\n".join(errors or out.splitlines()[-20:]),
                    pytrace=False)
    return out


def _sv_path(*args):
    return subprocess.run(["pssc", "sv-pssvm-path", *args], check=True, text=True,
                          stdout=subprocess.PIPE).stdout.strip()


def _digest(cmd, paths):
    h = hashlib.sha256("\0".join(map(str, cmd)).encode())
    for p in paths:
        for f in sorted(p.rglob("*.sv*")) if p.is_dir() else [p]:
            h.update(f"{f}\0".encode() + hashlib.sha256(f.read_bytes()).digest())
    return h.hexdigest()


@pytest.fixture(scope="session")
def bench():
    """Path of the simulation executable."""
    for tool in ("pssc", "verilator"):
        if not shutil.which(tool):
            pytest.fail(f"{tool} is not on PATH; run through `direnv exec .`", pytrace=False)
    BUILD.mkdir(parents=True, exist_ok=True)
    rt_pkgs = []
    for root, srcs in MODELS.items():
        _must(["pssc", "build", "-o", f"{root}.zbc", "--root", root, "--api",
               "--export-action", "*", "--native", REPO / "src/pss/pss_uvm_pkg.pss",
               *(BENCH / s for s in srcs)], f"pssc_{root}")
        if root in IMAGE_ONLY:
            continue
        _must(["pssc", "sv-api", "-o", f"{root}_rt_pkg.sv", f"{root}.zbc"], f"svapi_{root}")
        rt_pkgs.append(f"{root}_rt_pkg.sv")
    share, lib = Path(_sv_path()), Path(_sv_path("--lib"))
    rt_inc = _sv_path("--rt-bc-incdir")
    cmd = ["verilator", "--binary", "--timing", "-Wno-fatal", "-Wno-lint", "-Wno-style",
           "--timescale", "1ns/1ns", "-j", "2", "--top", "top", "+define+UVM_NO_DPI",
           "-CFLAGS", "-O0", f"+incdir+{UVM}", f"+incdir+{rt_inc}",
           f"+incdir+{REPO / 'src/sv'}",
           UVM / "uvm_pkg.sv", _sv_path("--rt-bc", "c"), share / "pssvm_pkg.sv",
           share / "pssc_reg_pkg.sv", share / "pssvm_uvm_pkg.sv",
           REPO / "src/sv/pss_uvm_pkg.sv", REPO / "src/sv/pss_uvm_pssvm_pkg.sv", *rt_pkgs,
           BENCH / "bench_pkg.sv", BENCH / "tests_pkg.sv",
           BENCH / "example_env_pkg.sv", BENCH / "example_pkg.sv", BENCH / "guide_pkg.sv",
           BENCH / "top.sv",
           "-LDFLAGS", f"{lib} -Wl,-rpath,{lib.parent}"]
    exe, stamp = BUILD / "obj_dir" / "Vtop", BUILD / "verilator.stamp"
    # Rebuild only when the command or any source has changed: it takes a minute.
    digest = _digest(cmd, [UVM, Path(rt_inc), REPO / "src/sv", lib, Path(shutil.which("verilator")),
                           *(p for p in (BUILD / str(a) for a in cmd) if p.is_file())])
    if not (exe.exists() and stamp.exists() and stamp.read_text() == digest):
        stamp.unlink(missing_ok=True)
        _must(cmd, "verilator")
        stamp.write_text(digest)
    return exe


class Result:
    def __init__(self, out):
        self.out = out
        self.count = {s: int(n) for s, n in
                      re.findall(r"^(UVM_(?:WARNING|ERROR|FATAL)) *: *(\d+)", out, re.M)}

    def passed(self):
        return ("body finished" in self.out and self.count.get("UVM_ERROR") == 0
                and self.count.get("UVM_FATAL") == 0 and "PSSVM-ERROR" not in self.out)


@pytest.fixture
def run(bench):
    def run(test, *plusargs):
        log = "-".join([test, *(a.strip("+").replace("=", "_") for a in plusargs)])
        _, out = _run([bench, f"+UVM_TESTNAME={test}", *plusargs], BUILD / f"{log}.log", 120)
        return Result(out)
    return run
