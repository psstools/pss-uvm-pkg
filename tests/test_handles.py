"""Component lookup and handles (bench/tests_pkg.sv has the UVM side)."""
import pytest


@pytest.mark.parametrize("test", [
    "find_test", "two_roots_test", "unconfigured_test", "sequence_test",
    "overlap_test"])
def test_passes(run, test):
    r = run(test)
    assert r.passed(), r.out[-3000:]


def test_component_type(run):
    r = run("component_test")
    assert r.passed(), r.out[-3000:]


@pytest.mark.parametrize("test,words", [
    ("missing_target_test", ["'agent.nope'", "'uvm_test_top.env0'"]),
    ("missing_solve_test", ["'agent.sqr'", "set_root()"]),
    ("wrong_type_test", ["'uvm_test_top.env0'", "type env", "sequencer"]),
    ("bad_handle_test", ["not a handle", "sequencer"]),
])
def test_is_fatal(run, test, words):
    r = run(test)
    fatals = [ln for ln in r.out.splitlines() if ln.startswith("UVM_FATAL") and "[PSS_UVM]" in ln]
    assert len(fatals) == 1, r.out[-3000:]
    for w in words:
        assert w in fatals[0]
    assert r.count.get("UVM_ERROR") == 0
