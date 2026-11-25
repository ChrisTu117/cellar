#!/usr/bin/env python3
"""Reads the output of `gno test -v` for gno/cellar on standard input and fails
if a TestGas_ test used more gas than the limit below. A node stops a query at
3 billion gas; the test also pays for building its sheet, but not for loading
it from the store, so some room is kept."""
import re
import sys

LIMIT = 2_600_000_000
name, seen, bad = "", 0, 0
for line in sys.stdin:
    if m := re.match(r"=== RUN\s+(\S+)", line):
        name = m.group(1)
    if m := re.match(r"--- GAS:\s+(\d+)", line):
        if name.startswith("TestGas_"):
            gas = int(m.group(1))
            seen += 1
            bad += gas > LIMIT
            print(f"{'ok  ' if gas <= LIMIT else 'FAIL'} {name} {gas / 1e6:.0f}M gas")
        name = ""
if seen != 12 or bad:
    sys.exit(f"{seen} of 12 gas tests seen, {bad} over the limit")
