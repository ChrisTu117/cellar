#!/usr/bin/env python3
"""End to end check on a local gnodev chain.

Writes a list of unsigned genesis transactions (gnodev does not check the
signatures of genesis transactions, so no key is involved), starts gnodev with
them, and then checks the state of the chain through its RPC port: balances,
cells, pages, and that forbidden transactions changed nothing.

    GNOROOT=... python3 tools/e2e/flow.py            # run and check
    GNOROOT=... python3 tools/e2e/flow.py --serve    # leave the chain running

Needs gnodev on PATH. Uses only the Python standard library.
"""
import base64
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CELLAR = "gno.land/r/dev/cellar/v1"
POT = "gno.land/r/dev/cellar/pot/v1"
POT1 = "g1k7nayvgx6m4qk929dm8yuq5aq87kfk7tvqxvj0"  # address of pot 1; checked below
RPC = os.environ.get("E2E_RPC", "127.0.0.1:36657")
WEB = os.environ.get("E2E_WEB", "127.0.0.1:38888")
DEPLOYER = "g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5"  # gnodev's default


def address(name: str) -> str:
    """A bech32 address that nobody has a key for."""
    data = name.encode().ljust(20, b"_")[:20]
    charset = "qpzry9x8gf2tvdw0s3jn54khce6mua7l"
    acc = bits = 0
    five = []
    for b in data:
        acc = (acc << 8) | b
        bits += 8
        while bits >= 5:
            bits -= 5
            five.append((acc >> bits) & 31)

    def polymod(values):
        chk = 1
        for v in values:
            top = chk >> 25
            chk = (chk & 0x1FFFFFF) << 5 ^ v
            for i, g in enumerate((0x3B6A57B2, 0x26508E6D, 0x1EA119FA, 0x3D4233DD, 0x2A1462B3)):
                chk ^= g if (top >> i) & 1 else 0
        return chk

    hrp = [ord("g") >> 5, 0, ord("g") & 31]
    p = polymod(hrp + five + [0] * 6) ^ 1
    five += [(p >> 5 * (5 - i)) & 31 for i in range(6)]
    return "g1" + "".join(charset[v] for v in five)


HOST, ANNA, BEN, CLEO = (address(n) for n in ("host", "anna", "ben", "cleo"))
BAKERS = [address("baker_" + n) for n in ("rye", "oat", "fig")]
PASSER = address("passer_by")

txs = []


def call(who, func, *args, pkg=CELLAR, send=""):
    txs.append({"tx": {
        "msg": [{"@type": "/vm.m_call", "caller": who, "send": send, "pkg_path": pkg,
                 "func": func, "args": [str(a) for a in args], "max_deposit": ""}],
        "fee": {"gas_wanted": "500000000", "gas_fee": "500000ugnot"},
        "signatures": [{"pub_key": None, "signature": ""}], "memo": ""}})


def send(who, to, coins):
    txs.append({"tx": {
        "msg": [{"@type": "/bank.MsgSend", "from_address": who, "to_address": to, "amount": coins}],
        "fee": {"gas_wanted": "10000000", "gas_fee": "10000ugnot"},
        "signatures": [{"pub_key": None, "signature": ""}], "memo": ""}})


def story(pot_address):
    # 1. A bake-off: three judges, one formula, one pot.
    s = "bakeoff"
    call(HOST, "NewSheet", s, "Tavern bake-off", 8, 8)
    call(HOST, "Paste", s, "A1", "Entry|Anna|Ben|Cleo|Total|Prize share|Baker")
    call(HOST, "Paste", s, "A2", "\n".join(f"{n}||||||{b}" for n, b in zip(("Rye loaf", "Oat cakes", "Fig tart"), BAKERS)))
    call(HOST, "Set", s, "E2", "=SUM(B2:D2)")
    call(HOST, "Copy", s, "E2", "E3:E4")
    call(HOST, "Set", s, "F2", "=CHOOSE(RANK(E2,E$2:E$4),3,2,1)")
    call(HOST, "Copy", s, "F2", "F3:F4")
    call(HOST, "Set", s, "A6", "All scores in?")
    call(HOST, "Set", s, "E6", "=COUNT(B2:D4)=9")
    call(HOST, "Set", s, "A7", "Winner")
    call(HOST, "Set", s, "E7", '=IF(E6,XLOOKUP(MAX(E2:E4),E2:E4,A2:A4),"not yet")')
    for col, judge in zip("BCD", (ANNA, BEN, CLEO)):
        call(HOST, "Entrust", s, f"{col}2:{col}4", judge)
    call(HOST, "Lock", s, "E2:G4")
    call(HOST, "Lock", s, "E6")
    call(HOST, "AddChart", s, "bar", "Scores", "A2:A4", "E2:E4")
    call(HOST, "Open", s, "G2:G4", "F2:F4", "E6", 1000000, pkg=POT)
    send(HOST, pot_address, "6000001ugnot")

    call(ANNA, "Paste", s, "B2", "7\n9\n8")
    call(BEN, "Paste", s, "C2", "6\n9\n9")

    # 2. Everything below must be refused and leave no trace.
    call(HOST, "Set", s, "B2", "10")  # the host has no say over a judge
    call(HOST, "Set", s, "F2", "100")  # locked
    call(ANNA, "Set", s, "F2", "100")
    call(BEN, "Paste", s, "C3", "1\n1\n1")  # C5 is not Ben's, so nothing changes
    call(PASSER, "Set", s, "D2", "10")
    call(HOST, "Revoke", s, "B2:B4", ANNA)
    call(PASSER, "Settle", 1, pkg=POT)  # a score is missing

    call(CLEO, "Paste", s, "D2", "8\n7\n9")

    # 3. An open list.
    p = "potluck"
    call(HOST, "NewSheet", p, "Friday potluck", 4, 20)
    call(HOST, "Paste", p, "A1", "Guest|Dish|Serves|Added by")
    call(HOST, "Set", p, "D2", '=IF(A2="","",LEFT(EDITOR(A2),8))')
    call(HOST, "Copy", p, "D2", "D3:D8")
    call(HOST, "Set", p, "A10", "Total")
    call(HOST, "Set", p, "C10", "=SUM(C2:C8)")
    call(HOST, "Grant", p, "A2:C8", "anyone")
    call(ANNA, "AddRow", p, "A2:C8", "Anna | Barley soup | 6")
    call(BEN, "AddRow", p, "A2:C8", "Ben | Dark bread | 8")
    call(BEN, "Set", p, "A2", "Ben")  # refused: Anna's cell
    call(PASSER, "Set", p, "C4", "=1/0")  # refused: visitors enter data only
    call(CLEO, "AddRow", p, "A2:C8", "Cleo | <b>Pie</b> | 4")

    # 4. A live view of the chain.
    t = "vault"
    call(HOST, "NewSheet", t, "Tavern vault", 4, 10)
    call(HOST, "Paste", t, "A1", "Account|Address|GNOT|Share")
    call(HOST, "Paste", t, "A2", f"Pot|{pot_address}\nPasser-by|{PASSER}")
    call(HOST, "Set", t, "C2", "=BALANCE(B2)")
    call(HOST, "Copy", t, "C2", "C3")
    call(HOST, "Set", t, "C4", "=SUM(C2:C3)")
    call(HOST, "Set", t, "A4", "Total")
    call(HOST, "Set", t, "D2", "=BAR(C2,C$4,8)")
    call(HOST, "Copy", t, "D2", "D3")
    call(HOST, "Set", t, "A6", "Best cake")
    call(HOST, "Set", t, "C6", "=bakeoff!E7")

    # 5. A sheet made to be slow: a full page of long texts and formulas that
    # compare all of them. It must still show, within the query gas limit.
    w = "stress"
    call(HOST, "NewSheet", w, "Stress", 26, 60)
    line = "|".join(["x" * 200 + "*_[]" for _ in range(25)])
    for first in (1, 16):
        call(HOST, "Paste", w, f"A{first}", "\n".join([line] * 15))
    call(HOST, "Paste", w, "Z1", "\n".join(['=COUNTIF($A$1:$Y$30,A1)&REPT("y",400)'] * 30))

    # 6. Payout.
    call(PASSER, "Settle", 1, pkg=POT)
    call(PASSER, "Settle", 1, pkg=POT)  # refused: one ugnot cannot be divided


def query(path, data):
    url = f"http://{RPC}/abci_query?" + urllib.parse.urlencode({"path": f'"{path}"', "data": "0x" + data.encode().hex()})
    res = json.load(urllib.request.urlopen(url, timeout=60))["result"]["response"]["ResponseBase"]
    if res.get("Error"):
        raise RuntimeError(res.get("Log") or res["Error"])
    return base64.b64decode(res["Data"] or "").decode()


def qeval(pkg, expr):
    return query("vm/qeval", f"{pkg}.{expr}")


def text(sheet, cell):
    m = re.match(r'\("((?:[^"\\]|\\.)*)" string\)', qeval(CELLAR, f'Text("{sheet}","{cell}")'))
    return json.loads('"' + m.group(1) + '"')


def ugnot(addr):
    m = re.search(r"(\d+)ugnot", query(f"bank/balances/{addr}", ""))
    return int(m.group(1)) if m else 0


failures = 0


def check(what, got, want):
    global failures
    ok = got == want
    failures += not ok
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f": got {got!r}, want {want!r}"))


def start(txs_file, workspace, log, home):
    funds = [f"-add-account={a}=1000000000ugnot" for a in (HOST, ANNA, BEN, CLEO, PASSER)]
    proc = subprocess.Popen(
        ["gnodev", "local", "-C", str(workspace), "-home", str(home), "-no-watch", "-node-rpc-listener", RPC,
         "-deploy-key", DEPLOYER, "-web-listener", WEB, "-web-help-remote", RPC, "-log-format", "json", "-txs-file", str(txs_file), *funds],
        stdout=log, stderr=subprocess.STDOUT, env={**os.environ, "GNOHOME": str(home)})
    for _ in range(240):
        if proc.poll() is not None:
            sys.exit("gnodev stopped; see " + log.name)
        try:
            query("vm/qeval", CELLAR + '.Exists("x")')
            return proc
        except Exception:
            time.sleep(0.5)
    proc.kill()
    sys.exit("gnodev did not start; see " + log.name)


def main():
    tmp = Path(tempfile.mkdtemp(prefix="cellar-e2e-"))
    subprocess.run([str(ROOT / "tools/workspace.sh"), str(tmp / "ws")], check=True)
    log = open(tmp / "gnodev.log", "w")

    story(POT1)
    (tmp / "txs.jsonl").write_text("\n".join(json.dumps(t) for t in txs) + "\n")

    proc = start(tmp / "txs.jsonl", tmp / "ws", log, tmp / "home")
    try:
        checks(POT1, log)
        if "--serve" in sys.argv:
            print(f"pages: http://{WEB}/r/dev/cellar/v1  (stop with Ctrl-C)")
            proc.wait()
    finally:
        proc.kill()
    if failures:
        sys.exit(f"{failures} checks failed; log in {log.name}")
    shutil.rmtree(tmp)
    print("all end to end checks passed")


REFUSED = [
    "cellar: B2 is not yours to write",
    "cellar: F2 is locked for good",
    "cellar: F2 is locked for good",
    "cellar: C5 is not yours to write",
    "cellar: D2 is not yours to write",
    "cellar: what was entrusted cannot be taken back",
    "pot: E6 is not TRUE yet",
    "cellar: A2 was filled by someone else",
    "cellar: C4 takes data from visitors, not formulas",
    "pot: there is nothing to pay out",
]


def checks(pot, log):
    refused = [json.loads(line)["Node"]["err"] for line in Path(log.name).read_text().splitlines()
               if '"unable to deliver tx"' in line]
    check("ten transactions were refused, each for its own reason", refused, REFUSED)
    check("pot address", qeval(POT, "Address(1)").split('"')[1], pot)
    check("judge scores", [text("bakeoff", c) for c in ("B2", "B3", "B4", "C3", "D4")], ["7", "9", "8", "9", "9"])
    check("totals", [text("bakeoff", c) for c in ("E2", "E3", "E4")], ["21", "25", "26"])
    check("shares", [text("bakeoff", c) for c in ("F2", "F3", "F4")], ["1", "2", "3"])
    check("winner", text("bakeoff", "E7"), "Fig tart")
    check("refused writes left no trace", qeval(CELLAR, 'Source("bakeoff","C5")').split('"')[1], "")
    # 6000001 ugnot by shares 1:2:3, worked out by hand
    check("payout", [ugnot(b) for b in BAKERS], [1000000, 2000000, 3000000])
    check("rest stays in the pot", ugnot(pot), 1)
    check("guests", [text("potluck", c) for c in ("A2", "A3", "A4")], ["Anna", "Ben", "Cleo"])
    check("potluck total", text("potluck", "C10"), "18")
    check("visitor formula refused", text("potluck", "C4"), "4")
    check("who added", text("potluck", "D3"), BEN[:8])
    check("live balance", text("vault", "C2"), "0.000001")
    check("cell of another sheet", text("vault", "C6"), "Fig tart")
    for page in ("", "bakeoff", "bakeoff/E2", "bakeoff/edit", "bakeoff/rules", "bakeoff/rows", "bakeoff/formulas", "bakeoff/csv",
                 "potluck", "vault", "help", "new", "all"):
        body = query("vm/qrender", f"{CELLAR}:{page}")
        check(f"page {page or '/'} renders", len(body) > 100 and "<b>" not in body.replace("\\<b", ""), True)
    body = query("vm/qrender", f"{CELLAR}:stress")
    check("slow sheet still shows", (body.count("xxxx") > 200, "LIMIT" in body), (True, True))
    check("slow sheet as CSV", "xxx" in query("vm/qrender", f"{CELLAR}:stress/csv"), True)
    check("pot page", "Pot 1" in query("vm/qrender", f"{POT}:1"), True)
    html = urllib.request.urlopen(f"http://{WEB}/r/dev/cellar/v1:bakeoff", timeout=60).read().decode()
    check("gnoweb shows the sheet", all(w in html for w in ("Tavern bake-off", "Fig tart", "data:image/svg+xml")), True)


if __name__ == "__main__":
    main()
