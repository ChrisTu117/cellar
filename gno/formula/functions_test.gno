package formula

import (
	"strings"
	"testing"
)

// TestFunctionExamples checks that every documented example gives the
// documented result, and that the list and the parser know the same functions.
func TestFunctionExamples(t *testing.T) {
	b := book("A1: 4", "A2: 8", "A3: 15", "A4: 16", "B1: ale", "B2: mead", "B3: ale", "B4: rum")
	listed := map[string]bool{}
	for _, f := range Functions() {
		name := f.Usage[:strings.IndexByte(f.Usage, '(')]
		if listed[name] {
			t.Errorf("%s is listed twice", name)
		}
		listed[name] = true
		lo, hi, ok := arity(name)
		if !ok {
			t.Errorf("%s is listed but unknown", name)
		}
		args := strings.TrimSuffix(f.Usage[len(name)+1:], ")")
		min, max := 0, 0
		for _, a := range strings.Split(args, ", ") {
			switch {
			case a == "":
			case a == "...", strings.HasSuffix(a, "..."):
				if a != "..." {
					min++
				}
				max = manyArgs
			case a[0] == '[':
				max++
			default:
				min++
				max++
			}
		}
		if max > manyArgs {
			max = manyArgs
		}
		if min != lo || max != hi {
			t.Errorf("%s documents %d to %d arguments, takes %d to %d", f.Usage, min, max, lo, hi)
		}
		if f.Group == "Chain" {
			continue
		}
		if got := evalIn(b, f.Example); got != f.Result {
			t.Errorf("%s = %q, documented as %q", f.Example, got, f.Result)
		}
		if !strings.HasPrefix(f.Example, "="+name+"(") {
			t.Errorf("the example of %s does not call it", name)
		}
	}
	if len(listed) != 65 {
		t.Errorf("%d functions are listed; update the README too", len(listed))
	}
}
