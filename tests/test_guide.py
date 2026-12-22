"""The example of docs/user-guide.md (bench/example*.*, bench/guide_pkg.sv)."""
import re
import textwrap
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parent.parent
GUIDE = REPO / "docs" / "user-guide.md"


@pytest.mark.parametrize("test", ["example_test", "guide_backend_test", "guide_override_test",
                                  "guide_config_test"])
def test_example(run, test):
    r = run(test)
    assert "Sequence 'seq': PSS actions passed" in r.out, r.out[-3000:]
    assert r.count["UVM_ERROR"] == r.count["UVM_FATAL"] == 0, r.out[-3000:]
    assert "PSSVM-ERROR" not in r.out


def test_failure(run):
    r = run("guide_failure_test")
    errors = [ln for ln in r.out.splitlines() if ln.startswith("UVM_ERROR ") and "@" in ln]
    assert errors and all("[PSSVM]" in ln and "example.pss" in ln for ln in errors), r.out[-3000:]
    assert f"{len(errors)} PSS failure(s)" in r.out


def test_guide_shows_the_tested_code():
    """Each code block of the guide is text of the file named above it."""
    blocks = re.findall(r"^(.*)\n```(?:pss|systemverilog)\n(.*?)^```$", GUIDE.read_text(),
                        re.M | re.S)
    assert blocks
    for above, code in blocks:
        m = re.fullmatch(r"<!-- from (\S+) -->", above.splitlines()[-1])
        assert m, f"no file named above:\n{code}"
        lines = (REPO / m[1]).read_text().splitlines()
        code = code.splitlines()
        assert any(textwrap.dedent("\n".join(lines[i:i + len(code)])).splitlines() == code
                   for i in range(len(lines))), f"not in {m[1]}:\n" + "\n".join(code)


def test_guide_shows_the_real_failure(run):
    def plain(text):             # without the repo's path, times and SV line numbers
        return re.sub(r"\(\d+\) @ \d+", "(N) @ N", text.replace(f"{REPO}/", "")).splitlines()
    m = re.search(r"<!-- log of guide_failure_test -->\n```text\n(.*?)^```$", GUIDE.read_text(),
                  re.M | re.S)
    log = plain(run("guide_failure_test").out)
    missing = [ln for ln in plain(m[1]) if ln not in log]
    assert not missing, "\n".join(missing)
