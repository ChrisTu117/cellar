#!/bin/sh
# Runs tools/deploy.sh against a stand-in gnokey that answers balance and sheet queries
# the way gnokey v1.8.0 prints them, and records every transaction it is asked
# to sign. Uses no network and no keys.
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
cat >"$tmp/bin/gnokey" <<'STUB'
#!/bin/sh
case "$1 $2" in
"query bank/balances/"*)
	case $BALANCE in
	down) echo "Error: post failed: connection refused" >&2; exit 1 ;;
	none) printf 'height: 0\ndata: ""\n' ;;
	*) printf 'height: 0\ndata: "%s"\n' "$BALANCE" ;;
	esac ;;
"query vm/qpkgmeta_json") printf 'height: 0\ndata: {"path":"x","status":"inert"}\n' ;;
"query vm/qeval")
	case " ${OPEN:-} " in
	*" $(echo "$4" | sed 's/.*Exists("\(.*\)")/\1/') "*) printf 'height: 0\ndata: (true bool)\n' ;;
	*) printf 'height: 0\ndata: (false bool)\n' ;;
	esac ;;
"maketx "*) echo "$2" >>"$TXLOG" ;;
*) echo "unexpected: $*" >&2; exit 1 ;;
esac
STUB
chmod +x "$tmp/bin/gnokey"
export PATH="$tmp/bin:$PATH" TXLOG="$tmp/tx" DIST="$tmp/dist"
addr=g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5
failed=0

# expect NAME BALANCE COMMAND EXIT TXS TEXT
expect() {
	: >"$TXLOG"
	BALANCE=$2 "$root/tools/deploy.sh" "$3" "$addr" mykey >"$tmp/out" 2>&1
	code=$?
	txs=$(wc -l <"$TXLOG" | tr -d ' ')
	if [ "$code" -ne "$4" ] || [ "$txs" != "$5" ] || ! grep -q "$6" "$tmp/out"; then
		echo "FAIL  $1: exit $code, $txs transactions"
		sed 's/^/      /' "$tmp/out"
		failed=1
	else
		echo "ok    $1"
	fi
}

expect "submit, address never funded" none submit 1 0 "holds 0 GNOT on onyx-1; this needs at least 60"
expect "submit, too little" 59999999ugnot submit 1 0 "faucet.gno.land"
expect "submit, node unreachable" down submit 1 0 "could not read the balance"
expect "submit, enough" 60000000ugnot submit 0 3 '"status":"inert"'
expect "submit, other coins first" "5foo,300000000ugnot" submit 0 3 '"status":"inert"'
expect "demo, too little" 4999999ugnot demo 1 0 "this needs at least 5"
expect "demo, enough" 300000000ugnot demo 0 4 "Cellar:"
export OPEN=bakeoff
expect "demo again after one sheet was opened" 300000000ugnot demo 0 3 "bakeoff is open already"
OPEN="bakeoff potluck tab vault"
expect "demo again after all were opened" 300000000ugnot demo 0 0 "vault is open already"
exit $failed
