#!/bin/bash
# Runs every check. Needs gno and gnodev v1.8.0 and python3 on PATH, and GNOROOT
# set to a checkout of gnolang/gno v1.8.0. Uses no network.
set -u
cd "$(dirname "$0")/.."
root=$PWD
: "${GNOROOT:?set GNOROOT to a checkout of gnolang/gno v1.8.0}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GNOHOME=$tmp/gnohome
failed=0

# Keep gno from fetching packages: everything it needs is in GNOROOT.
offline=()
if unshare -rn true 2>/dev/null; then offline=(unshare -rn); fi

step() { # name, command
	local name=$1 log=$tmp/log
	shift
	if "$@" >"$log" 2>&1; then
		echo "ok    $name"
	else
		echo "FAIL  $name"
		grep -vE '^\s+#|Block\(|static:|GAS' "$log" | tail -40
		failed=1
	fi
}

version_is() { gno version | grep -q 'v1\.8\.'; }
formatted() { for p in formula cellar pot; do gno fmt -diff -imports=false "gno/$p" || return 1; done; }
in_workspace() { (cd "$tmp/ws" && "${offline[@]}" "$@"); }
gas() { grep -q '^ok' "$tmp/cellar.out" && python3 "$root/tools/check_gas.py" <"$tmp/cellar.out"; }
test_cellar() { in_workspace gno test -v ./gno/cellar >"$tmp/cellar.out" 2>&1 || { cat "$tmp/cellar.out"; return 1; }; }
deployable() {
	DIST=$tmp/ws2/gno "$root/tools/deploy.sh" prepare g1jg8mtutu9khhfwc4nxmuhcpftf0pajdhfvsqf5 || return 1
	cp -R "$tmp/ws/deps" "$tmp/ws2/deps"
	: >"$tmp/ws2/gnowork.toml"
	(cd "$tmp/ws2" && "${offline[@]}" gno lint ./gno/formula ./gno/cellar ./gno/pot)
}
end_to_end() {
	if [ ${#offline[@]} -gt 0 ]; then
		unshare -rn sh -c 'ip link set lo up 2>/dev/null; exec python3 tools/e2e/flow.py'
	else
		python3 tools/e2e/flow.py
	fi
}

step "gno is v1.8" version_is
step "README matches the code" python3 tools/check_readme.py
step "reference arithmetic is up to date" python3 tools/oracle/exact_numbers.py --check
step "model results are up to date" python3 tools/oracle/model.py --check
step "code is formatted" formatted
step "workspace" tools/workspace.sh "$tmp/ws"
mkdir -p "$tmp/ws2"
for p in formula cellar pot; do step "lint $p" in_workspace gno lint "./gno/$p"; done
step "test formula" in_workspace gno test ./gno/formula
step "test cellar" test_cellar
step "gas of the slowest pages" gas
step "test pot" in_workspace gno test ./gno/pot
step "packages rewritten for an address still build" deployable
step "deploy stops before signing when the address cannot pay" tools/deploy_test.sh
step "end to end on a local chain" end_to_end
if command -v go >/dev/null; then step "formula under the Go compiler" tools/gotest.sh; fi

[ $failed = 0 ] && echo "all checks passed"
exit $failed
