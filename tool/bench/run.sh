#!/bin/bash
# Browser benchmark: this package (dart2js) vs jsPDF + svg2pdf.js.
#
#   tool/bench/run.sh setup         # prepare $BENCH_DIR (see README.md)
#   tool/bench/run.sh dart [task]   # compile (-O2, or $DART2JS_OPT) and run
#   tool/bench/run.sh js [task]     # run jsPDF
#
# BENCH_DIR (default build/bench) holds the page and its assets; CHROME is
# the Chrome executable (default: the macOS app).
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
B="${BENCH_DIR:-$ROOT/build/bench}"
C="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
PORT="${BENCH_PORT:-8765}"
cd "$ROOT"

if [ "$1" = setup ]; then
  mkdir -p "$B"
  cp tool/bench/bench.html "$B/"
  cp test/upstream/reference/fonts/Roboto/Roboto-Regular.ttf "$B/"
  cp test/upstream/reference/bar_graph_with_text_and_lines.svg "$B/chart.svg"
  dart run tool/bench/gen_assets.dart "$B"
  for f in jspdf.umd.min.js svg2pdf.umd.min.js; do
    [ -f "$B/$f" ] || echo "Copy $f into $B (see tool/bench/README.md)."
  done
  exit 0
fi

if [ "$1" = dart ] && [ -z "$NOCOMPILE" ]; then
  dart compile js "${DART2JS_OPT:--O2}" ${NOMINIFY:+--no-minify} \
    -o "$B/bench.dart.js" tool/bench/bench.dart >/dev/null
fi
curl -s -o /dev/null "http://127.0.0.1:$PORT/bench.html" ||
  (cd "$B" && python3 -m http.server "$PORT" --bind 127.0.0.1 >/dev/null 2>&1 &)
sleep 1
rm -rf "$B/profile_run"
Q="impl=$1"
[ -n "$2" ] && Q="$Q&only=$2"
"$C" --headless=new --disable-gpu --no-first-run --user-data-dir="$B/profile_run" \
  --enable-logging=stderr --v=0 "http://127.0.0.1:$PORT/bench.html?$Q" \
  2> "$B/log_run.txt" &
PID=$!
for _ in $(seq 1 300); do
  sleep 1
  grep -q "BENCH_DONE\|BENCH_ERROR" "$B/log_run.txt" && break
done
kill $PID 2>/dev/null || true
wait $PID 2>/dev/null || true
grep -oE "BENCH[ _][^\"]*" "$B/log_run.txt" | sed 's/", source.*//' | grep -v BENCH_DONE
