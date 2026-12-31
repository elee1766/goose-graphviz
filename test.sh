#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
export PATH="/home/a/repo/github.com/aardappel/goose/build:$PATH"

echo "==> Type-checking pure-Goose core library & tests"
goose check "$ROOT/goose_graphviz.goose"
goose check "$ROOT/tests/test_graphviz.goose"

echo "==> Building & running pure-Goose test suite (zero C deps)"
goose build "$ROOT/tests/test_graphviz.goose"
"$ROOT/tests/test_graphviz"

echo "==> Type-checking & running optional Cairo/Pango subpackage"
goose check "$ROOT/tests/test_cairo.goose"
goose build "$ROOT/tests/test_cairo.goose"
"$ROOT/tests/test_cairo"

echo "==> Building goose_dot CLI"
goose check "$ROOT/cmd/goose_dot.goose"
goose build "$ROOT/cmd/goose_dot.goose"
echo "Built: $ROOT/cmd/goose_dot"
