#!/bin/sh
# Deploys Cellar under your own address. Your key stays in your gnokey.
#
#   tools/deploy.sh prepare ADDRESS       write dist/ with ADDRESS as namespace
#   tools/deploy.sh submit  ADDRESS KEY   submit the packages (asks for the password of KEY)
#   tools/deploy.sh status  ADDRESS       has the network enabled them yet?
#   tools/deploy.sh demo    ADDRESS KEY   open one sheet from each template
#   tools/deploy.sh links   ADDRESS       print the pages to open
#
# The testnet checks new packages before it enables them, which took about an
# hour in November 2026, so `submit` can be followed by `status` later. Set
# REMOTE, CHAINID and WEB for another network. `submit` and `demo` first check
# that ADDRESS holds enough GNOT and stop before asking for a password if not.
set -eu

REMOTE=${REMOTE:-https://rpc.onyx.testnets.gno.land:443}
CHAINID=${CHAINID:-onyx-1}
WEB=${WEB:-https://onyx.testnets.gno.land}
root=$(cd "$(dirname "$0")/.." && pwd)
dist=${DIST:-$root/dist}

usage() {
	sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
	exit 2
}

[ $# -ge 2 ] || usage
cmd=$1
addr=$2
key=${3:-}
echo "$addr" | grep -Eq '^g1[a-z0-9]{38}$' || { echo "$addr is not a gno address" >&2; exit 2; }

FORMULA=gno.land/p/$addr/cellar/formula/v1
CELLAR=gno.land/r/$addr/cellar/v1
POT=gno.land/r/$addr/cellar/pot/v1

prepare() {
	rm -rf "$dist"
	for pkg in formula cellar pot; do
		mkdir -p "$dist/$pkg"
		for f in "$root/gno/$pkg"/*.gno "$root/gno/$pkg/gnomod.toml"; do
			case $f in *_test.gno) continue ;; esac
			sed "s#gno\.land/\([pr]\)/dev/cellar#gno.land/\1/$addr/cellar#g" "$f" > "$dist/$pkg/$(basename "$f")"
		done
	done
	if grep -rn 'dev/cellar' "$dist"; then
		echo "a path was not rewritten" >&2
		exit 1
	fi
}

# funds stops before any transaction when ADDRESS holds less than NEED ugnot.
# An address the faucet never paid does not exist on chain, and gnokey would
# only say "unknown address" after the password.
funds() { # need
	out=$(gnokey query "bank/balances/$addr" -remote "$REMOTE") || {
		echo "could not read the balance of $addr from $REMOTE" >&2
		exit 1
	}
	have=$(printf '%s\n' "$out" | grep -o '[0-9]*ugnot' | head -n 1 | sed 's/ugnot$//')
	have=${have:-0}
	if [ "$have" -lt "$1" ]; then
		echo "$addr holds $((have / 1000000)) GNOT on $CHAINID; this needs at least $(($1 / 1000000))." >&2
		echo "Get test GNOT for this address from https://faucet.gno.land ($CHAINID), then run this again." >&2
		exit 1
	fi
}

# submit sends one package. Gas follows its size, at the current price of one
# ugnot per 1000 gas with some room.
submit() {
	bytes=$(cat "$dist/$1"/* | wc -c | tr -d ' ')
	gas=$((bytes * 1800 + 20000000))
	gnokey maketx addpkg -pkgpath "$2" -pkgdir "$dist/$1" \
		-gas-wanted "$gas" -gas-fee "$((gas / 1000 * 3 / 2))ugnot" -max-deposit 60000000ugnot \
		-chainid "$CHAINID" -remote "$REMOTE" "$key"
}

call() { # function and arguments
	fn=$1
	shift
	set -- "$@" --
	while [ "$1" != -- ]; do
		set -- "$@" -args "$1"
		shift
	done
	shift
	gnokey maketx call -pkgpath "$CELLAR" -func "$fn" "$@" \
		-gas-wanted 200000000 -gas-fee 300000ugnot -max-deposit 20000000ugnot \
		-chainid "$CHAINID" -remote "$REMOTE" "$key"
}

# sheet opens one sheet from a template unless a sheet of that name is open
# already, so `demo` can be run again after a failed or cancelled transaction.
sheet() { # template name title
	if gnokey query vm/qeval -data "$CELLAR.Exists(\"$2\")" -remote "$REMOTE" 2>/dev/null | grep -q '(true bool)'; then
		echo "$2 is open already; skipping it"
		return
	fi
	call NewFromTemplate "$@"
}

status() {
	for p in "$FORMULA" "$CELLAR" "$POT"; do
		printf '%s\n  ' "$p"
		gnokey query vm/qpkgmeta_json -data "$p" -remote "$REMOTE" | grep -o '"status":"[a-z]*"' || echo "not submitted"
	done
}

links() {
	echo "Cellar:  $WEB/r/$addr/cellar/v1"
	echo "Pots:    $WEB/r/$addr/cellar/pot/v1"
	echo "Package: $WEB/p/$addr/cellar/formula/v1"
}

case $cmd in
prepare)
	prepare
	echo "wrote $dist"
	;;
submit)
	[ -n "$key" ] || usage
	# Storage deposits are taken when the network enables the packages, an
	# hour or more after this, so the room has to be there now.
	funds 60000000
	prepare
	submit formula "$FORMULA"
	submit cellar "$CELLAR"
	submit pot "$POT"
	status
	;;
status) status ;;
demo)
	[ -n "$key" ] || usage
	funds 5000000
	sheet contest bakeoff "Tavern bake-off"
	sheet signup potluck "Friday potluck"
	sheet split tab "The tab"
	sheet vault vault "Tavern vault"
	links
	;;
links) links ;;
*) usage ;;
esac
