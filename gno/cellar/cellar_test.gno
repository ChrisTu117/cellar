package cellar

import (
	"chain"
	"strconv"
	"strings"
	"testing"

	"gno.land/p/dev/cellar/formula/v1"
	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
)

var (
	alice = testutils.TestAddress("alice")
	bob   = testutils.TestAddress("bob")
	carol = testutils.TestAddress("carol")
)

func expect(t *testing.T, sheet, cell, want string) {
	t.Helper()
	uassert.Equal(t, want, Text(sheet, cell), sheet+"!"+cell)
}

func TestSheetNames(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	for _, name := range []string{"", "a", "A1", "has space", "has-dash", "1st", "_x", "help", "new", "all",
		"waytoolongforasheetname_xx", "dot.dot", "slash/x", "é"} {
		uassert.AbortsContains(t, cur, "cellar: a sheet name is", func() {
			NewSheet(cross(cur), name, "Title", 5, 5)
		})
	}
	for _, d := range [][2]int{{0, 5}, {5, 0}, {27, 5}, {5, 201}, {-1, 5}} {
		uassert.AbortsContains(t, cur, "cellar: a sheet has", func() {
			NewSheet(cross(cur), "dims", "Title", d[0], d[1])
		})
	}
	for _, title := range []string{"", "  ", "two\nlines", strings.Repeat("x", 61), "bad\x00", "\xff"} {
		uassert.AbortsContains(t, cur, "cellar: a title has", func() {
			NewSheet(cross(cur), "titles", title, 5, 5)
		})
	}
	NewSheet(cross(cur), "names", "Fine", 26, 200)
	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsContains(t, cur, "is taken", func() {
		NewSheet(cross(cur), "names", "Mine", 5, 5)
	})
	uassert.Equal(t, alice.String(), Owner("names").String())
	uassert.True(t, Exists("names"))
	uassert.False(t, Exists("nothing"))
}

func TestCalculation(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "calc", "Calc", 8, 20)
	Set(cross(cur), "calc", "A1", "12.5")
	Set(cross(cur), "calc", "A2", " 7.5 ")
	Set(cross(cur), "calc", "A3", "=SUM(A1:A2)")
	Set(cross(cur), "calc", "B3", "=A3/3")
	expect(t, "calc", "A3", "20")
	expect(t, "calc", "B3", "6.666667")
	Set(cross(cur), "calc", "a1", "2.5") // a change reaches formulas at once
	expect(t, "calc", "A3", "10")
	n, ok := Number("calc", "B3")
	uassert.True(t, ok)
	uassert.Equal(t, int64(3333333), n)
	Set(cross(cur), "calc", "A1", "")
	expect(t, "calc", "A3", "7.5")
	uassert.Equal(t, "", Source("calc", "A1"))
	uassert.Equal(t, "=A3/3", Source("calc", "B3"))
	uassert.Equal(t, alice.String(), Editor("calc", "B3").String())
	uassert.Equal(t, "", Editor("calc", "A1").String())

	// Another sheet, and a sheet that does not exist.
	NewSheet(cross(cur), "rates", "Rates", 2, 2)
	Set(cross(cur), "rates", "B2", "10%")
	Set(cross(cur), "calc", "C1", "=A2*rates!$B$2")
	Set(cross(cur), "calc", "C2", "=nowhere!A1")
	Set(cross(cur), "calc", "C3", "=rates!C1")
	expect(t, "calc", "C1", "0.75")
	expect(t, "calc", "C2", "#REF!")
	expect(t, "calc", "C3", "#REF!")

	// Circles, across sheets too.
	Set(cross(cur), "calc", "D1", "=rates!A1+1")
	Set(cross(cur), "rates", "A1", "=calc!D1")
	expect(t, "calc", "D1", "#CYCLE!")
	expect(t, "rates", "A1", "#CYCLE!")
	expect(t, "calc", "C1", "0.75")

	vals := Values("calc", "A2:B3")
	uassert.Equal(t, 4, len(vals))
	uassert.Equal(t, "7.5", vals[0].String())
	uassert.Equal(t, "", vals[1].String())
	uassert.Equal(t, "7.5", vals[2].String())
	uassert.Equal(t, "2.5", vals[3].String())
}

func TestBadInput(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "bad", "Bad", 3, 3)
	cases := []struct{ cell, value, want string }{
		{"D1", "1", "has no cell"},
		{"A4", "1", "has no cell"},
		{"", "1", "has no cell"},
		{"A", "1", "has no cell"},
		{"$A$1", "1", "has no cell"},
		{"A1:B2", "1", "has no cell"},
		{"bad!A1", "1", "has no cell"},
		{"A1", "=1+", "A1: at character 4: expected a value"},
		{"A1", "=NOPE(1)", "unknown function NOPE"},
		{"A1", "=" + strings.Repeat("1", 300), "longer than 256"},
		{"A1", strings.Repeat("x", 257), "longer than 256"},
		{"A1", "line\nbreak", "cannot be shown"},
		{"A1", "nul\x00", "cannot be shown"},
		{"A1", "bad\xff", "cannot be shown"},
		{"A1", "sep\u2028here", "cannot be shown"},
	}
	for _, c := range cases {
		uassert.AbortsContains(t, cur, c.want, func() {
			Set(cross(cur), "bad", c.cell, c.value)
		})
	}
	uassert.AbortsContains(t, cur, "no sheet named", func() { Set(cross(cur), "none", "A1", "1") })
	uassert.Equal(t, 0, mustSheet("bad").cells.Size())
	for _, area := range []string{"", "A1:", "A1:D9", "Z1", "B2:A", "A1;B2"} {
		uassert.AbortsContains(t, cur, "has no area", func() { Clear(cross(cur), "bad", area) })
		uassert.AbortsContains(t, cur, "has no area", func() { Lock(cross(cur), "bad", area) })
		uassert.AbortsContains(t, cur, "has no area", func() { Grant(cross(cur), "bad", area, anyone) })
	}
	for _, who := range []string{"", "Anyone", "g1", "bob", alice.String() + "x"} {
		uassert.AbortsContains(t, cur, "grant to an address", func() { Grant(cross(cur), "bad", "A1", who) })
		uassert.AbortsContains(t, cur, "grant to an address", func() { Entrust(cross(cur), "bad", "A1", who) })
	}
}

func TestStrangersCannotWrite(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "mine", "Mine", 4, 4)
	Set(cross(cur), "mine", "A1", "1")
	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsContains(t, cur, "A1 is not yours to write", func() { Set(cross(cur), "mine", "A1", "2") })
	uassert.AbortsContains(t, cur, "B2 is not yours to write", func() { Set(cross(cur), "mine", "B2", "2") })
	uassert.AbortsContains(t, cur, "is not yours", func() { Set(cross(cur), "mine", "A1", "") })
	uassert.AbortsContains(t, cur, "is not yours", func() { Clear(cross(cur), "mine", "A1:B2") })
	uassert.AbortsContains(t, cur, "is not yours", func() { Paste(cross(cur), "mine", "C1", "x") })
	uassert.AbortsContains(t, cur, "is not yours", func() { Copy(cross(cur), "mine", "A1", "A2") })
	uassert.AbortsContains(t, cur, "is not yours", func() { AddRow(cross(cur), "mine", "A2:B4", "x|y") })
	uassert.AbortsContains(t, cur, "only the owner", func() { Grant(cross(cur), "mine", "A1", bob.String()) })
	uassert.AbortsContains(t, cur, "only the owner", func() { Entrust(cross(cur), "mine", "A1", bob.String()) })
	uassert.AbortsContains(t, cur, "only the owner", func() { Revoke(cross(cur), "mine", "A1", bob.String()) })
	uassert.AbortsContains(t, cur, "locked by the owner", func() { Lock(cross(cur), "mine", "A1") })
	uassert.AbortsContains(t, cur, "only the owner", func() { Retitle(cross(cur), "mine", "Yours") })
	uassert.AbortsContains(t, cur, "only the owner", func() { Transfer(cross(cur), "mine", bob.String()) })
	uassert.AbortsContains(t, cur, "only the owner", func() { AddChart(cross(cur), "mine", "bar", "t", "A1", "A1") })
	uassert.AbortsContains(t, cur, "only the owner", func() { RemoveChart(cross(cur), "mine", 1) })
	Clear(cross(cur), "mine", "B1:D4") // nothing there, nothing to refuse
	expect(t, "mine", "A1", "1")
	uassert.Equal(t, 1, mustSheet("mine").cells.Size())

	testing.SetRealm(testing.NewUserRealm(alice))
	Transfer(cross(cur), "mine", bob.String())
	uassert.AbortsContains(t, cur, "is not yours", func() { Set(cross(cur), "mine", "A1", "3") })
	testing.SetRealm(testing.NewUserRealm(bob))
	Set(cross(cur), "mine", "A1", "4")
	expect(t, "mine", "A1", "4")
	uassert.AbortsContains(t, cur, "is not an address", func() { Transfer(cross(cur), "mine", "nobody") })
}

func TestGrants(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "shared", "Shared", 4, 6)
	Set(cross(cur), "shared", "B2", "owner's")
	Grant(cross(cur), "shared", "B2:B4", bob.String())
	testing.SetRealm(testing.NewUserRealm(bob))
	Set(cross(cur), "shared", "B2", "bob's")
	Set(cross(cur), "shared", "B3", "=1+1") // named people may write formulas
	uassert.AbortsContains(t, cur, "is not yours", func() { Set(cross(cur), "shared", "B5", "x") })
	uassert.AbortsContains(t, cur, "is not yours", func() { Set(cross(cur), "shared", "A2", "x") })
	// A block that is only partly allowed changes nothing.
	uassert.AbortsContains(t, cur, "B5 is not yours", func() {
		Paste(cross(cur), "shared", "B3", "1\n2\n3")
	})
	testing.SetRealm(testing.NewUserRealm(carol))
	uassert.AbortsContains(t, cur, "is not yours", func() { Set(cross(cur), "shared", "B2", "x") })

	testing.SetRealm(testing.NewUserRealm(alice))
	uassert.AbortsContains(t, cur, "exists", func() { Grant(cross(cur), "shared", "B4:B2", bob.String()) })
	uassert.AbortsContains(t, cur, "no such grant", func() { Revoke(cross(cur), "shared", "B2:B3", bob.String()) })
	uassert.AbortsContains(t, cur, "no such grant", func() { Revoke(cross(cur), "shared", "B2:B4", carol.String()) })
	Revoke(cross(cur), "shared", "B2:B4", bob.String())
	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsContains(t, cur, "is not yours", func() { Set(cross(cur), "shared", "B2", "x") })
	expect(t, "shared", "B2", "bob's")
}

func TestOpenArea(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "potluck", "Potluck", 3, 6)
	Paste(cross(cur), "potluck", "A1", "Name\tDish\tServes")
	Grant(cross(cur), "potluck", "A2:C5", anyone)
	Set(cross(cur), "potluck", "C6", "=SUM(C2:C5)")
	testing.SetRealm(testing.NewUserRealm(bob))
	AddRow(cross(cur), "potluck", "A2:C5", "Bob | Stew | 6")
	expect(t, "potluck", "A2", "Bob")
	expect(t, "potluck", "C6", "6")
	testing.SetRealm(testing.NewUserRealm(carol))
	AddRow(cross(cur), "potluck", "A2:C5", "Carol | Bread | 4")
	expect(t, "potluck", "B3", "Bread")
	expect(t, "potluck", "C6", "10")
	uassert.AbortsContains(t, cur, "A2 was filled by someone else", func() { Set(cross(cur), "potluck", "A2", "Carol") })
	uassert.AbortsContains(t, cur, "was filled by someone else", func() { Set(cross(cur), "potluck", "A2", "") })
	uassert.AbortsContains(t, cur, "takes data from visitors", func() { Set(cross(cur), "potluck", "C4", "=1/0") })
	uassert.AbortsContains(t, cur, "is not yours", func() { Set(cross(cur), "potluck", "C6", "999") })
	Set(cross(cur), "potluck", "C3", "5") // your own cells stay yours
	expect(t, "potluck", "C6", "11")
	Set(cross(cur), "potluck", "C3", "")
	expect(t, "potluck", "C6", "6")
	testing.SetRealm(testing.NewUserRealm(alice))
	Clear(cross(cur), "potluck", "A2:C2") // the owner can tidy up
	expect(t, "potluck", "C6", "0")
	testing.SetRealm(testing.NewUserRealm(bob))
	uassert.AbortsContains(t, cur, "room for 3 values", func() { AddRow(cross(cur), "potluck", "A2:C5", "a|b|c|d") })
	uassert.AbortsContains(t, cur, "nothing to add", func() { AddRow(cross(cur), "potluck", "A2:C5", " | | ") })
	AddRow(cross(cur), "potluck", "A2:C5", "Bob") // row 2 is free again
	expect(t, "potluck", "A2", "Bob")
	AddRow(cross(cur), "potluck", "A2:C5", "x") // row 3 still holds Carol
	AddRow(cross(cur), "potluck", "A2:C5", "y")
	expect(t, "potluck", "A5", "y")
	uassert.AbortsContains(t, cur, "no empty row left", func() { AddRow(cross(cur), "potluck", "A2:C5", "z") })
}

func TestEntrusted(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "judged", "Judged", 4, 5)
	Set(cross(cur), "judged", "B2", "1")
	Entrust(cross(cur), "judged", "B2:B4", bob.String())
	// The owner has no say any more.
	uassert.AbortsContains(t, cur, "is not yours", func() { Set(cross(cur), "judged", "B2", "10") })
	uassert.AbortsContains(t, cur, "is not yours", func() { Clear(cross(cur), "judged", "B1:B5") })
	uassert.AbortsContains(t, cur, "is not yours", func() { Copy(cross(cur), "judged", "B2", "B3") })
	uassert.AbortsContains(t, cur, "entrusted to someone else", func() { Lock(cross(cur), "judged", "B2") })
	uassert.AbortsContains(t, cur, "entrusted to someone else", func() { Lock(cross(cur), "judged", "A1:D5") })
	uassert.AbortsContains(t, cur, "cannot be taken back", func() { Revoke(cross(cur), "judged", "B2:B4", bob.String()) })
	uassert.AbortsContains(t, cur, "is entrusted already", func() { Entrust(cross(cur), "judged", "B4:C5", carol.String()) })
	uassert.AbortsContains(t, cur, "is entrusted already", func() { Grant(cross(cur), "judged", "B2", alice.String()) })
	// Nor does the next owner.
	Transfer(cross(cur), "judged", carol.String())
	testing.SetRealm(testing.NewUserRealm(carol))
	uassert.AbortsContains(t, cur, "is not yours", func() { Set(cross(cur), "judged", "B2", "10") })
	testing.SetRealm(testing.NewUserRealm(bob))
	Set(cross(cur), "judged", "B2", "=3*3")
	expect(t, "judged", "B2", "9")
	uassert.AbortsContains(t, cur, "can only be locked by the owner", func() { Lock(cross(cur), "judged", "B2:B5") })
	Lock(cross(cur), "judged", "B2") // signing off a score
	uassert.AbortsContains(t, cur, "is locked for good", func() { Set(cross(cur), "judged", "B2", "8") })
	Set(cross(cur), "judged", "B3", "7")
	uassert.Equal(t, bob.String(), Trustee("judged", "B3"))
	uassert.Equal(t, "", Trustee("judged", "A1"))
}

func TestEntrustedToAnyone(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "ballot", "Ballot", 2, 5)
	// An earlier grant gives nothing inside an entrusted area.
	Grant(cross(cur), "ballot", "A1:B5", carol.String())
	Entrust(cross(cur), "ballot", "A2:A5", anyone)
	testing.SetRealm(testing.NewUserRealm(bob))
	Set(cross(cur), "ballot", "A2", "yes")
	testing.SetRealm(testing.NewUserRealm(alice))
	uassert.AbortsContains(t, cur, "was filled by someone else", func() { Set(cross(cur), "ballot", "A2", "no") })
	uassert.AbortsContains(t, cur, "entrusted to someone else", func() { Lock(cross(cur), "ballot", "A2") })
	Set(cross(cur), "ballot", "A3", "no") // as a visitor
	testing.SetRealm(testing.NewUserRealm(carol))
	uassert.AbortsContains(t, cur, "was filled by someone else", func() { Set(cross(cur), "ballot", "A2", "no") })
	uassert.AbortsContains(t, cur, "takes data from visitors", func() { Set(cross(cur), "ballot", "A4", "=1") })
	Set(cross(cur), "ballot", "B2", "=COUNTA(A2:A5)")
	expect(t, "ballot", "B2", "2")
}

func TestLocks(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "frozen", "Frozen", 4, 6)
	Set(cross(cur), "frozen", "A1", "2")
	Set(cross(cur), "frozen", "B1", "=A1*10")
	Grant(cross(cur), "frozen", "A1:D6", bob.String())
	Grant(cross(cur), "frozen", "C1:C6", anyone)
	Lock(cross(cur), "frozen", "B1:C2")
	uassert.True(t, IsLocked("frozen", "B1:C2"))
	uassert.True(t, IsLocked("frozen", "C2:B2"))
	uassert.False(t, IsLocked("frozen", "A1:C2"))
	uassert.False(t, IsLocked("frozen", "B1:C3"))
	for _, who := range []address{alice, bob, carol} {
		testing.SetRealm(testing.NewUserRealm(who))
		for _, f := range []func(){
			func() { Set(cross(cur), "frozen", "B1", "1") },
			func() { Set(cross(cur), "frozen", "B1", "") },
			func() { Set(cross(cur), "frozen", "C2", "1") },
			func() { Clear(cross(cur), "frozen", "B1:C2") },
			func() { Paste(cross(cur), "frozen", "B1", "5") },
			func() { Paste(cross(cur), "frozen", "B2", "5") },
			func() { Copy(cross(cur), "frozen", "A1", "B1:B2") },
			func() { AddRow(cross(cur), "frozen", "B2:B2", "5") },
		} {
			uassert.AbortsContains(t, cur, "cellar: ", f)
		}
	}
	expect(t, "frozen", "B1", "20")
	uassert.Equal(t, "", Source("frozen", "C2"))
	testing.SetRealm(testing.NewUserRealm(bob))
	Set(cross(cur), "frozen", "A1", "3") // inputs of a locked formula stay open
	expect(t, "frozen", "B1", "30")
	AddRow(cross(cur), "frozen", "C1:C6", "free") // skips the locked rows
	expect(t, "frozen", "C3", "free")
	testing.SetRealm(testing.NewUserRealm(alice))
	uassert.AbortsContains(t, cur, "locked already", func() { Lock(cross(cur), "frozen", "B2") })
	Transfer(cross(cur), "frozen", carol.String())
	testing.SetRealm(testing.NewUserRealm(carol))
	uassert.AbortsContains(t, cur, "locked for good", func() { Set(cross(cur), "frozen", "B1", "1") })
	// Two locks together cover an area.
	Lock(cross(cur), "frozen", "B3:C3")
	uassert.True(t, IsLocked("frozen", "B2:C3"))
}

func TestPasteAndCopy(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "block", "Block", 5, 6)
	Paste(cross(cur), "block", "A1", "Item\tQty\tPrice\r\nAle\t3\t2.50\r\nMead\t2\t4\r\n")
	Set(cross(cur), "block", "D2", "=B2*$C2+A$1&\"\"")
	expect(t, "block", "A3", "Mead")
	expect(t, "block", "C2", "2.5")
	Set(cross(cur), "block", "D2", "=B2*C2")
	Copy(cross(cur), "block", "D2", "D2:D3")
	uassert.Equal(t, "=B3*C3", Source("block", "D3"))
	expect(t, "block", "D3", "8")
	Set(cross(cur), "block", "E2", "=D2/D$2")
	Copy(cross(cur), "block", "E2", "E3")
	uassert.Equal(t, "=D3/D$2", Source("block", "E3"))

	Paste(cross(cur), "block", "A5", "x | | y") // an empty field leaves its cell alone
	Paste(cross(cur), "block", "B5", "kept")
	Paste(cross(cur), "block", "A5", "z||")
	expect(t, "block", "A5", "z")
	expect(t, "block", "B5", "kept")
	expect(t, "block", "C5", "y")
	Paste(cross(cur), "block", "A6", "a|b\tc") // a tab wins over |
	expect(t, "block", "A6", "a|b")
	expect(t, "block", "B6", "c")

	uassert.AbortsContains(t, cur, "does not fit", func() { Paste(cross(cur), "block", "E1", "a\tb") })
	uassert.AbortsContains(t, cur, "does not fit", func() { Paste(cross(cur), "block", "A6", "a\nb") })
	uassert.AbortsContains(t, cur, "nothing to paste", func() { Paste(cross(cur), "block", "A1", " \n\t") })
	uassert.AbortsContains(t, cur, "is empty", func() { Copy(cross(cur), "block", "E6", "E5") })
	uassert.AbortsContains(t, cur, "outside the sheet", func() { Copy(cross(cur), "block", "D2", "A1") })
	uassert.AbortsContains(t, cur, "expected a value", func() { Paste(cross(cur), "block", "A1", "=1+") })
	expect(t, "block", "A1", "Item")

	NewSheet(cross(cur), "big", "Big", 26, 200)
	Set(cross(cur), "big", "A1", "1")
	uassert.AbortsContains(t, cur, "at most 400 cells", func() { Copy(cross(cur), "big", "A1", "A1:C134") })
}

func TestHostFunctions(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "host", "Host", 4, 8)
	testing.IssueCoins(carol, chain.NewCoins(chain.NewCoin("ugnot", 12345678)))
	Set(cross(cur), "host", "A1", carol.String())
	Set(cross(cur), "host", "B1", "=BALANCE(A1)")
	Set(cross(cur), "host", "B2", "=BALANCE(\"nobody\")")
	Set(cross(cur), "host", "B3", "=TOKEN(\"no.such\", A1)")
	Set(cross(cur), "host", "B4", "=EDITOR(A1)")
	Set(cross(cur), "host", "B5", "=EDITED(A1)<=HEIGHT()")
	Set(cross(cur), "host", "B6", "=OWNER()=EDITOR(A1)")
	Set(cross(cur), "host", "B7", "=EDITOR(D8)&EDITED(D8)")
	Set(cross(cur), "host", "B8", "=NOW()>1000000000")
	expect(t, "host", "B1", "12.345678")
	expect(t, "host", "B2", "#VALUE!")
	expect(t, "host", "B3", "#N/A")
	expect(t, "host", "B4", alice.String())
	expect(t, "host", "B5", "TRUE")
	expect(t, "host", "B6", "TRUE")
	expect(t, "host", "B7", "0")
	expect(t, "host", "B8", "TRUE")
	testing.IssueCoins(carol, chain.NewCoins(chain.NewCoin("ugnot", 1)))
	expect(t, "host", "B1", "12.345679")
}

func TestLimits(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "limits", "Limits", 26, 200)
	for i := 1; i <= maxGrants; i++ {
		Grant(cross(cur), "limits", "A"+strconv.Itoa(i), anyone)
	}
	uassert.AbortsContains(t, cur, "at most 32 grants", func() { Grant(cross(cur), "limits", "B1", anyone) })
	for i := 1; i <= maxLocks; i++ {
		Lock(cross(cur), "limits", "C"+strconv.Itoa(i))
	}
	uassert.AbortsContains(t, cur, "at most 32 locks", func() { Lock(cross(cur), "limits", "C33") })
	for i := 1; i <= maxCharts; i++ {
		AddChart(cross(cur), "limits", "line", "Chart", "A1:A5", "B1:B5")
	}
	uassert.AbortsContains(t, cur, "at most 4 charts", func() { AddChart(cross(cur), "limits", "bar", "t", "A1", "B1") })
	for _, c := range [][3]string{{"pie", "A1:A2", "B1:B2"}} {
		uassert.AbortsContains(t, cur, "a bar or a line", func() { AddChart(cross(cur), "limits", c[0], "t", c[1], c[2]) })
	}
	RemoveChart(cross(cur), "limits", 4)
	uassert.AbortsContains(t, cur, "no such chart", func() { RemoveChart(cross(cur), "limits", 4) })
	uassert.AbortsContains(t, cur, "no such chart", func() { RemoveChart(cross(cur), "limits", 0) })
	for _, c := range [][2]string{{"A1:A3", "B1:B2"}, {"A1:B2", "C1:D2"}, {"A1:A25", "B1:B25"}} {
		uassert.AbortsContains(t, cur, "lines of the same length", func() {
			AddChart(cross(cur), "limits", "bar", "t", c[0], c[1])
		})
	}
}

// TestListing opens many sheets and pages through the list.
func TestListing(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	for i := 1; i <= 25; i++ {
		NewSheet(cross(cur), "list_"+strconv.Itoa(i), "List "+strconv.Itoa(i), 1, 1)
	}
	first, second := Render("all"), Render("all?from=21")
	uassert.True(t, strings.Index(first, "`list_25`") < strings.Index(first, "`list_24`"))
	uassert.True(t, strings.Contains(first, "`list_6`"))
	uassert.False(t, strings.Contains(first, "`list_5`"))
	uassert.True(t, strings.Contains(first, "from=21"))
	uassert.True(t, strings.Contains(second, "`list_5`"))
	uassert.False(t, strings.Contains(second, "`list_6`"))
	uassert.True(t, strings.Contains(Render(""), "`list_18`"))
	uassert.False(t, strings.Contains(Render(""), "`list_17`"))
}

func TestTemplates(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	for _, tpl := range templates() {
		name := "t_" + tpl.name
		NewFromTemplate(cross(cur), tpl.name, name, "Made from "+tpl.name)
		uassert.Equal(t, alice.String(), Owner(name).String())
		// A new sheet shows no error.
		s := mustSheet(name)
		c := newCalc()
		s.cells.Iterate("", "", func(k string, _ any) bool {
			row, _ := strconv.Atoi(k[1:])
			if v := c.Value(name, int(k[0]-'A')+1, row); v.IsError() {
				t.Errorf("%s!%s is %s", name, k, v.String())
			}
			return false
		})
		Render(name)
	}
	uassert.AbortsContains(t, cur, "no such template", func() { NewFromTemplate(cross(cur), "nope", "nope", "Nope") })
	uassert.AbortsContains(t, cur, "is taken", func() { NewFromTemplate(cross(cur), "vault", "t_vault", "Again") })

	// Contest: two entries, judged.
	Paste(cross(cur), "t_contest", "A2", "Pie|7|8|9\nCake|9|9|9")
	expect(t, "t_contest", "E2", "24")
	expect(t, "t_contest", "F2", "30")
	expect(t, "t_contest", "F3", "50")
	expect(t, "t_contest", "F4", "0")
	expect(t, "t_contest", "E8", "TRUE")
	expect(t, "t_contest", "E9", "Cake")
	Set(cross(cur), "t_contest", "A4", "Tart")
	expect(t, "t_contest", "E8", "FALSE")

	// Split: three people, ten paid by one.
	Paste(cross(cur), "t_split", "A2", "Ann|10\nBob|5\nCy|0")
	expect(t, "t_split", "C2", "5")
	expect(t, "t_split", "D2", "5")
	expect(t, "t_split", "D3", "0")
	expect(t, "t_split", "D4", "-5")
	expect(t, "t_split", "B11", "15")

	// Vault: live balances.
	testing.IssueCoins(carol, chain.NewCoins(chain.NewCoin("ugnot", 2500000)))
	Paste(cross(cur), "t_vault", "A2", "Carol|"+carol.String())
	uassert.Equal(t, Text("t_vault", "C2"), Text("t_vault", "C10"))
	expect(t, "t_vault", "D2", "████████████")

	// Signup: open to visitors.
	testing.SetRealm(testing.NewUserRealm(bob))
	AddRow(cross(cur), "t_signup", "A2:C20", "Bob | soup | 4")
	expect(t, "t_signup", "D2", bob.String())
	expect(t, "t_signup", "C22", "4")
	uassert.AbortsContains(t, cur, "not yours", func() { Set(cross(cur), "t_signup", "D2", "x") })
}

// TestHeavySheet checks that a sheet built to be slow ends in #LIMIT!.
func TestHeavySheet(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "heavy", "Heavy", 26, 200)
	Set(cross(cur), "heavy", "A1", "1")
	Set(cross(cur), "heavy", "B1", "=SUM($A$1:$A$200)+SUMPRODUCT($A$1:$A$200,$A$1:$A$200)+COUNTIF($A$1:$A$200,1)")
	Copy(cross(cur), "heavy", "A1", "A2:A200")
	Copy(cross(cur), "heavy", "B1", "B2:B200")
	Set(cross(cur), "heavy", "C1", "=SUM(B1:B200)")
	expect(t, "heavy", "B1", "600")
	expect(t, "heavy", "C1", "#LIMIT!")
}

func TestRenderPages(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	NewSheet(cross(cur), "page", "A *page* <b>", 4, 60)
	Set(cross(cur), "page", "A1", "Label")
	Set(cross(cur), "page", "B1", "=1/4")
	Set(cross(cur), "page", "B2", "=1/0")
	Set(cross(cur), "page", "A50", "far down")
	Grant(cross(cur), "page", "A3:B9", anyone)
	AddChart(cross(cur), "page", "bar", "Bars", "A1:A2", "B1:B2")
	has := func(path string, wants ...string) {
		t.Helper()
		out := Render(path)
		for _, w := range wants {
			if !strings.Contains(out, w) {
				t.Errorf("%q lacks %q:\n%s", path, w, out)
			}
		}
	}
	has("", "# Cellar", ":page)", `A \*page\* \<b`)
	has("all", "`page`")
	has("new", `exec="NewSheet"`, `exec="NewFromTemplate"`, `value="contest"`)
	has("help", "`SUM(values...)`", "`XLOOKUP(key, keys, values, [fallback])`")
	has("page", "| **1** | Label | [0\\.25](/r/dev/cellar/v1:page/B1) |", "DIV/0", "data:image/svg+xml;base64,", `exec="AddRow"`, "Rows below")
	has("page?from=31", "far down", "Rows above")
	has("page/rows", "**1** · Label · [0\\.25]", "Rows below")
	has("page/rows?from=31", "**50** · Label: far down", "Rows above")
	has("page/formulas", "=1/4")
	has("page/edit", `exec="Set"`, `exec="Paste"`, `exec="Copy"`, `exec="Clear"`, `exec="Grant"`, `exec="Entrust"`, `exec="Lock"`, `exec="AddChart"`)
	has("page/rules", "A3:B9", "Nothing is locked")
	has("page/csv", "Label,0.25")
	has("page/B1", "0\\.25", "=1/4", `exec="Set"`)
	has("page/B2", "divides by zero")
	has("page/b1", "=1/4")
	has("page/D60", "empty")
	has("page/E1", "No such page")
	has("page/A61", "No such page")
	has("page/x/y", "No such page")
	has("nothing", "No such sheet")
	for _, p := range []string{"/", "//", "page/", "page//", "page?from=-1", "page?from=x", "page?from=99999999999999999999",
		"page?%zz", "all?from=1000", "?", "page/B1?x=y", "<script>", "`", strings.Repeat("a/", 50), "\xff", "new/x"} {
		if Render(p) == "" {
			t.Errorf("%q renders nothing", p)
		}
	}
}

// TestRenderIsSafe checks that what people write cannot become markup.
func TestRenderIsSafe(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(alice))
	evil := []string{
		"a | b | c",
		"[click](javascript:alert(1))",
		"![x](https://example.com/x.png)",
		"<gno-form exec=\"Transfer\">",
		"</gno-form>",
		"`code`",
		"**bold** _it_ # head",
		"\" onmouseover=\"x",
		"</svg><script>alert(1)</script>",
		"&lt;b&gt;",
	}
	NewSheet(cross(cur), "evil", "<gno-form> | [x](y)", 4, 12)
	for i, s := range evil {
		Set(cross(cur), "evil", "A"+strconv.Itoa(i+1), s)
		Set(cross(cur), "evil", "B"+strconv.Itoa(i+1), "=A"+strconv.Itoa(i+1)+"&\"\"")
		Set(cross(cur), "evil", "C"+strconv.Itoa(i+1), "1")
	}
	AddChart(cross(cur), "evil", "bar", "<b>|](x)", "A1:A10", "C1:C10")
	Grant(cross(cur), "evil", "A3:C10", anyone)
	for _, p := range []string{"", "all", "evil", "evil/rows", "evil/formulas", "evil/edit", "evil/rules", "evil/A4", "evil/A8", "evil/B4"} {
		out := Render(p)
		// Form fields show raw text in quotes; nothing may close the quote.
		for _, line := range strings.Split(out, "\n") {
			if strings.HasPrefix(line, "<gno-input") {
				if !strings.HasSuffix(line, "/>") || strings.Count(line, ">") != 1 || strings.Count(line, "<") != 1 || strings.Count(line, "\"")%2 != 0 {
					t.Errorf("page %q has a broken field: %s", p, line)
				}
				continue
			}
			line = unescaped(line)
			for _, bad := range []string{"<script", "<gno-form>", "Transfer\">", "](javascript", "![x](https", "`code`", "**bold"} {
				if strings.Contains(line, bad) {
					t.Errorf("page %q contains %q: %s", p, bad, line)
				}
			}
		}
		// Every table row keeps its number of columns.
		if p == "evil" {
			for _, line := range strings.Split(out, "\n") {
				if strings.HasPrefix(line, "| **") {
					bars := strings.Count(line, "|") - strings.Count(line, "\\|")
					if bars != 6 {
						t.Errorf("row has %d bars: %s", bars, line)
					}
				}
			}
		}
	}
	// The test is not blind: without escaping it would see the markup.
	uassert.True(t, strings.Contains(unescaped("x <script"), "<script"))
	uassert.False(t, strings.Contains(unescaped("x \\<script"), "<script"))
	for _, c := range []struct {
		in   string
		n    int
		want string
	}{{"héllo", 5, "héllo"}, {"héllo", 4, "hél…"}, {"", 3, ""}, {"abc", 3, "abc"}, {"日本語です", 3, "日本…"}} {
		uassert.Equal(t, c.want, clip(c.in, c.n))
	}
	svg, _ := bars([]string{"</svg><script>", "a&b"}, []formula.Num{1, 2})
	uassert.False(t, strings.Contains(svg, "<script"))
	uassert.True(t, strings.Contains(svg, "a&amp;b"))
}

// unescaped removes backslash escapes, leaving only active markup.
func unescaped(s string) string {
	out := ""
	for i := 0; i < len(s); i++ {
		if s[i] == '\\' && i+1 < len(s) {
			i++
			continue
		}
		out += s[i : i+1]
	}
	return out
}
