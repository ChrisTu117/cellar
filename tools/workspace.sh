#!/bin/sh
# Builds a gno workspace in the directory $1: this repository's packages plus
# the packages they import, copied from $GNOROOT/examples. Tests run there need
# no network.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
out=$1
: "${GNOROOT:?set GNOROOT to a checkout of gnolang/gno v1.8.0}"
mkdir -p "$out"
cp -R "$root/gno" "$out/gno"
: > "$out/gnowork.toml"

imports() { # the packages imported by the files given
	grep -hE '^[[:space:]]*(import[[:space:]]+)?([a-z0-9_]+[[:space:]]+)?"gno\.land/[pr]/[^"]+"[[:space:]]*(//.*)?$' "$@" |
		grep -oE 'gno\.land/[^"]+' | grep -v '/dev/cellar/' | sort -u
}

# Copy imports, and their imports, until there is nothing new.
todo=$(imports $(find "$out/gno" -name '*.gno'))
while [ -n "$todo" ]; do
	next=
	for p in $todo; do
		[ -d "$out/deps/$p" ] && continue
		[ -d "$GNOROOT/examples/$p" ] || { echo "missing $p in GNOROOT/examples" >&2; exit 1; }
		mkdir -p "$out/deps/$p"
		# tests of a dependency are its own business
		for f in "$GNOROOT/examples/$p"/*; do
			case $f in *_test.gno | *_filetest.gno) continue ;; esac
			[ -f "$f" ] && cp "$f" "$out/deps/$p/"
		done
		next="$next $(imports "$out/deps/$p"/*.gno || true)"
	done
	todo=$(for p in $next; do [ -d "$out/deps/$p" ] || echo "$p"; done | sort -u)
done
