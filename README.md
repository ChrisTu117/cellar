# Cellar

**Shared sheets with rules nobody can bend, on [Gno.land](https://gno.land).**

A group often runs on a spreadsheet: judges fill in scores, friends log what they
paid, guests sign up. It works until someone edits a cell they should not, or the
owner "fixes" a formula after the fact. Cellar is a sheet where those rules are
part of the sheet, and the chain keeps them:

- **Lock** an area and nobody can change it again, the owner included.
- **Entrust** an area to someone and the owner gives up the right to touch it.
- **Open** an area to anyone: visitors fill empty cells, and nobody else can
  overwrite what they wrote.
- **Formulas** are parsed and worked out by the contract itself, so what you see
  is what the rules say. They can read the chain, and other realms can read them.

Everything runs in gnoweb: the pages, the tables, the charts and the forms all
come from the realm. There is no server and no separate front end.

![A contest sheet: three judges, locked totals, a chart](docs/bakeoff.png)

## Try it

<!-- LIVE-LINKS -->
Cellar runs on the Onyx testnet (`onyx-1`):

- Cellar: https://onyx.testnets.gno.land/r/g1pqtgghwrs33pxfl492yruc6l6x83hpr5lf46kr/cellar/v1
- One sheet from each template: [contest](https://onyx.testnets.gno.land/r/g1pqtgghwrs33pxfl492yruc6l6x83hpr5lf46kr/cellar/v1:bakeoff), [sign-up](https://onyx.testnets.gno.land/r/g1pqtgghwrs33pxfl492yruc6l6x83hpr5lf46kr/cellar/v1:potluck),
  [split](https://onyx.testnets.gno.land/r/g1pqtgghwrs33pxfl492yruc6l6x83hpr5lf46kr/cellar/v1:tab), [vault](https://onyx.testnets.gno.land/r/g1pqtgghwrs33pxfl492yruc6l6x83hpr5lf46kr/cellar/v1:vault)
- Pots: https://onyx.testnets.gno.land/r/g1pqtgghwrs33pxfl492yruc6l6x83hpr5lf46kr/cellar/pot/v1
- Formula package: https://onyx.testnets.gno.land/p/g1pqtgghwrs33pxfl492yruc6l6x83hpr5lf46kr/cellar/formula/v1

Testnets get reset. If these stop working, `tools/deploy.sh` puts the same code
under any address.
<!-- /LIVE-LINKS -->

Demo video (2 minutes): https://youtu.be/7lOqZsL_YzA. It was recorded on a
local gnodev node running the same code, so wallet pop-ups are not shown.

1. Open the realm in gnoweb and press **Open a sheet**.
2. Pick a template such as `contest`, give the sheet a name, and submit with
   [Adena](https://adena.app) or with the `gnokey` command the form shows.
3. On the sheet, **Edit** writes cells. You can copy a block out of any
   spreadsheet and paste it into the form.
4. **Edit → Hand an area over for good** and **Lock an area for good** set the
   rules; the **Rules** page shows them to everyone.

| Page | Shows |
|---|---|
| `NAME` | the sheet, its charts, and a form for each open area |
| `NAME/rows` | the sheet row by row, for phones |
| `NAME/B2` | one cell: its formula, who wrote it, what it reads |
| `NAME/edit`, `NAME/rules`, `NAME/formulas`, `NAME/csv` | forms, rules, formulas, results as text |
| `help` | every function, with an example |

## Example: a contest that pays out by itself

1. Open a sheet from the `contest` template and enter the entries.
2. Entrust one column to each judge. From now on you cannot change a score.
3. Put the payees in column G, then lock the totals, the shares and the payees
   (`E2:G6`) and the cell that says whether all scores are in (`E8`).
4. Open a pot on that sheet. It has an address of its own; anyone can send GNOT
   there.
5. When the last score is in, anyone can press **Settle**. The pot divides the
   money by the locked shares. If the scores never come, the money goes back to
   the opener after the deadline.

![A pot after it has paid out](docs/pot.png)

## Packages

| Package | What it is |
|---|---|
| [`formula`](gno/formula) | pure package: parser, evaluator and 65 functions. No state, no imports outside the standard library; any realm can run it on its own data |
| [`cellar`](gno/cellar) | realm: the sheets, their rules, the pages |
| [`pot`](gno/pot) | realm: pays out GNOT by reading a sheet. Uses `cur.Sub`, so each pot is a separate address |

Reading a sheet from another realm:

```go
import "gno.land/r/ADDRESS/cellar/v1"

n, ok := cellar.Number("bakeoff", "E2")    // millionths, and whether it is a number
all := cellar.Values("bakeoff", "E2:E6")   // calculated values of an area
safe := cellar.IsLocked("bakeoff", "E2:G6") // can nobody change it any more?
```

## How it works

**Numbers** are an `int64` count of millionths. Addition is exact, multiplication
and division round to the nearest millionth with halves away from zero, and a
result that does not fit is `#NUM!`. One millionth of a GNOT is one ugnot, so
amounts of money are exact.

**Evaluation happens on read.** A transaction only stores what was typed.
Reading a cell evaluates what it depends on, once. Errors are values, so bad input
gives `#DIV/0!` or `#REF!` in a cell and never a failed page.

**Circles** are found with Tarjan's algorithm on the references written in the
formulas, with an explicit stack. A cell that can reach itself shows `#CYCLE!`,
even through a branch of `IF` that is not taken, so the answer does not depend on
which cell is looked at first.

**Work is bounded.** Every evaluation has a budget of fuel. When it runs out the
remaining cells show `#LIMIT!`. The budget and the page sizes are set so that the
slowest page we could build stays under the 3 billion gas a node allows for a
query.

**Rules** are checked in one place ([`rules.gno`](gno/cellar/rules.gno)) for every
kind of write. Locks come first, then entrusted areas, then the owner, then grants.

**Limits:** 26 columns, 200 rows, 256 bytes per cell, 400 cells per transaction,
32 grants, 32 locks and 4 charts per sheet. A view works out roughly 600 short
formulas before it runs out of fuel.

## What is checked

Each claim has a test. `tools/check_all.sh` runs all of them and also checks that
every test named here exists.

| Claim | Check |
|---|---|
| Arithmetic is exact or correctly rounded, and overflow is an error | `TestReference_add`, `TestReference_sub`, `TestReference_mul`, `TestReference_div`, `TestReference_mod`, `TestReference_round`, `TestReference_sqrt`: 6,000 cases whose answers come from Python's exact fractions (`tools/oracle/exact_numbers.py`) |
| `^` is within a millionth of the exact value below one billion | `TestReference_pow`, `TestReference_powexact` |
| Operators and functions behave as documented | `TestOperators`, `TestTotals`, `TestConditions`, `TestLookups`, `TestMathFunctions`, `TestTextFunctions`, `TestPictures`, `TestFunctionExamples` |
| Whole formulas give the same results as a separate model | `TestModel_1` to `TestModel_12`: 720 random formulas on random sheets, worked out in Python without parsing them (`tools/oracle/model.py`) |
| Circular references are found whatever cell is read first | `TestCycles`, `TestCycleOrder` (60 random graphs against reachability) |
| Bad formulas are refused with the position of the mistake; none of 1,500 random inputs panics | `TestParseErrors`, `TestNoPanic` |
| Copying moves relative references and keeps `$` ones | `TestShift`, `TestPasteAndCopy` |
| Running out of fuel gives `#LIMIT!`, never a wrong value | `TestFuel`, `TestTextLimit`, `TestHeavySheet` |
| The slowest pages stay under the query gas limit | `TestGas_longTextTable`, `TestGas_formulas`, `TestGas_textWork` and nine more, compared by `tools/check_gas.py` |
| A locked cell cannot be changed by anyone, through any function | `TestLocks` |
| The owner cannot write, lock or take back an entrusted area | `TestEntrusted`, `TestEntrustedToAnyone` |
| Visitors write data only, into empty cells or their own | `TestOpenArea` |
| Strangers cannot write or change rules | `TestStrangersCannotWrite`, `TestGrants` |
| Bad names, cells, areas and contents are refused | `TestSheetNames`, `TestBadInput`, `TestLimits` |
| What people type cannot become markup | `TestRenderIsSafe` |
| Formulas read live balances and who wrote a cell | `TestHostFunctions` |
| Templates show no errors and add up | `TestTemplates` |
| A pot only opens on locked cells | `TestOpenChecks` |
| A pot pays by the shares, loses nothing, and leaves less than one ugnot per payee | `TestSettle`, `TestConservation` |
| Pots cannot spend each other's money | `TestPotsAreSeparate` |
| A refund goes to the opener, only after the deadline and only if the sheet is not ready | `TestRefund` |
| Bad shares or payees stop a payout and keep the money | `TestBadShares`, `TestBadPayee` |
| The whole story works on a chain, and refused transactions leave no trace | `tools/e2e/flow.py` on a local `gnodev` |
| The live links above are enabled on the testnet, render, and show no error values | `tools/check_live.py` (needs network, so `check_all.sh` leaves it out) |

Not checked: the Adena wallet itself, and browsers other than Chromium.

## Run the checks

You need `gno` and `gnodev` v1.8.0, Python 3, and the standard library and examples
of [gnolang/gno](https://github.com/gnolang/gno) at tag `v1.8.0`.

```bash
git clone --depth 1 --branch v1.8.0 https://github.com/gnolang/gno.git
export GNOROOT=$PWD/gno
tools/check_all.sh
```

To check that the live testnet links still work (needs network):

```bash
python3 tools/check_live.py
```

To look around on a local chain with sample data:

```bash
python3 tools/e2e/flow.py --serve
```

## Deploy your own copy

`tools/deploy.sh` rewrites the package paths to your address and calls `gnokey`,
which keeps your key.

```bash
tools/deploy.sh submit ADDRESS KEY
tools/deploy.sh status ADDRESS
tools/deploy.sh demo ADDRESS KEY
```

Get test GNOT for ADDRESS from the faucet first: `submit` stops before asking
for a password when the address holds less than 60 GNOT, and `demo` when it
holds less than 5. `demo` skips sheets that are open already, so it can be run
again after a failed transaction. The testnet checks packages before enabling
them, which can take an hour or more.
After a reset of the testnet, run the same commands again.

## Trust and limits

- Everything on chain is public. Do not put secrets in a sheet.
- The owner of a sheet can change whatever is neither locked nor entrusted. Look
  at the **Rules** page before relying on a sheet.
- A formula can be locked while the cells it reads are not. That is how judging
  works; check both.
- A formula that reads another sheet depends on the owner of that sheet.
- A pot follows its sheet. If the sheet never becomes ready, the opener gets the
  money back, so donors trust the opener that far.
- Anyone can take an unused sheet name. The code has not been audited.

## Prior art

Cellar is not the first spreadsheet on a blockchain, and it uses no code from the
projects below.

- [Starksheet](https://github.com/the-candy-shop/starksheet-monorepo) (Starknet, EVM)
  evaluates cells on chain. Each cell is an NFT that holds a constant or one
  contract call whose arguments may be other cells; formulas are translated in the
  web app. Cellar parses formulas in the contract, has ranges, decimals, text and
  error values, and is about rules for areas and not about owning cells.
- [NFSheets](https://github.com/nfsheets/nfsheets) keeps cells as NFTs and shows them
  in Google Sheets; nothing is calculated on chain.
- [Rainlang](https://github.com/rainprotocol/specs/blob/main/rainlang.md) parses and
  runs expressions on chain, as a stack language for DeFi orders.
- [dSheets](https://blog.fileverse.io/dsheets-decentralized-google-sheets-alternative/)
  and other sheets read chain data but calculate in the browser.
- The formula language follows the conventions of ordinary spreadsheets.

## Credits

The realms import `avl`, `bptree`, `grc20`, `markdown/sanitize` and `grc20reg` from
the [Gno examples](https://github.com/gnolang/gno/tree/master/examples). The code was
written with Claude. Licensed under [MIT](LICENSE); code published to Gno.land is also
available under the network's license.
