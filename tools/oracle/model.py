#!/usr/bin/env python3
"""An independent model of the formula language.

Random sheets and random formulas are made here as Python objects. Each object
knows how to print itself as a formula and, separately, what its value is, worked
out with fractions, sorted(), statistics and string methods. Nothing is parsed and
no code is shared with the Gno engine.

Writes gno/formula/model_test.gno. With --check, only compares.
"""
import math
import random
import statistics
import sys
from fractions import Fraction as F
from pathlib import Path

OUT = Path(__file__).resolve().parents[2] / "gno/formula/model_test.gno"
MAX = F(2**63 - 1, 10**6)
COLS, ROWS = "ABCDE", range(1, 9)


class Err(Exception):
    pass


def rounded(x: F, places=6) -> F:
    n = math.floor(abs(x) * F(10) ** places + F(1, 2)) / F(10) ** places
    n = n if x >= 0 else -n
    if abs(n) > MAX:
        raise Err("#NUM!")
    return n


def show(v) -> str:
    if v is None:
        return "0"
    if isinstance(v, bool):
        return "TRUE" if v else "FALSE"
    if isinstance(v, str):
        return v
    n = abs(int(v * 10**6))
    s = f"{n // 10**6}.{n % 10**6:06d}".rstrip("0").rstrip(".")
    return "-" + s if v < 0 else s


def num(v) -> F:
    if v is None:
        return F(0)
    if isinstance(v, bool):
        return F(int(v))
    if isinstance(v, str):
        raise Err("#VALUE!")
    return v


class Sheet:
    def __init__(self, rnd):
        self.cells = {}
        for c in COLS:
            for r in ROWS:
                k = rnd.random()
                if k < 0.12:
                    continue
                if c == "A" or k < 0.2:
                    self.cells[c, r] = rnd.choice(["ale", "mead", "rum", "Ale", "cider"])
                elif c == "B":
                    self.cells[c, r] = F(rnd.randint(-20, 20))
                else:
                    self.cells[c, r] = F(rnd.randint(-3000000, 9000000), 10 ** rnd.randint(0, 6))

    def source(self, at):
        v = self.cells[at]
        return v if isinstance(v, str) else show(v)


class Maker:
    def __init__(self, rnd, sheet):
        self.r, self.s = rnd, sheet

    def column(self, col=None):
        """A column of rows lo..hi: its text and its cells."""
        c = col or self.r.choice(COLS[1:])
        lo = self.r.randint(1, 4)
        hi = self.r.randint(lo + 1, 8)
        return f"{c}{lo}:{c}{hi}", [self.s.cells.get((c, i)) for i in range(lo, hi + 1)], (lo, hi)

    def numbers(self, cells):
        return [v for v in cells if isinstance(v, F)]

    def value(self, depth):
        """An arithmetic expression: text, value or Err."""
        if depth == 0 or self.r.random() < 0.2:
            if self.r.random() < 0.5:
                n = F(self.r.randint(0, 5000), 10 ** self.r.randint(0, 3))
                return show(n), n
            c, row = self.r.choice(COLS[1:]), self.r.choice(ROWS)
            return f"{c}{row}", self.s.cells.get((c, row))
        kind = self.r.choice(["+", "-", "*", "/", "neg", "agg", "agg", "round", "if", "mod", "abs", "int", "pow", "min2"])
        if kind in "+-*/":
            (ta, va), (tb, vb) = self.value(depth - 1), self.value(depth - 1)
            text = f"({ta}{kind}{tb})"
            if isinstance(va, Err) or isinstance(vb, Err):
                return text, va if isinstance(va, Err) else vb
            return text, self.safe(lambda: self.arith(kind, num(va), num(vb)))
        if kind == "agg":
            return self.aggregate()
        ta, va = self.value(depth - 1)
        if kind == "neg":
            return f"(-{ta})", self.safe(lambda: -num(va), va)
        if kind == "abs":
            return f"ABS({ta})", self.safe(lambda: abs(num(va)), va)
        if kind == "int":
            return f"INT({ta})", self.safe(lambda: F(math.floor(num(va))), va)
        if kind == "round":
            p = self.r.randint(-2, 5)
            return f"ROUND({ta},{p})", self.safe(lambda: rounded(num(va), p), va)
        if kind == "pow":
            return f"(({ta})^2)", self.safe(lambda: rounded(num(va) ** 2), va)
        if kind == "mod":
            d = self.r.choice([F(3), F(-7), F(5, 2)])
            return f"MOD({ta},{show(d)})", self.safe(lambda: num(va) - d * math.floor(num(va) / d), va)
        tb, vb = self.value(depth - 1)
        if kind == "min2":
            # two single arguments: both are converted
            f, name = self.r.choice([(min, "MIN"), (max, "MAX")])
            simple = lambda t: not t[0].isalpha() or "(" in t
            if simple(ta) and simple(tb):
                return f"{name}({ta},{tb})", self.safe(lambda: f(num(va), num(vb)), va, vb)
            return ta, va
        tc, vc = self.value(depth - 1)
        op = self.r.choice(["<", ">", "=", "<>", "<=", ">="])
        text = f"IF({ta}{op}{tb},{tc},0)"
        for v in (va, vb):
            if isinstance(v, Err):
                return text, v
        if isinstance(va, str) or isinstance(vb, str):
            return tc, vc
        a, b = num(va), num(vb)
        yes = {"<": a < b, ">": a > b, "=": a == b, "<>": a != b, "<=": a <= b, ">=": a >= b}[op]
        return text, (vc if yes else F(0))

    def arith(self, op, a, b):
        if op == "/" and b == 0:
            raise Err("#DIV/0!")
        return rounded({"+": lambda: a + b, "-": lambda: a - b, "*": lambda: a * b, "/": lambda: a / b}[op]())

    def safe(self, f, *inputs):
        for v in inputs:
            if isinstance(v, Err):
                return v
        try:
            return rounded(f())
        except Err as e:
            return e

    def aggregate(self):
        text, cells, (lo, hi) = self.column()
        xs = self.numbers(cells)
        kind = self.r.choice(["SUM", "AVERAGE", "MIN", "MAX", "COUNT", "COUNTA", "MEDIAN", "LARGE", "SMALL", "RANK",
                              "COUNTIF", "SUMIF", "COUNTIFT", "SUMIFT", "XLOOKUP", "MATCH", "INDEX", "SUMPRODUCT", "COUNTBLANK"])
        call = f"{kind}({text})"
        if kind == "SUM":
            return call, self.safe(lambda: sum(xs, F(0)))
        if kind == "AVERAGE":
            return call, self.safe(lambda: sum(xs, F(0)) / len(xs)) if xs else Err("#DIV/0!")
        if kind in ("MIN", "MAX"):
            return call, (min if kind == "MIN" else max)(xs, default=F(0))
        if kind == "COUNT":
            return call, F(len(xs))
        if kind == "COUNTA":
            return call, F(sum(v is not None for v in cells))
        if kind == "COUNTBLANK":
            return call, F(sum(v is None for v in cells))
        if kind == "MEDIAN":
            return call, self.safe(lambda: statistics.median(xs)) if xs else Err("#NUM!")
        if kind in ("LARGE", "SMALL"):
            k = self.r.randint(1, 5)
            order = sorted(xs, reverse=kind == "LARGE")
            return f"{kind}({text},{k})", order[k - 1] if k <= len(order) else Err("#NUM!")
        if kind == "RANK":
            x = self.r.choice(xs) if xs else F(1)
            return f"RANK({show(x)},{text})", F(1 + sum(y > x for y in xs)) if xs else Err("#N/A")
        if kind in ("COUNTIF", "SUMIF"):
            limit = F(self.r.randint(-10, 3000))
            op, f = self.r.choice([(">", lambda v: v > limit), ("<=", lambda v: v <= limit)])
            hit = [v for v in xs if f(v)]
            return f'{kind}({text},"{op}{show(limit)}")', F(len(hit)) if kind == "COUNTIF" else self.safe(lambda: sum(hit, F(0)))
        names = [self.s.cells.get(("A", i)) for i in range(lo, hi + 1)]
        keys = f"A{lo}:A{hi}"
        key = self.r.choice(["ale", "mead", "RUM", "wine"])
        hits = [i for i, n in enumerate(names) if isinstance(n, str) and n.lower() == key.lower()]
        if kind == "COUNTIFT":
            return f'COUNTIF({keys},"{key}")', F(len(hits))
        if kind == "SUMIFT":
            return f'SUMIF({keys},"{key}",{text})', self.safe(lambda: sum((cells[i] for i in hits if isinstance(cells[i], F)), F(0)))
        if kind == "XLOOKUP":
            return f'XLOOKUP("{key}",{keys},{text},-1)', cells[hits[0]] if hits else F(-1)
        if kind == "MATCH":
            return f'IFERROR(MATCH("{key}",{keys},0),0)', F(hits[0] + 1) if hits else F(0)
        if kind == "INDEX":
            k = self.r.randint(1, len(cells))
            return f"INDEX({text},{k})", cells[k - 1]
        other = self.r.choice([c for c in COLS[1:] if c != text[0]])
        ys = [self.s.cells.get((other, i)) for i in range(lo, hi + 1)]
        pair = lambda: sum((rounded((x if isinstance(x, F) else F(0)) * (y if isinstance(y, F) else F(0))) for x, y in zip(cells, ys)), F(0))
        return f"SUMPRODUCT({text},{other}{lo}:{other}{hi})", self.safe(pair)


def render():
    rnd = random.Random(20261126)
    out = ["// Code generated by tools/oracle/model.py. DO NOT EDIT.", "", "package formula", "", 'import "testing"', "",
           "// Expected values come from an independent model in Python.", ""]
    total = errors = 0
    for n in range(1, 13):
        sheet = Sheet(rnd)
        mk = Maker(rnd, sheet)
        out.append(f"func TestModel_{n}(t *testing.T) {{")
        out.append("\tcheck(t, book(")
        out += [f'\t\t"{c}{r}: {sheet.source((c, r))}",' for c, r in sorted(sheet.cells)]
        out.append("\t),")
        done = 0
        while done < 60:
            text, v = mk.value(rnd.randint(1, 4))
            if len(text) > 200 or "(" not in text:
                continue
            done += 1
            total += 1
            errors += isinstance(v, Err)
            want = v.args[0] if isinstance(v, Err) else show(v)
            out.append("\t\t" + '"=' + text.replace('"', '\\"') + f'", "{want}",')
        out += ["\t)", "}", ""]
    out += [f"const modelCaseCount = {total}", ""]
    return "\n".join(out), total, errors


if __name__ == "__main__":
    text, total, errors = render()
    if "--check" in sys.argv:
        if OUT.read_text() != text:
            sys.exit(f"{OUT.name} is stale: run tools/oracle/model.py")
        print(f"{OUT.name} matches the Python model")
    else:
        OUT.write_text(text)
        print(f"wrote {OUT.name}: {total} formulas, {errors} of them errors")
