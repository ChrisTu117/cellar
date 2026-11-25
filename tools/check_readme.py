#!/usr/bin/env python3
"""Checks that the README does not promise what is not tested: every test it
names exists, numbers it quotes match the code, linked files exist, and it does
not call the project the first or only of its kind."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
text = (ROOT / "README.md").read_text()
tests = "\n".join(p.read_text() for p in ROOT.glob("gno/*/*_test.gno"))
code = "\n".join(p.read_text() for p in ROOT.glob("gno/*/*.gno") if not p.name.endswith("_test.gno"))
errors = []


def need(ok, message):
    if not ok:
        errors.append(message)


named = sorted(set(re.findall(r"`(Test\w+)`", text)))
need(len(named) > 30, "the README names too few tests")
for t in named:
    need(f"func {t}(" in tests, f"README names {t}, which does not exist")
table = text.split("## What is checked")[1].split("## Run the checks")[0]
for row in re.findall(r"^\| (.+?) \| (.+) \|$", table, re.M)[1:]:
    if row[0].startswith("---"):
        continue
    need("Test" in row[1] or "tools/" in row[1], f"claim without a check: {row[0]}")

for target in re.findall(r"\]\((?!https?:)([^)#]+)\)", text):
    need((ROOT / target).exists(), f"README links to {target}, which does not exist")
for target in re.findall(r"`(tools/[\w/.]+)", text):
    need((ROOT / target).exists(), f"README mentions {target}, which does not exist")

functions = len(re.findall(r'^\t\t\{"\w+", "[A-Z]+\(', code, re.M))
need(f"{functions} functions" in text, f"there are {functions} functions")
for name, value in {"MaxRows   = 200": "200 rows", "maxBlock  = 400": "400 cells", "maxGrants = 32": "32 grants",
                    "maxLocks  = 32": "32 locks", "maxCharts = 4": "4 charts", "MaxSource = 256": "256 bytes"}.items():
    need(name in code and value in text, f"{value} does not match the code")
cases = int(re.search(r"numCaseCount = (\d+)", tests).group(1))
need(cases >= 6000, f"only {cases} arithmetic cases")
model = int(re.search(r"modelCaseCount = (\d+)", tests).group(1))
need(f"{model} random formulas" in text, f"there are {model} model cases")
need(tests.count("func TestGas_") == 12, "the README counts twelve gas tests")

for line in text.splitlines():
    if re.search(r"\b(the|world'?s) (first|only)\b|\bfirst[- ]ever\b|\bunique\b", line, re.I):
        need("is not the first" in line, f"boast: {line}")
for p in [ROOT / "README.md", *ROOT.glob("gno/*/*"), *ROOT.glob("tools/**/*")]:
    if p.is_file() and p.suffix != ".pyc" and p.name != "check_readme.py":
        need(not re.search(r"(?<![\w.])/(?:home|Users|root|data|tmp|var)/\w", p.read_text()), f"{p.name} contains a path of the author's machine")
if errors:
    sys.exit("\n".join(errors))
print(f"README: {len(named)} named tests exist, numbers and links match")
