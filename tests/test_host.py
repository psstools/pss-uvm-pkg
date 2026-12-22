"""PSS actions run by a UVM sequence (bench/tests_pkg.sv has the UVM side)."""
import re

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


def test_pss_fatal_while_loading_is_shown(run):
    """Loading builds the model: its output comes before the one uvm_fatal."""
    r = run("host_fail_test", "+CASE=bad_config")
    one_report(r, "UVM_FATAL", ["[PSS_UVM]", "bad_top.zbc"])
    lines = r.out.splitlines()
    at = lines.index("before fatal")
    assert lines[at + 1] == "PSS fatal (status 5): bad config"
    assert lines[at + 2].startswith("PSSVM-ERROR: load bad_top.zbc: ")
    assert lines[at + 3].startswith("UVM_FATAL ")


@pytest.mark.parametrize("case", ["fatal", "fatal_catcher"])
def test_pss_fatal_is_one_report(run, case):
    r = run("host_fail_test", f"+CASE={case}")
    one_report(r, "UVM_FATAL", ["[PSS] ", "fatal (status 7): cannot go on"])
    assert "1 PSS failure(s)" in r.out
    # pssvm_report_catcher does not hand it back to the engine as a bench failure
    assert "PSSVM: uvm" not in r.out


def test_pss_fatal_demoted_still_fails_the_sequence(run):
    r = run("host_fail_test", "+CASE=fatal_demoted")
    assert r.count["UVM_ERROR"] == r.count["UVM_FATAL"] == 0, r.out[-3000:]
    assert r.out.count("fatal (status 7): cannot go on\n") == 1, r.out[-3000:]
    assert "1 PSS failure(s)" in r.out and "body finished" in r.out


def test_pss_fatal_override_goes_on(run):
    r = run("host_fail_test", "+CASE=fatal_override")
    one_report(r, "UVM_ERROR", ["[PSS] ", "fatal (status 7): cannot go on"])
    assert "1 PSS failure(s)" in r.out and "body finished" in r.out


LEVELS = ["none", "low", "medium", "high", "full"]


@pytest.mark.parametrize("args,shown", [
    ([], 3),                                                 # UVM's default, UVM_MEDIUM
    (["+UVM_VERBOSITY=UVM_NONE"], 1),
    (["+UVM_VERBOSITY=UVM_LOW"], 2),
    (["+UVM_VERBOSITY=UVM_HIGH"], 4),
    (["+UVM_VERBOSITY=UVM_FULL"], 5),
    (["+MODEL_VERBOSITY=0"], 1),                             # the root component's own
    (["+UVM_VERBOSITY=UVM_LOW", "+MODEL_VERBOSITY=400"], 5),
    (["+UVM_VERBOSITY=UVM_FULL", "+pssvm.verbosity=1"], 2),  # the engine leaves out more
])
def test_pss_output_follows_the_uvm_verbosity(run, args, shown):
    r = run("host_output_test", *args)
    assert r.passed(), r.out[-3000:]
    info = re.findall(r"^UVM_INFO .*@ 0: (\S+) \[(PSS|BENCH)\] (.*)$", r.out, re.M)
    init = ["in init_down", "in init_up"] if shown >= 2 else []
    assert [text for _, _, text in info] == [
        *init, "created", "print 5", *(f"level {n}" for n in LEVELS[:shown]), "body finished"]
    assert {who for who, id_, _ in info if id_ == "PSS"} == {"uvm_test_top.model"}
