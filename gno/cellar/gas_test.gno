package cellar

import (
	"strconv"
	"strings"
	"testing"

	"gno.land/p/dev/cellar/formula/v1"
	"gno.land/p/nt/bptree/v0"
	"gno.land/p/nt/testutils/v0"
)

// These tests do nothing but build a sheet that is as slow as possible and
// look at one page. tools/check_gas.py compares the gas of each test, which
// includes building the sheet, with the 3 billion a node allows for a query.

func slowSheet(name string, fill func(col, row int) string) {
	s := &sheet{name: name, title: "Slow", owner: testutils.TestAddress("x"), cols: MaxCols, rows: MaxRows, cells: bptree.NewBPTree32()}
	for col := 1; col <= MaxCols; col++ {
		for row := 1; row <= pageRows; row++ {
			if src := fill(col, row); src != "" {
				s.cells.Set(key(col, row), entry{src, s.owner, 1}.pack())
			}
		}
	}
	sheets.Set(name, s)
}

func longText(col, row int) string { return strings.Repeat("*_[]|<&`", 31) + strconv.Itoa(col*row) }

func TestGas_longTextTable(t *testing.T) {
	slowSheet("gas1", longText)
	Render("gas1")
}

func TestGas_longTextCSV(t *testing.T) {
	slowSheet("gas2", longText)
	Render("gas2/csv")
}

func TestGas_longTextRows(t *testing.T) {
	slowSheet("gas3", longText)
	Render("gas3/rows")
}

func TestGas_formulas(t *testing.T) {
	slowSheet("gas4", func(col, row int) string {
		if col <= 4 {
			return longText(col, row)
		}
		return "=COUNTIF($A$1:$D$30,A1)&REPT(\"y\",400)"
	})
	Render("gas4")
}

func TestGas_longFormulas(t *testing.T) {
	slowSheet("gas5", func(col, row int) string { return "=" + strings.Repeat("1+", 127) + "1" })
	Render("gas5")
}

func TestGas_longFormulasAsText(t *testing.T) {
	slowSheet("gas6", func(col, row int) string { return "=\"" + strings.Repeat("*|", 120) + "\"" })
	Render("gas6/formulas")
}

func TestGas_textWork(t *testing.T) {
	slowSheet("gas7", func(col, row int) string {
		return "=LEN(UPPER(SUBSTITUTE(REPT(\"a\",500),\"a\",\"b\")))"
	})
	Render("gas7")
}

func TestGas_emptyScans(t *testing.T) {
	slowSheet("gas8", func(col, row int) string {
		if col > 1 {
			return ""
		}
		return "=SUM(B1:Z200)+SUM(B1:Z200)+SUM(B1:Z200)+SUM(B1:Z200)+SUM(B1:Z200)"
	})
	Render("gas8")
}

func TestGas_powers(t *testing.T) {
	slowSheet("gas9", func(col, row int) string { return "=1.0001^999+SQRT(9000000000000)+9000000000000/7" })
	Render("gas9")
}

func TestGas_cell(t *testing.T) {
	slowSheet("gas10", func(col, row int) string {
		if col == 1 {
			return "=" + strings.Repeat("B1+B2+B3+", 25) + "B4"
		}
		return longText(col, row)
	})
	Render("gas10/A1")
}

func TestGas_reads(t *testing.T) {
	slowSheet("gas11", func(col, row int) string { return "=SUM($A$40:$Z$200)+1" })
	if v := Values("gas11", "A1:Z30"); len(v) != 780 || v[0].Kind() != formula.Number {
		t.Errorf("unexpected values")
	}
}

func TestGas_help(t *testing.T) { Render("help") }
