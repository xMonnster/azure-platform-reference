#!/usr/bin/env python3
"""Prioritise vulnerability findings so the team patches what matters first.

Scanners (Nessus/Tenable, Defender, Trivy) export thousands of rows and CVSS alone is a
poor signal. This script combines:
  * CVSS base score                      - how bad it is in theory
  * CISA KEV (Known Exploited Vulns)     - exploited in the wild right now
  * EPSS                                 - probability of exploitation in the next 30 days
  * asset context                        - prod / internet-facing / fix available

Input: CSV with columns cve,cvss,asset,environment,internet_facing,fix_available
Output: Markdown report (stdout) sorted by risk score, with an SLA per finding.

    python3 cve_prioritizer.py findings.csv               # online: fetch KEV + EPSS
    python3 cve_prioritizer.py findings.csv --offline     # CVSS + context only
"""

from __future__ import annotations

import argparse
import csv
import json
import sys
import urllib.request
from dataclasses import dataclass, field

KEV_URL = "https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json"
EPSS_URL = "https://api.first.org/data/v1/epss?cve={cves}"

# Remediation SLA in days per priority - typical for regulated (DORA/KNF-style) environments.
SLA_DAYS = {"P1": 3, "P2": 14, "P3": 30, "P4": 90}


@dataclass
class Finding:
    cve: str
    cvss: float
    asset: str
    environment: str
    internet_facing: bool
    fix_available: bool
    kev: bool = False
    epss: float = 0.0
    score: float = field(default=0.0, init=False)
    priority: str = field(default="P4", init=False)


def truthy(value: str) -> bool:
    return value.strip().lower() in {"1", "true", "yes", "y"}


def load_findings(path: str) -> list[Finding]:
    with open(path, newline="", encoding="utf-8") as fh:
        return [
            Finding(
                cve=row["cve"].strip().upper(),
                cvss=float(row["cvss"] or 0),
                asset=row["asset"].strip(),
                environment=row["environment"].strip().lower(),
                internet_facing=truthy(row["internet_facing"]),
                fix_available=truthy(row["fix_available"]),
            )
            for row in csv.DictReader(fh)
        ]


def score(f: Finding) -> Finding:
    """Risk score 0-100. Weights are deliberately simple so they can be explained in a review."""
    s = f.cvss * 5  # 0-50
    s += 25 if f.kev else 0
    s += f.epss * 15  # 0-15
    s += 5 if f.environment == "prod" else 0
    s += 5 if f.internet_facing else 0
    f.score = round(min(s, 100), 1)

    if f.kev and (f.internet_facing or f.environment == "prod"):
        f.priority = "P1"
    elif f.score >= 60:
        f.priority = "P2"
    elif f.score >= 40:
        f.priority = "P3"
    else:
        f.priority = "P4"
    return f


def fetch_json(url: str, timeout: float = 20) -> dict:
    if not url.startswith("https://"):
        raise ValueError(f"refusing non-https URL: {url}")
    req = urllib.request.Request(url, headers={"User-Agent": "cve-prioritizer"})  # noqa: S310 - checked above
    with urllib.request.urlopen(req, timeout=timeout) as resp:  # noqa: S310
        return json.load(resp)


def enrich(findings: list[Finding]) -> None:
    kev = {v["cveID"] for v in fetch_json(KEV_URL)["vulnerabilities"]}
    cves = sorted({f.cve for f in findings})
    epss: dict[str, float] = {}
    for i in range(0, len(cves), 100):  # API accepts batches
        data = fetch_json(EPSS_URL.format(cves=",".join(cves[i : i + 100])))
        epss.update({d["cve"]: float(d["epss"]) for d in data["data"]})
    for f in findings:
        f.kev = f.cve in kev
        f.epss = epss.get(f.cve, 0.0)


def render(findings: list[Finding]) -> str:
    counts = {p: sum(f.priority == p for f in findings) for p in SLA_DAYS}
    lines = [
        "# Vulnerability remediation plan",
        "",
        " | ".join(f"**{p}** {n} (SLA {SLA_DAYS[p]}d)" for p, n in counts.items()),
        "",
        "| Priority | Score | CVE | Asset | Env | KEV | EPSS | Internet | Fix |",
        "|---|---|---|---|---|---|---|---|---|",
    ]
    for f in sorted(findings, key=lambda f: (f.priority, -f.score)):
        lines.append(
            f"| {f.priority} | {f.score} | {f.cve} | {f.asset} | {f.environment} | "
            f"{'yes' if f.kev else ''} | {f.epss:.2f} | {'yes' if f.internet_facing else ''} | "
            f"{'yes' if f.fix_available else 'no - mitigate'} |"
        )
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("csv")
    parser.add_argument("--offline", action="store_true", help="skip KEV/EPSS lookups")
    parser.add_argument(
        "--fail-on", choices=SLA_DAYS, help="exit 2 if any finding is at this priority or higher"
    )
    args = parser.parse_args(argv)

    findings = load_findings(args.csv)
    if not args.offline:
        enrich(findings)
    for f in findings:
        score(f)
    print(render(findings))

    if args.fail_on and any(f.priority <= args.fail_on for f in findings):
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
