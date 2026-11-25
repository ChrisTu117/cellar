package pot

import (
	"chain"
	"chain/banker"
	"strings"
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
	"gno.land/r/dev/cellar/v1"
)

var (
	owner  = testutils.TestAddress("owner")
	judge  = testutils.TestAddress("judge")
	first  = testutils.TestAddress("first")
	second = testutils.TestAddress("second")
	third  = testutils.TestAddress("third")
	lurker = testutils.TestAddress("lurker")
)

func coins(a address) int64 { return banker.NewReadonlyBanker().GetCoin(a, "ugnot") }

func fund(number int, ugnot int64) {
	testing.IssueCoins(Address(number), chain.NewCoins(chain.NewCoin("ugnot", ugnot)))
}

// contest makes a sheet with scores in B2:B4, payees in C2:C4, shares in
// D2:D4 and the ready cell in E1.
func contest(cur realm, name string) {
	testing.SetRealm(testing.NewUserRealm(owner))
	cellar.NewSheet(cross(cur), name, "Contest", 5, 4)
	cellar.Paste(cross(cur), name, "A1", "Entry|Score|Payee|Share|=COUNT(B2:B4)=3")
	cellar.Paste(cross(cur), name, "C2", first.String()+"|=B2\n"+second.String()+"|=B3\n"+third.String()+"|=B4")
	cellar.Entrust(cross(cur), name, "B2:B4", judge.String())
	cellar.Lock(cross(cur), name, "C2:D4")
	cellar.Lock(cross(cur), name, "E1")
}

func score(cur realm, name, a, b, c string) {
	testing.SetRealm(testing.NewUserRealm(judge))
	cellar.Set(cross(cur), name, "B2", a)
	cellar.Set(cross(cur), name, "B3", b)
	cellar.Set(cross(cur), name, "B4", c)
}

func TestSettle(cur realm, t *testing.T) {
	contest(cur, "bakeoff")
	testing.SetRealm(testing.NewUserRealm(owner))
	n := Open(cross(cur), "bakeoff", "C2:C4", "D2:D4", "E1", 100000)
	fund(n, 1000)
	testing.SetRealm(testing.NewUserRealm(lurker))
	uassert.AbortsContains(t, cur, "E1 is not TRUE yet", func() { Settle(cross(cur), n) })
	uassert.AbortsContains(t, cur, "deadline has not passed", func() { Refund(cross(cur), n) })
	score(cur, "bakeoff", "3", "2", "1")

	before := []int64{coins(first), coins(second), coins(third), coins(lurker)}
	testing.SetRealm(testing.NewUserRealm(lurker)) // anyone may press the button; nobody else gains from it
	Settle(cross(cur), n)
	uassert.Equal(t, int64(500), coins(first)-before[0])
	uassert.Equal(t, int64(333), coins(second)-before[1])
	uassert.Equal(t, int64(166), coins(third)-before[2])
	uassert.Equal(t, int64(0), coins(lurker)-before[3])
	uassert.Equal(t, int64(1), Balance(n)) // what cannot be divided stays
	uassert.Equal(t, int64(999), mustPot(n).paid)
	uassert.AbortsContains(t, cur, "nothing to pay out", func() { Settle(cross(cur), n) })

	fund(n, 599) // later money follows the same rule
	Settle(cross(cur), n)
	uassert.Equal(t, int64(800), coins(first)-before[0])
	uassert.Equal(t, int64(0), Balance(n))
}

// TestConservation settles random amounts with random shares: nothing is
// created or lost, nobody gets more than their share, and at most one ugnot
// per payee stays behind.
func TestConservation(cur realm, t *testing.T) {
	contest(cur, "random")
	testing.SetRealm(testing.NewUserRealm(owner))
	n := Open(cross(cur), "random", "C2:C4", "D2:D4", "E1", 100000)
	seed := uint64(5)
	next := func(max uint64) uint64 {
		seed = seed*6364136223846793005 + 1442695040888963407
		return (seed >> 20) % max
	}
	amounts := []int64{1, 2, 3, 7, 999999999999, 9000000000000000000}
	for _, amount := range amounts {
		shares := [3]uint64{next(1000), next(1000000), 1 + next(50)}
		score(cur, "random", utoa(shares[0]), utoa(shares[1]), utoa(shares[2]))
		fund(n, amount-Balance(n))
		total := Balance(n)
		var got [3]int64
		who := []address{first, second, third}
		for i, a := range who {
			got[i] = -coins(a)
		}
		plan, problem := mustPot(n).plan(total)
		uassert.Equal(t, "", problem)
		sum := int64(0)
		for i, p := range plan {
			if p.amount < 0 {
				t.Fatalf("negative payment")
			}
			sum += p.amount
			// amount <= total*share/sum, checked without rounding on
			// numbers small enough to multiply
			if total < 1000000 {
				all := shares[0] + shares[1] + shares[2]
				if uint64(p.amount)*all > uint64(total)*shares[i] || uint64(p.amount+1)*all <= uint64(total)*shares[i] {
					t.Errorf("payee %d of %d gets %d", i, total, p.amount)
				}
			}
		}
		if sum > total || total-sum >= 3 {
			t.Fatalf("total %d, paid %d", total, sum)
		}
		if sum == 0 {
			continue
		}
		testing.SetRealm(testing.NewUserRealm(lurker))
		Settle(cross(cur), n)
		for i, a := range who {
			got[i] += coins(a)
			uassert.Equal(t, plan[i].amount, got[i])
		}
		uassert.Equal(t, total-sum, Balance(n))
		// Money paid to the test addresses is taken out of the way.
	}
}

func utoa(u uint64) string {
	if u == 0 {
		return "0"
	}
	s := ""
	for ; u > 0; u /= 10 {
		s = string(rune('0'+u%10)) + s
	}
	return s
}

func TestPotsAreSeparate(cur realm, t *testing.T) {
	contest(cur, "one")
	contest(cur, "two")
	testing.SetRealm(testing.NewUserRealm(owner))
	a := Open(cross(cur), "one", "C2:C4", "D2:D4", "E1", 100000)
	b := Open(cross(cur), "two", "C2:C4", "D2:D4", "E1", 100000)
	uassert.NotEqual(t, Address(a).String(), Address(b).String())
	fund(a, 600)
	fund(b, 60)
	score(cur, "one", "1", "0", "0")
	before := coins(first)
	Settle(cross(cur), a)
	uassert.Equal(t, int64(600), coins(first)-before)
	uassert.Equal(t, int64(0), Balance(a))
	uassert.Equal(t, int64(60), Balance(b))
}

func TestRefund(cur realm, t *testing.T) {
	contest(cur, "late")
	testing.SetRealm(testing.NewUserRealm(owner))
	deadline := testing.GetContext().Height + 10
	n := Open(cross(cur), "late", "C2:C4", "D2:D4", "E1", deadline)
	fund(n, 70)
	testing.SetRealm(testing.NewUserRealm(lurker))
	uassert.AbortsContains(t, cur, "deadline has not passed", func() { Refund(cross(cur), n) })
	testing.SetHeight(deadline)
	testing.SetRealm(testing.NewUserRealm(lurker))
	uassert.AbortsContains(t, cur, "deadline has not passed", func() { Refund(cross(cur), n) })
	testing.SetHeight(deadline + 1)
	testing.SetRealm(testing.NewUserRealm(lurker))
	before := coins(owner)
	Refund(cross(cur), n) // anyone may call it; the opener gets the money
	uassert.Equal(t, int64(70), coins(owner)-before)
	uassert.Equal(t, int64(0), coins(lurker))
	uassert.AbortsContains(t, cur, "nothing to refund", func() { Refund(cross(cur), n) })
	// Once the sheet is ready there is no refund, late or not.
	fund(n, 30)
	score(cur, "late", "1", "1", "1")
	testing.SetRealm(testing.NewUserRealm(owner))
	uassert.AbortsContains(t, cur, "settle instead", func() { Refund(cross(cur), n) })
	Settle(cross(cur), n)
	uassert.Equal(t, int64(0), Balance(n))
}

func TestBadShares(cur realm, t *testing.T) {
	contest(cur, "shares")
	testing.SetRealm(testing.NewUserRealm(owner))
	n := Open(cross(cur), "shares", "C2:C4", "D2:D4", "E1", 100000)
	fund(n, 100)
	for _, c := range [][4]string{
		{"1", "-1", "1", "share 2 is not"},
		{"0", "0", "0", "all shares are zero"},
		{"9000000000000", "9000000000000", "1", "shares are too large"},
	} {
		score(cur, "shares", c[0], c[1], c[2])
		testing.SetRealm(testing.NewUserRealm(owner))
		uassert.AbortsContains(t, cur, c[3], func() { Settle(cross(cur), n) })
		uassert.Equal(t, int64(100), Balance(n))
	}
	score(cur, "shares", "0", "0.000001", "0")
	before := coins(second)
	Settle(cross(cur), n)
	uassert.Equal(t, int64(100), coins(second)-before)
}

func TestBadPayee(cur realm, t *testing.T) {
	testing.SetRealm(testing.NewUserRealm(owner))
	cellar.NewSheet(cross(cur), "names", "Names", 4, 3)
	cellar.Paste(cross(cur), "names", "A1", "not an address|5|TRUE\n|0")
	cellar.Lock(cross(cur), "names", "A1:C2")
	n := Open(cross(cur), "names", "A1:A2", "B1:B2", "C1", 100000)
	fund(n, 10)
	uassert.AbortsContains(t, cur, "payee 1 is not an address", func() { Settle(cross(cur), n) })
	uassert.True(t, strings.Contains(Render("1"), "# Pot 1"))
	uassert.Equal(t, int64(10), Balance(n))
}

func TestOpenChecks(cur realm, t *testing.T) {
	contest(cur, "checks")
	testing.SetRealm(testing.NewUserRealm(owner))
	for _, c := range []struct {
		sheet, payees, shares, ready string
		deadline                     int64
		want                         string
	}{
		{"nothing", "C2:C4", "D2:D4", "E1", 100000, "no sheet named"},
		{"checks", "C2:C4", "D2:D3", "E1", 100000, "lines of the same length"},
		{"checks", "C2:D3", "C2:D3", "E1", 100000, "lines of the same length"},
		{"checks", "x", "D2:D4", "E1", 100000, "lines of the same length"},
		{"checks", "C2:C4", "D2:D4", "E1:E2", 100000, "ready is one cell"},
		{"checks", "C2:C4", "B2:B4", "E1", 100000, "B2:B4 must be locked"},
		{"checks", "A2:A4", "D2:D4", "E1", 100000, "A2:A4 must be locked"},
		{"checks", "C2:C4", "D2:D4", "E2", 100000, "E2 must be locked"},
		{"checks", "C2:C4", "D2:D4", "E1", 0, "block in the future"},
	} {
		uassert.AbortsContains(t, cur, c.want, func() {
			Open(cross(cur), c.sheet, c.payees, c.shares, c.ready, c.deadline)
		})
	}
	uassert.AbortsContains(t, cur, "no such pot", func() { Settle(cross(cur), 0) })
	uassert.AbortsContains(t, cur, "no such pot", func() { Settle(cross(cur), 9999) })
	uassert.AbortsContains(t, cur, "no such pot", func() { Refund(cross(cur), -1) })
}

func TestPotRender(cur realm, t *testing.T) {
	contest(cur, "shown")
	testing.SetRealm(testing.NewUserRealm(owner))
	n := Open(cross(cur), "shown", "C2:C4", "D2:D4", "E1", 100000)
	fund(n, 1500000)
	out := Render(utoa(uint64(n)))
	uassert.True(t, strings.Contains(out, "1.5 GNOT"))
	uassert.True(t, strings.Contains(out, "E1 is not TRUE yet"))
	uassert.True(t, strings.Contains(out, Address(n).String()))
	score(cur, "shown", "2", "1", "0")
	out = Render(utoa(uint64(n)))
	uassert.True(t, strings.Contains(out, "| 1 GNOT |"))
	uassert.True(t, strings.Contains(out, "func=Settle&number="))
	uassert.True(t, strings.Contains(Render(""), "/r/dev/cellar/v1:shown"))
	for _, p := range []string{"0", "-1", "x", "999", "1/2", "<b>"} {
		uassert.True(t, strings.Contains(Render(p), "No such pot"))
	}
}
