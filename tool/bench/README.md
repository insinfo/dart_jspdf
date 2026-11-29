# Browser benchmark

Runs the same tasks with this package (compiled with dart2js) and with jsPDF
in headless Chrome, and prints the median time of each task (after warm-up)
plus, for Dart, a hash of the output without the creation date and file ID.
The results are in the main README, section "Performance".

1. `tool/bench/run.sh setup` creates `build/bench` (or `$BENCH_DIR`) with
   the page, the font, the SVG and the generated images.
2. Copy the jsPDF builds into that folder: `jspdf.umd.min.js` from the
   jsPDF `dist/` folder (npm `jspdf`) and `svg2pdf.umd.min.js` from
   svg2pdf.js 2.2.3 (npm `svg2pdf.js`).
3. `tool/bench/run.sh js` and `tool/bench/run.sh dart` run every task;
   add a task name (`text`, `textCompressed`, `shapes`, `ttf`, `png`,
   `jpeg`, `svg`) to run only that one. `DART2JS_OPT=-O4` changes the
   dart2js optimization level; `CHROME` sets the Chrome executable.

`profile.dart` records a CPU profile of one Dart task through the Chrome
DevTools protocol and prints the self time (and, with `INCL=1`, the
inclusive time) per function:
`NOMINIFY=1 tool/bench/run.sh dart <task>` (to build readable names), then
`dart run tool/bench/profile.dart <task>`.
