"""PSS actions run by a UVM sequence (bench/tests_pkg.sv has the UVM side)."""
import pytest


@pytest.mark.parametrize("test", ["host_pass_test", "host_default_seq_test", "host_kill_test"])
def test_passes(run, test):
    r = run(test)
    assert r.passed(), r.out[-3000:]


def one_report(r, severity, words):
    """The test fails with this report and no other."""
    reports = [ln for ln in r.out.splitlines() if ln.startswith(severity + " ") and "@" in ln]
    assert len(reports) == 1, r.out[-3000:]
    assert r.count["UVM_ERROR"] + r.count["UVM_FATAL"] == 1, r.out[-3000:]
    for w in words:
        assert w in reports[0]


FAIL_A = ["[PSSVM]", "fail_a: ", "got 3, not 4"]


@pytest.mark.parametrize("case,words", [
    ("by_name", FAIL_A), ("in_turn", FAIL_A), ("forked", FAIL_A), ("listener_twice", FAIL_A),
    ("parallel", FAIL_A),
    ("bench_error", ["[CHECK]", "bench_fail_a"]),
    ("bench_error_catcher", ["[CHECK]", "bench_fail_a"]),
    ("unknown", ["[PSSVM]", "no exported action 'nothing_a'"]),
])
def test_failure_is_one_error(run, case, words):
    r = run("host_fail_test", f"+CASE={case}")
    one_report(r, "UVM_ERROR", words)
    assert "body finished" in r.out


@pytest.mark.parametrize("case,words", [
    ("no_action", ["[PSS_UVM]", "nothing to run"]),
    ("no_top", ["[PSS_UVM]", "'by_name'", "has no PSS model"]),
    ("bad_image", ["[PSS_UVM]", "nothing.zbc"]),
])
def test_mistake_is_one_fatal(run, case, words):
    one_report(run("host_fail_test", f"+CASE={case}"), "UVM_FATAL", words)


def test_pss_fatal_is_one_report(run):
    r = run("host_fail_test", "+CASE=fatal")
    assert r.count["UVM_ERROR"] + r.count["UVM_FATAL"] == 1, r.out[-3000:]
    assert "cannot go on" in r.out
