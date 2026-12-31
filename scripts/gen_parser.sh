#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="/home/a/repo/github.com/aardappel/goose/build:$PATH"

if [ -n "${GOOSEYACC_BIN:-}" ]; then
    GOOSEYACC="$GOOSEYACC_BIN"
elif command -v gooseyacc >/dev/null 2>&1; then
    GOOSEYACC="$(command -v gooseyacc)"
elif [ -x "$ROOT/../gooseyacc/gooseyacc" ]; then
    GOOSEYACC="$ROOT/../gooseyacc/gooseyacc"
elif [ -f "$ROOT/../gooseyacc/gooseyacc.goose" ]; then
    echo "==> Building gooseyacc from $ROOT/../gooseyacc"
    goose build -o "$ROOT/../gooseyacc/gooseyacc" "$ROOT/../gooseyacc/gooseyacc.goose"
    GOOSEYACC="$ROOT/../gooseyacc/gooseyacc"
else
    echo "error: gooseyacc not found; set GOOSEYACC_BIN or install https://github.com/elee1766/gooseyacc" >&2
    exit 1
fi

OUT_V="$(mktemp /tmp/dot_parser.XXXXXX.output)"
trap 'rm -f "$OUT_V"' EXIT

echo "==> Compiling grammar/dot.y -> src/dot_parser.goose"
"$GOOSEYACC" -l -p gv -o "$ROOT/src/dot_parser.goose" -v "$OUT_V" "$ROOT/grammar/dot.y"
grep -q "0 shift/reduce, 0 reduce/reduce conflicts reported" "$OUT_V"
echo "    verified: 0 shift/reduce, 0 reduce/reduce conflicts"
