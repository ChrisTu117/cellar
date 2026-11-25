package formula

import (
	"strings"
	"testing"
)

// memBook is a Book in memory. Cells are keyed "sheet!A1".
type memBook struct {
	cells map[string]string
	calls []string // host calls seen
}

func (b *memBook) Bounds(sheet string) (int, int, bool) {
	switch sheet {
	case "s":
		return 26, 200, true
	case "other":
		return 4, 5, true
	}
	return 0, 0, false
}

func (b *memBook) Raw(sheet string, col, row int) string {
	return b.cells[sheet+"!"+CellName(col, row)]
}

func (b *memBook) Each(sheet string, col, lo, hi int, fn func(int, string) bool) {
	for row := lo; row <= hi; row++ {
		if raw := b.Raw(sheet, col, row); raw != "" && fn(row, raw) {
			return
		}
	}
}

func (b *memBook) Host(sheet, name string, args []Arg) (Value, bool) {
	call := sheet + ":" + name
	for _, a := range args {
		if a.IsRef {
			call += " " + a.Range.String()
		} else {
			call += " " + a.Value.String()
		}
	}
	b.calls = append(b.calls, call)
	if name == "HEIGHT" {
		return NewInt(42), true
	}
	if name == "EDITOR" {
		return NewText("editor of " + args[0].Range.String()), true
	}
	return Value{}, false
}

// book builds a sheet "s" from lines such as "A1: 12".
func book(lines ...string) *memBook {
	b := &memBook{cells: map[string]string{}}
	for _, l := range lines {
		i := strings.Index(l, ":")
		key := l[:i]
		if !strings.Contains(key, "!") {
			key = "s!" + key
		}
		b.cells[key] = strings.TrimPrefix(l[i+1:], " ")
	}
	return b
}

// evalIn returns the shown value of a formula placed in Z200 of the book.
func evalIn(b *memBook, src string) string {
	f, err := Parse(src)
	if err != nil {
		return "parse error: " + err.Error()
	}
	return NewCalc(b, DefaultFuel).Eval(f, "s", 26, 200).String()
}

func show(b *memBook, name string) string {
	col, row, ok := ParseCell(name)
	if !ok {
		panic("bad cell " + name)
	}
	return NewCalc(b, DefaultFuel).Value("s", col, row).String()
}

func check(t *testing.T, b *memBook, pairs ...string) {
	t.Helper()
	for i := 0; i < len(pairs); i += 2 {
		if got := evalIn(b, pairs[i]); got != pairs[i+1] {
			t.Errorf("%s = %q, want %q", pairs[i], got, pairs[i+1])
		}
	}
}
