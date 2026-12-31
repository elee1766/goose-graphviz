#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
export PATH="/home/a/repo/github.com/aardappel/goose/build:$PATH"

"$ROOT/scripts/gen_parser.sh"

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

echo "==> Building C FFI shared libraries & running C + Python host tests"
goose build --shared -o "$ROOT/ffi/libgoose_graphviz.so" "$ROOT/ffi/goose_graphviz_ffi.goose"
goose build --shared -o "$ROOT/ffi/libgoose_graphviz_cairo.so" "$ROOT/ffi/goose_graphviz_cairo_ffi.goose"
cc -O2 -Wall -Wextra -I"$ROOT/include" "$ROOT/ffi/example.c" "$ROOT/ffi/libgoose_graphviz.so" -Wl,-rpath,'$ORIGIN' -o "$ROOT/ffi/example_c"
cc -O2 -Wall -Wextra -I"$ROOT/include" "$ROOT/ffi/example_cairo.c" "$ROOT/ffi/libgoose_graphviz_cairo.so" -Wl,-rpath,'$ORIGIN' -o "$ROOT/ffi/example_cairo_c"
"$ROOT/ffi/example_c"
"$ROOT/ffi/example_cairo_c"
python3 "$ROOT/ffi/example.py"
