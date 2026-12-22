"""Events and delays from PSS (bench/tests_pkg.sv has the UVM side)."""
import pytest


@pytest.mark.parametrize("test", [
    "evt_wait_test", "evt_trigger_test", "evt_parallel_test", "evt_between_test",
    "evt_delay_test"])
def test_passes(run, test):
    r = run(test)
    assert r.passed(), r.out[-3000:]


@pytest.mark.parametrize("case,severity,words", [
    ("no_clock", "UVM_FATAL", ["3 cycles", "clock ''", "Call set_clock(clock) on"]),
    ("no_named_clock", "UVM_FATAL", ["clock 'slow'", 'set_clock(clock, "slow")']),
    ("negative_ns", "UVM_ERROR", ["-1 ns"]),
    ("negative_cycles", "UVM_ERROR", ["-2 cycles"]),
])
def test_is_one_report(run, case, severity, words):
    r = run("evt_error_test", f"+CASE={case}")
    reports = [ln for ln in r.out.splitlines() if ln.startswith(severity) and "[PSS_UVM]" in ln]
    assert len(reports) == 1, r.out[-3000:]
    assert r.count["UVM_ERROR"] + r.count["UVM_FATAL"] == 1, r.out[-3000:]
    for w in words:
        assert w in reports[0]
