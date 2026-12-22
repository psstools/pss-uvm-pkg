"""Configuration values read from PSS (bench/tests_pkg.sv has the UVM side)."""
import pytest


@pytest.mark.parametrize("test", [
    "val_types_test", "val_str_test", "val_missing_test", "val_published_test",
    "val_lookup_test"])
def test_passes(run, test):
    r = run(test)
    assert r.passed(), r.out[-3000:]


@pytest.mark.parametrize("case,words", [
    ("int_of_str", ["'f_str'", "'uvm_test_top.env0.agent'", "as an int", '(string) "hello"']),
    ("int_of_obj", ["'f_obj'", "uvm_object"]),
    ("int_of_enum", ["'f_enum'", "mode_e", "add_int_type()"]),
    ("too_big", ["'f_big'", "does not fit 32 bits", "longint"]),
    ("int_of_published_str", ["'p_str'", "published as a string"]),
    ("str_of_int", ["'f_int'", "as a string", "(int) -11"]),
    ("str_of_published_int", ["'p_int'", "published as an int"]),
])
def test_is_one_error(run, case, words):
    r = run("val_error_test", f"+CASE={case}")
    errors = [ln for ln in r.out.splitlines() if ln.startswith("UVM_ERROR") and "[PSS_UVM]" in ln]
    assert len(errors) == 1, r.out[-3000:]
    assert r.count["UVM_ERROR"] == 1 and r.count["UVM_FATAL"] == 0, r.out[-3000:]
    for w in words:
        assert w in errors[0]
