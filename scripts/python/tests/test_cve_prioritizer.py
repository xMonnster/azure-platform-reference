import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import cve_prioritizer as cp  # noqa: E402

SAMPLE = Path(__file__).resolve().parents[1] / "sample_findings.csv"


def make(**kw):
    base = dict(
        cve="CVE-0000-0001", cvss=5.0, asset="a", environment="dev", internet_facing=False, fix_available=True
    )
    base.update(kw)
    return cp.Finding(**base)


def test_kev_on_internet_facing_is_p1():
    assert cp.score(make(cvss=6.0, kev=True, internet_facing=True)).priority == "P1"


def test_high_cvss_without_exploitation_is_not_p1():
    f = cp.score(make(cvss=9.8, environment="dev"))
    assert f.priority == "P3"
    assert f.score == 49.0


def test_score_is_capped():
    assert cp.score(make(cvss=10, kev=True, epss=1.0, environment="prod", internet_facing=True)).score == 100


def test_offline_report_from_sample(capsys):
    assert cp.main([str(SAMPLE), "--offline"]) == 0
    out = capsys.readouterr().out
    assert out.startswith("# Vulnerability remediation plan")
    assert out.index("CVE-2024-3400") < out.index("CVE-2022-40897")  # sorted by risk


def test_fail_on_threshold():
    assert cp.main([str(SAMPLE), "--offline", "--fail-on", "P2"]) == 2
