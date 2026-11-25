#!/bin/sh
# Runs the formula package's tests with the Go compiler. The package is plain
# Go, so this is a fast second opinion; `gno test` is the real check.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf 'module formula\n\ngo 1.23\n' > "$tmp/go.mod"
for f in "$root"/gno/formula/*.gno; do
	cp "$f" "$tmp/$(basename "${f%.gno}").go"
done
cd "$tmp" && go test ./... "$@"
