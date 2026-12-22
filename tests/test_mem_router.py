"""PSS memory and register accesses (bench/tests_pkg.sv has the UVM side)."""
import pytest

BUS_MODES = {"simple": 0, "responses": 1, "pipelined": 2}


@pytest.mark.parametrize("mode", BUS_MODES)
@pytest.mark.parametrize("test", [
    "mem_widths_test", "mem_reg_test", "mem_split_test", "mem_parallel_test"])
def test_every_driver_style(run, test, mode):
    r = run(test, f"+BUS_MODE={BUS_MODES[mode]}")
    assert r.passed(), r.out[-3000:]


@pytest.mark.parametrize("test", [
    "mem_select_test", "mem_by_hand_test", "mem_backend_test", "mem_backend_reg_test",
    "mem_backend_only_test", "mem_override_test", "mem_word_map_test", "mem_sub_block_test"])
def test_passes(run, test):
    r = run(test)
    assert r.passed(), r.out[-3000:]


def _reports(r, severity):
    return [ln for ln in r.out.splitlines() if ln.startswith(severity) and "[PSS_UVM]" in ln]


@pytest.mark.parametrize("case,words", [
    ("raw_error", ["32-bit write at 'he100", "failed on the bus", "uvm_test_top.bus0.sqr"]),
    ("reg_error", ["32-bit read at 'he000", "failed on the bus", "bus0_regs.bad"]),
    ("several_regs", ["several maps", "'h1010", "bus0_regs.map", "bus1_regs.map", "use_reg_block()"]),
    ("several_bus", ["several maps", "'h2000", "bus0_regs.map", "bus1_regs.map", "use_reg_block()"]),
    ("strict", ["'h2000", "set_strict()"]),
    ("part_of_reg", ["8-bit write at 'h1011", "part of the register 'bus0_regs.ctrl'"]),
    ("beside_reg", ["'h1031", "bus0_regs.narrow"]),
    ("no_backend", ["mem_poke of 4 bytes at 'h1010", "add_backend()"]),
    ("past_backend", ["mem_peek of 4 bytes at 'h40fe", "no backend has 'h4100"]),
    ("peek_size", ["mem_peek at 'h4000 of 16 bytes", "1 to 8"]),
])
def test_is_one_error(run, case, words):
    r = run("mem_error_test", f"+CASE={case}")
    errors = _reports(r, "UVM_ERROR")
    assert len(errors) == 1, r.out[-3000:]
    assert r.count["UVM_ERROR"] == 1 and r.count["UVM_FATAL"] == 0, r.out[-3000:]
    for w in words:
        assert w in errors[0]


@pytest.mark.parametrize("case,words", [
    ("no_map", ["32-bit write at 'h1010", "use_reg_block()", "use_bus()"]),
    ("overlap", ["add_backend('h3f00, 'h101)", "'h4000 to 'h40ff"]),
    ("backend_size", ["add_backend('hfffffffffffff000, 'h1001)"]),
    ("wrong_root", ["'uvm_test_top.env0'", "bus0_regs.map", "not below the root"]),
])
def test_is_fatal(run, case, words):
    r = run("mem_error_test", f"+CASE={case}")
    fatals = _reports(r, "UVM_FATAL")
    assert len(fatals) == 1, r.out[-3000:]
    for w in words:
        assert w in fatals[0]
    # Creating the model needs no map; only the first access does.
    if case == "no_map":
        assert r.out.index("model created") < r.out.index("UVM_FATAL")
