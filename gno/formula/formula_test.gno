package formula

import (
	"strconv"
	"strings"
	"testing"
)

func TestOperators(t *testing.T) {
	check(t, book(),
		"=1+2*3", "7",
		"=(1+2)*3", "9",
		"=2^3^2", "64", // to the left, as other spreadsheets do
		"=-2^2", "4",
		"=0-2^2", "-4",
		"=10-4-3", "3",
		"=8/4/2", "1",
		"=50%", "0.5",
		"=200*10%", "20",
		"=--3", "3",
		"=0.1+0.2", "0.3",
		"=0.1+0.2=0.3", "TRUE",
		"=1/3", "0.333333",
		"=2/3", "0.666667",
		"=-2/3", "-0.666667",
		"=\"a\"&1&TRUE", "a1TRUE",
		"=\"say \"\"hi\"\"\"", "say \"hi\"",
		"=\"2\"+3", "5",
		"=\"x\"+3", "#VALUE!",
		"=1/0", "#DIV/0!",
		"=0/0", "#DIV/0!",
		"=\"abc\"=\"ABC\"", "TRUE",
		"=\"a\"<\"b\"", "TRUE",
		"=1<\"a\"", "TRUE",
		"=\"z\"<TRUE", "TRUE",
		"=1<>2", "TRUE",
		"=2>=2", "TRUE",
		"=2<=1", "FALSE",
		"=2^0.5", "#NUM!",
		"=0^0", "#NUM!",
		"=0^-1", "#DIV/0!",
		"=2^-2", "0.25",
		"=2^43", "8796093022208",
		"=2^44", "#NUM!",
		"=9223372036854.775807+0.000001", "#NUM!",
		"=3000000*4000000", "#NUM!",
		"=#N/A", "#N/A",
	)
}

func TestReferences(t *testing.T) {
	b := book("A1: 2", "A2: 3", "A3: =A1*A2", "B1: hello", "other!B2: 7", "C1: 5%", "C2: '007", "C3: true")
	check(t, b,
		"=A1", "2",
		"=a1+$A$2", "5",
		"=A3", "6",
		"=B1&\"!\"", "hello!",
		"=D9", "0",
		"=D9&\"\"", "",
		"=D9=0", "TRUE",
		"=D9=\"\"", "TRUE",
		"=other!B2", "7",
		"=OTHER!B2*2", "14",
		"=SUM(other!A1:C5)", "7",
		"=other!E1", "#REF!",
		"=other!A6", "#REF!",
		"=nosuch!A1", "#REF!",
		"=SUM(nosuch!A1:A3)", "#REF!",
		"=SUM(A1:A300)", "#REF!",
		"=A1:A2", "#VALUE!",
		"=C1", "0.05",
		"=C2", "007",
		"=C3", "TRUE",
		"=SUM(B3:A1)", "11",
	)
}

func TestTotals(t *testing.T) {
	b := book("A1: 4", "A2: text", "A3: 1.5", "A5: TRUE", "A6: =1/3", "B1: =1/0", "D1: 3", "D2: 1", "D3: 2", "D4: 2")
	check(t, b,
		"=SUM(A1:A6)", "5.833333",
		"=SUM(A1:A6, 10, \"2\")", "17.833333",
		"=SUM(A1:B1)", "#DIV/0!",
		"=SUM(Z1:Z9)", "0",
		"=AVERAGE(A1:A6)", "1.944444",
		"=AVERAGE(Z1:Z9)", "#DIV/0!",
		"=PRODUCT(A1:A3)", "6",
		"=MIN(A1:A6)", "0.333333",
		"=MAX(A1:A6)", "4",
		"=MIN(Z1:Z9)", "0",
		"=COUNT(A1:A6)", "3",
		"=COUNTA(A1:A6)", "5",
		"=COUNTBLANK(A1:A6)", "1",
		"=COUNT(B1, 2, \"x\", \"3\")", "2",
		"=MEDIAN(D1:D4)", "2",
		"=MEDIAN(D1:D3)", "2",
		"=LARGE(D1:D4, 1)", "3",
		"=SMALL(D1:D4, 2)", "2",
		"=LARGE(D1:D4, 5)", "#NUM!",
		"=RANK(2, D1:D4)", "2",
		"=RANK(3, D1:D4, TRUE)", "4",
		"=RANK(9, D1:D4)", "#N/A",
		"=SUMPRODUCT(D1:D3, D2:D4)", "9",
		"=SUMPRODUCT(D1:D3, D1:D2)", "#VALUE!",
		"=SUM(9000000000000, 9000000000000)", "#NUM!",
	)
}

func TestConditions(t *testing.T) {
	b := book("A1: red", "A2: blue", "A3: Red", "A5: 10", "B1: 1", "B2: 2", "B3: 3", "B4: 4", "B5: 5", "C1: =1/0",
		"D1: 6", "D2: ten", "D3: TRUE", "D4: 10")
	check(t, b,
		"=IF(1>0, \"y\", \"n\")", "y",
		"=IF(0, 1)", "FALSE",
		"=IF(TRUE, 1, 1/0)", "1", // the other branch is not evaluated
		"=IF(\"maybe\", 1, 2)", "#VALUE!",
		"=IF(C1, 1, 2)", "#DIV/0!",
		"=IFS(FALSE, 1, TRUE, 2)", "2",
		"=IFS(FALSE, 1)", "#N/A",
		"=IFERROR(1/0, \"oops\")", "oops",
		"=IFERROR(5, \"oops\")", "5",
		"=CHOOSE(2, \"a\", \"b\")", "b",
		"=CHOOSE(3, \"a\", \"b\")", "#VALUE!",
		"=AND(TRUE, 1)", "TRUE",
		"=AND(TRUE, 0)", "FALSE",
		"=OR(FALSE, 0)", "FALSE",
		"=OR(B1:B5)", "TRUE",
		"=AND(Z1:Z3)", "#VALUE!",
		"=NOT(0)", "TRUE",
		"=ISERROR(C1)", "TRUE",
		"=ISBLANK(A4)", "TRUE",
		"=ISBLANK(A1)", "FALSE",
		"=ISNUMBER(B1)", "TRUE",
		"=ISTEXT(A1)", "TRUE",
		"=COUNTIF(A1:A5, \"red\")", "2",
		"=COUNTIF(A1:A5, \"<>red\")", "3",
		"=COUNTIF(A1:A5, \"\")", "1",
		"=COUNTIF(B1:B5, \">=3\")", "3",
		"=COUNTIF(B1:B5, 3)", "1",
		"=SUMIF(A1:A5, \"red\", B1:B5)", "4",
		"=SUMIF(B1:B5, \">2\")", "12",
		"=SUMIF(A1:A5, \"red\", B1:B4)", "#VALUE!",
		"=AVERAGEIF(A1:A5, \"red\", B1:B5)", "2",
		"=AVERAGEIF(A1:A5, \"green\", B1:B5)", "#DIV/0!",
		"=AVERAGEIF(B1:B5, \">0\", D1:D5)", "8", // text and TRUE in D do not count
		"=SUMIF(B1:B5, \">0\", D1:D5)", "16",
	)
}

func TestLookups(t *testing.T) {
	b := book("A1: ale", "A2: mead", "A3: cider", "B1: 3", "B2: 5", "B3: 4")
	check(t, b,
		"=XLOOKUP(\"mead\", A1:A3, B1:B3)", "5",
		"=XLOOKUP(\"MEAD\", A1:A3, B1:B3)", "5",
		"=XLOOKUP(\"wine\", A1:A3, B1:B3)", "#N/A",
		"=XLOOKUP(\"wine\", A1:A3, B1:B3, 0)", "0",
		"=XLOOKUP(Z9, A1:A5, B1:B5, \"none\")", "none", // a blank key matches no blank cell
		"=XLOOKUP(5, A1:A3, B1:B3, \"none\")", "none",
		"=IFERROR(MATCH(Z9, A1:A5, 0), \"none\")", "none",
		"=XLOOKUP(\"ale\", A1:A3, B1:B2)", "#VALUE!",
		"=XLOOKUP(\"ale\", A1:B3, B1:B3)", "#VALUE!",
		"=MATCH(\"cider\", A1:A3, 0)", "3",
		"=MATCH(\"wine\", A1:A3, 0)", "#N/A",
		"=MATCH(4, B1:B3, 1)", "#N/A",
		"=INDEX(A1:B3, 2, 2)", "5",
		"=INDEX(A1:A3, 3)", "cider",
		"=INDEX(A2:B2, 2)", "5",
		"=INDEX(A1:B3, 4, 1)", "#REF!",
		"=INDEX(A1:A3, MATCH(MAX(B1:B3), B1:B3, 0))", "mead",
		"=ROW()", "200",
		"=COLUMN()", "26",
		"=ROW(B7)", "7",
		"=COLUMN(B7)", "2",
	)
}

func TestMathFunctions(t *testing.T) {
	check(t, book(),
		"=ABS(-3.5)", "3.5",
		"=INT(-2.5)", "-3",
		"=INT(2.5)", "2",
		"=SIGN(-4)", "-1",
		"=SIGN(0)", "0",
		"=SQRT(2)", "1.414214",
		"=SQRT(-1)", "#NUM!",
		"=POWER(1.05, 10)", "1.628895",
		"=MOD(-7, 3)", "2",
		"=MOD(7, -3)", "-2",
		"=MOD(1, 0)", "#DIV/0!",
		"=ROUND(2.5)", "3",
		"=ROUND(-2.5, 0)", "-3",
		"=ROUND(1250, -2)", "1300",
		"=ROUNDUP(1.001, 2)", "1.01",
		"=ROUNDDOWN(-1.999, 2)", "-1.99",
		"=FIXED(1234567.891)", "1,234,567.89",
		"=FIXED(1234.5, 0)", "1,235",
		"=FIXED(1234.5, 1, TRUE)", "1234.5",
		"=FIXED(-0.001, 2)", "0.00",
		"=FIXED(1234, -2)", "1,200",
	)
}

func TestTextFunctions(t *testing.T) {
	b := book("A1: one", "B1: two", "A3: three")
	check(t, b,
		"=LEN(\"héllo\")", "5",
		"=LEFT(\"héllo\", 2)", "hé",
		"=RIGHT(\"hello\")", "o",
		"=MID(\"hello\", 2, 3)", "ell",
		"=MID(\"hello\", 9, 3)", "",
		"=MID(\"hello\", 0, 3)", "#VALUE!",
		"=UPPER(\"ab\")", "AB",
		"=LOWER(\"AB\")", "ab",
		"=TRIM(\"  a   b \")", "a b",
		"=VALUE(\"12.5\")", "12.5",
		"=VALUE(\"x\")", "#VALUE!",
		"=EXACT(\"a\", \"A\")", "FALSE",
		"=SUBSTITUTE(\"a-b-c\", \"-\", \"+\")", "a+b+c",
		"=SUBSTITUTE(\"abc\", \"\", \"+\")", "abc",
		"=FIND(\"l\", \"hello\")", "3",
		"=FIND(\"l\", \"hello\", 4)", "4",
		"=FIND(\"z\", \"hello\")", "#VALUE!",
		"=REPT(\"ab\", 3)", "ababab",
		"=REPT(\"ab\", 300)", "#LIMIT!",
		"=CONCAT(A1:B1, \"!\")", "onetwo!",
		"=TEXTJOIN(\", \", TRUE, A1:A3, \"\")", "one, three",
		"=TEXTJOIN(\"-\", FALSE, A1:A3)", "one--three",
	)
}

func TestPictures(t *testing.T) {
	b := book("A1: 0", "A2: 5", "A3: 10", "B1: 4", "B2: 4")
	check(t, b,
		"=SPARK(A1:A3)", "▁▅█",
		"=SPARK(B1:B2)", "▄▄",
		"=SPARK(Z1:Z2)", "",
		"=BAR(3, 10)", "███░░░░░░░",
		"=BAR(15, 10, 4)", "████",
		"=BAR(-1, 10, 4)", "░░░░",
		"=BAR(1, 0)", "#NUM!",
		"=BAR(1, 10, 41)", "#NUM!",
	)
}

func TestHost(t *testing.T) {
	b := book("A1: 1")
	check(t, b,
		"=HEIGHT()+1", "43",
		"=EDITOR(A1)", "editor of s!A1",
		"=EDITOR(other!$B$2)", "editor of other!$B$2",
		"=EDITOR(A1:A2)", "#VALUE!",
		"=EDITOR(1)", "#VALUE!",
		"=EDITOR(other!D9)", "#REF!",
		"=BALANCE(1/0)", "#DIV/0!", // errors never reach the host
		"=BALANCE(\"g1\")", "#NAME?", // not supported by this Book
	)
	if got := strings.Join(b.calls, "|"); got != "s:HEIGHT|s:EDITOR s!A1|s:EDITOR other!$B$2|s:BALANCE g1" {
		t.Errorf("host calls: %s", got)
	}
}

func TestCycles(t *testing.T) {
	b := book(
		"A1: =A1",
		"B1: =C1", "C1: =D1+1", "D1: =B1",
		"E1: =IFERROR(B1, \"caught\")",    // reads a cycle without being in it
		"F1: =IF(TRUE, 1, F2)", "F2: =F1", // a cycle even if not evaluated
		"G1: =SUM(G1:G3)",
		"H1: =H2", "H2: =5",
		"A9: =IFERROR(B9, 0)", "B9: =IFERROR(A9, 0)",
	)
	for _, c := range []string{"A1", "B1", "C1", "D1", "F1", "F2", "G1", "A9", "B9"} {
		if got := show(b, c); got != ErrCycle {
			t.Errorf("%s = %q, want #CYCLE!", c, got)
		}
	}
	if got := show(b, "E1"); got != "caught" {
		t.Errorf("E1 = %q", got)
	}
	if got := show(b, "H1"); got != "5" {
		t.Errorf("H1 = %q", got)
	}
}

// TestCycleOrder checks that which cells are circular does not depend on
// which cell is evaluated first, on graphs where a simple depth first search
// gets it wrong.
func TestCycleOrder(t *testing.T) {
	seed := uint32(7)
	next := func(n int) int {
		seed = seed*1664525 + 1013904223
		return int(seed>>16) % n
	}
	const size = 7
	for round := 0; round < 60; round++ {
		b := book()
		var edge [size][size]bool
		for i := 0; i < size; i++ {
			src := "=1"
			for k := next(3); k > 0; k-- {
				j := next(size)
				edge[i][j] = true
				src += "+IFERROR(A" + strconv.Itoa(j+1) + ",0)"
			}
			b.cells["s!A"+strconv.Itoa(i+1)] = src
		}
		// reachability by repeated squaring is the independent answer
		reach := edge
		for k := 0; k < size; k++ {
			for i := 0; i < size; i++ {
				for j := 0; j < size; j++ {
					if reach[i][k] && reach[k][j] {
						reach[i][j] = true
					}
				}
			}
		}
		for first := 1; first <= size; first++ {
			c := NewCalc(b, DefaultFuel)
			c.Value("s", 1, first)
			for i := 0; i < size; i++ {
				got := c.Value("s", 1, i+1).String() == ErrCycle
				if got != reach[i][i] {
					t.Fatalf("round %d, starting at A%d: A%d circular = %t, want %t", round, first, i+1, got, reach[i][i])
				}
			}
		}
	}
}

func TestLongChain(t *testing.T) {
	b := book("A1: 1")
	for i := 2; i <= 200; i++ {
		b.cells["s!A"+strconv.Itoa(i)] = "=A" + strconv.Itoa(i-1) + "+1"
	}
	if got := show(b, "A200"); got != "200" {
		t.Errorf("A200 = %q", got)
	}
}

func TestFuel(t *testing.T) {
	b := book("A1: 1")
	for i := 2; i <= 100; i++ {
		b.cells["s!A"+strconv.Itoa(i)] = "=SUM(A$1:A" + strconv.Itoa(i-1) + ")"
	}
	f, _ := Parse("=A100")
	if got := NewCalc(b, 1000).Eval(f, "s", 2, 1).String(); got != ErrLimit {
		t.Errorf("with little fuel: %q", got)
	}
	// Whatever the fuel, evaluation ends and is either right or #LIMIT!.
	for fuel := 0; fuel < 400; fuel += 7 {
		c := NewCalc(b, fuel)
		for row := 1; row <= 12; row++ {
			want := "1"
			if row > 2 {
				want = strconv.Itoa(1 << uint(row-2))
			}
			if got := c.Value("s", 1, row).String(); got != want && got != ErrLimit {
				t.Fatalf("fuel %d: A%d = %q, want %q or #LIMIT!", fuel, row, got, want)
			}
		}
		if c.Fuel() < 0 {
			t.Fatalf("fuel went negative")
		}
	}
}

func TestTextLimit(t *testing.T) {
	b := book("A1: " + strings.Repeat("x", 200))
	for i := 2; i <= 40; i++ {
		prev := "A" + strconv.Itoa(i-1)
		b.cells["s!A"+strconv.Itoa(i)] = "=" + prev + "&" + prev
	}
	if got := show(b, "A40"); got != ErrLimit {
		t.Errorf("doubling text gives %q", got)
	}
}

func TestParseErrors(t *testing.T) {
	for _, src := range []string{
		"=", "=1+", "=(1", "=1)", "=SUM(", "=SUM(1", "=SUM(1,)", "=1 2", "=A", "=A0",
		"=A1000", "=AA1", "=FOO(1)", "=foo", "=\"abc", "=1..2", "=A1:", "=A1:B", "=!A1",
		"=s!", "=s!5", "=A1:other!B2", "=IF()", "=IF(1)", "=ABS(1,2)", "=NOW(1)", "=$",
		"=@", "=1=", "=#FOO", "=,", "=()", "=A$", "=SUM", "=9999999999999999",
		"=" + strings.Repeat("(", 60) + "1" + strings.Repeat(")", 60),
		"=" + strings.Repeat("-", 100) + "1",
		"=" + strings.Repeat("1+", 200) + "1",
	} {
		if _, err := Parse(src); err == nil {
			t.Errorf("Parse(%q) succeeded", src)
		}
	}
	_, err := Parse("=SUM(A1:A3")
	if err == nil || err.Error() != "at character 11: expected ), found end of formula" {
		t.Errorf("unhelpful message: %v", err)
	}
	_, err = Parse("=IF(A1)")
	if err == nil || err.Error() != "at character 2: IF takes 2 to 3 arguments" {
		t.Errorf("unhelpful message: %v", err)
	}
}

// TestNoPanic feeds random token soup to the parser and, when it parses, to
// the evaluator.
func TestNoPanic(t *testing.T) {
	words := []string{"A1", "B2", "$C$3", "A1:B3", "other!A1", "nosuch!A1:B2", "1", "0.5",
		"9999999999999", "\"x\"", "\"\"", "TRUE", "#N/A", "+", "-", "*", "/", "^", "&", "=",
		"<", ">", "<=", "<>", "%", "(", ")", ",", "(", ")", ",", "SUM(", "IF(", "INDEX(",
		"MATCH(", "XLOOKUP(", "ROUND(", "MID(", "REPT(", "FIND(", "FIXED(", "BAR(", "SPARK(",
		"MOD(", "POWER(", "LARGE(", "COUNTIF(", "SUMIF(", "TEXTJOIN(", "CHOOSE(", "RANK(",
		"SUMPRODUCT(", "EDITOR(", "BALANCE(", "LEFT(", "AVERAGE(", "MEDIAN("}
	b := book("A1: =B2+1", "B2: -3", "C3: text", "B1: =1/0", "A2: 1000000000000", "B3: TRUE")
	seed := uint32(99)
	next := func(n int) int {
		seed = seed*1664525 + 1013904223
		return int(seed>>16) % n
	}
	parsed := 0
	for i := 0; i < 1500; i++ {
		src := "="
		for k := 1 + next(9); k > 0; k-- {
			src += words[next(len(words))]
		}
		for k := strings.Count(src, "(") - strings.Count(src, ")"); k > 0; k-- {
			src += ")"
		}
		f, err := Parse(src)
		if err != nil {
			continue
		}
		parsed++
		v := NewCalc(b, 2000).Eval(f, "s", 5, 5)
		if v.Kind() == Empty || len(v.String()) > MaxText {
			t.Fatalf("%s gave %q", src, v.String())
		}
	}
	if parsed < 50 {
		t.Errorf("only %d formulas parsed; the test is too weak", parsed)
	}
}

func TestShift(t *testing.T) {
	cases := []struct {
		src        string
		dcol, drow int
		want       string
	}{
		{"=A1+$B$2", 1, 1, "=B2+$B$2"},
		{"=A$1+$A1", 2, 3, "=C$1+$A4"},
		{"=SUM(a1:a3)&\"A1\"", 0, 1, "=SUM(A2:A4)&\"A1\""},
		{"=other!A1*2", 1, 0, "=other!B1*2"},
		{"=LOG1", 0, 0, ""},
		{"=B2", -1, -1, "=A1"},
		{"=A1", -1, 0, ""},
		{"=A1", 0, -1, ""},
		{"=Z1", 1, 0, ""},
		{"=A999", 0, 1, ""},
		{"=1+", 0, 0, ""},
		{"plain A1", 5, 5, "plain A1"},
		{"12", 1, 1, "12"},
	}
	for _, c := range cases {
		got, err := Shift(c.src, c.dcol, c.drow)
		if (err != nil) != (c.want == "") || got != c.want {
			t.Errorf("Shift(%q, %d, %d) = %q, %v; want %q", c.src, c.dcol, c.drow, got, err, c.want)
		}
	}
	long := "=" + strings.Repeat("A9+", 80) + "A9"
	if _, err := Shift(long, 0, 1); err == nil {
		t.Errorf("a formula that grows past the limit was accepted")
	}
}

func TestParseCellAndArea(t *testing.T) {
	for _, s := range []string{"", "A", "1", "A0", "A01", "A1000", "AA1", "$A$1", "A1 ", " A1", "A1:B2", "Ä1", "A-1"} {
		if _, _, ok := ParseCell(s); ok {
			t.Errorf("ParseCell(%q) succeeded", s)
		}
	}
	if c, r, ok := ParseCell("z999"); !ok || c != 26 || r != 999 {
		t.Errorf("z999 = %d %d %t", c, r, ok)
	}
	for _, p := range [][2]string{{"B3:A1", "A1:B3"}, {"a1", "A1"}, {"C1:A9", "A1:C9"}} {
		a, ok := ParseArea(p[0])
		if !ok || a.String() != p[1] {
			t.Errorf("ParseArea(%q) = %s %t", p[0], a.String(), ok)
		}
	}
	for _, s := range []string{"", ":", "A1:", ":A1", "A1:B2:C3", "A1-B2", "s!A1"} {
		if _, ok := ParseArea(s); ok {
			t.Errorf("ParseArea(%q) succeeded", s)
		}
	}
}

func TestParseData(t *testing.T) {
	cases := []struct {
		in   string
		kind Kind
		show string
	}{
		{"", Empty, ""},
		{" 12 ", Number, "12"},
		{"-0.5", Number, "-0.5"},
		{"12.5%", Number, "0.125"},
		{"true", Bool, "TRUE"},
		{"FALSE", Bool, "FALSE"},
		{"'12", Text, "12"},
		{"'=A1", Text, "=A1"},
		{"hello", Text, "hello"},
		{"99999999999999", Text, "99999999999999"},
		{"1,000", Text, "1,000"},
		{"%", Text, "%"},
		{"-", Text, "-"},
	}
	for _, c := range cases {
		v := ParseData(c.in)
		if v.Kind() != c.kind || v.String() != c.show {
			t.Errorf("ParseData(%q) = %d %q", c.in, int(v.Kind()), v.String())
		}
	}
}
