// Port of jsPDF test/specs/html.spec.js as it runs upstream: in Chrome, with
// a real DOM. `doc.html()` clones the markup into an off-screen container
// and paints it with the html2canvas port into `doc.context2d`; the output
// is compared with jsPDF's reference PDFs.
//
// The VM adaptation of this spec (textual renderer) is
// test/upstream/html_test.dart.
//
// The cases without text are compared byte for byte. The reference PDFs
// with text were produced by an older html2canvas (1.0.0-rc, before the
// 1.4 text pipeline) on macOS Chrome, and the port follows html2canvas
// 1.4.1, so their text differs legitimately in three ways:
//
// * word segmentation: html2canvas 1.4 splits words and separators
//   (`Intl.Segmenter`/`breakWords`), so runs are `(Lorem) Tj`, not
//   `(Lorem ) Tj`;
// * baseline: 1.4 paints at `bounds.top + baseline` with `alphabetic`
//   (the reference used `bottom`), a few hundredths of the font size apart;
// * after each text node 1.4 resets `lineJoin = 'miter'` (`0 j`).
//
// In addition jsPDF floors the font size (`floor(px * scaleFactor)`, so
// 16px in mm documents is 45 instead of 45.35) while the port keeps the
// exact size that the DOM layout used.
//
// Those cases are compared structurally with the reference ([_compareText]):
// same pages, same painting operators (paths, clips, fills, q/Q), the same
// text runs in the same order with the same font, page and position (within
// 5% of the font size), plus what each upstream test is about (scale, the
// width/windowWidth rule, offsets, page breaks). The comparison with the
// reference positions needs the reference fonts (macOS Chrome default
// serif); on other platforms only the platform-independent checks run.
@TestOn('browser')
library;

import 'dart:async';
import 'dart:html' as html;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import '../../upstream/compare.dart';

const String _lorem = '<div>'
    'Lorem ipsum dolor sit amet consectetur adipisicing elit. Eveniet '
    'reprehenderit nihil natus magnam doloremque voluptate ab, laborum '
    'officiis corrupti eius voluptatibus quisquam illum esse corporis quod '
    'fugit quibusdam minima provident.'
    '</div>';

const String _redBox =
    "<div style='background: red; width: 10px; height: 10px;'></div>";

/// Points per mm (default jsPDF unit).
const double _kMm = 72 / 25.4;

/// Whether the browser lays text out with the fonts of the reference PDFs
/// (generated with macOS Chrome, default serif font Times).
final bool _referenceFonts =
    (html.window.navigator.platform ?? '').startsWith('Mac');

/// JS `render(markup, opts)`: renders into a new `jsPDF({floatPrecision: 2})`
/// and resolves with the document passed to `callback`.
Future<JsPdf> _render(
  String markup, {
  double? width,
  double? windowWidth,
  Html2CanvasOptions? html2canvas,
}) {
  final Completer<JsPdf> done = Completer<JsPdf>();
  final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
  doc.html(
    markup,
    HtmlToPdfOptions(
      width: width,
      windowWidth: windowWidth,
      html2canvas: html2canvas,
      callback: (dynamic pdf) => done.complete(pdf as JsPdf),
    ),
  );
  return done.future;
}

/// `new Promise(resolve => doc.html(markup, {...opts, callback: resolve}))`.
Future<void> _html(JsPdf doc, String markup,
    {double x = 0,
    double y = 0,
    List<double> margin = const <double>[0, 0, 0, 0],
    dynamic autoPaging = true}) {
  final Completer<void> done = Completer<void>();
  doc.html(
    markup,
    HtmlToPdfOptions(
      x: x,
      y: y,
      margin: margin,
      autoPaging: autoPaging,
      callback: (dynamic _) => done.complete(),
    ),
  );
  return done.future;
}

void _frameAllPages(JsPdf doc) {
  final int numberOfPages = doc.getNumberOfPages();
  final double pageWidth = doc.getPageWidth();
  final double pageHeight = doc.getPageHeight();
  for (int i = 1; i <= numberOfPages; i++) {
    doc.setPage(i);
    doc.rect(30, 10, pageWidth - 60, pageHeight - 20);
  }
}

/// A `BT /F Tf ... x y Td (text) Tj ET` block.
class _Run {
  final int page;
  final String font;
  final double size;
  final double x;
  final double y;
  final String text;

  _Run(this.page, this.font, this.size, this.x, this.y, this.text);

  @override
  String toString() => 'p$page $font $size ($x, $y) "$text"';
}

/// Content streams of the PDF (pages first, in order).
List<String> _streams(String pdf) => RegExp(r'stream\n([\s\S]*?)endstream')
    .allMatches(pdf)
    .map((RegExpMatch m) => m.group(1)!)
    .toList();

final RegExp _textBlock = RegExp(r'BT\n[\s\S]*?ET\n');

List<_Run> _runs(String pdf) {
  final List<_Run> runs = <_Run>[];
  final List<String> streams = _streams(pdf);
  final RegExp run =
      RegExp(r'/(F\d+) (\S+) Tf\n[\s\S]*?(\S+) (\S+) Td\n\((.*)\) Tj');
  for (int i = 0; i < streams.length; i++) {
    for (final RegExpMatch b in _textBlock.allMatches(streams[i])) {
      final RegExpMatch m = run.firstMatch(b.group(0)!)!;
      runs.add(_Run(i + 1, m.group(1)!, double.parse(m.group(2)!),
          double.parse(m.group(3)!), double.parse(m.group(4)!), m.group(5)!));
    }
  }
  return runs;
}

/// Painting operators (paths, clips, fills, strokes, q/Q) outside the text
/// blocks, per stream.
List<List<String>> _paintOps(String pdf) => _streams(pdf)
    .map((String s) => s
        .replaceAll(_textBlock, '')
        .split('\n')
        .where((String l) =>
            RegExp(r' (m|l|c|re|cm)$').hasMatch(l) ||
            const <String>{'f', 'f*', 'S', 'W', 'W*', 'n', 'h', 'q', 'Q'}
                .contains(l))
        .toList())
    .toList();

int _pages(String pdf) => RegExp(r'/Type /Page\n').allMatches(pdf).length;

/// Structural comparison with `reference/<file>` (see the header).
void _compareText(JsPdf doc, String file) {
  final String actual = doc.output() as String;
  final String expected = loadBinaryResource('reference/$file');
  expect(_pages(actual), _pages(expected), reason: '$file: pages');
  if (!_referenceFonts) return;
  expect(_paintOps(actual), _paintOps(expected), reason: '$file: painting');
  final List<_Run> a = _runs(actual);
  final List<_Run> e = _runs(expected);
  expect(a.length, e.length, reason: '$file: text runs');
  for (int i = 0; i < e.length; i++) {
    final String reason = '$file: run $i ${a[i]} vs ${e[i]}';
    expect(a[i].text, e[i].text.trim(), reason: reason);
    expect(a[i].page, e[i].page, reason: reason);
    expect(a[i].font, e[i].font, reason: reason);
    // jsPDF floors the size before scaling it.
    expect(a[i].size - e[i].size, inInclusiveRange(0, 1), reason: reason);
    expect(a[i].x, closeTo(e[i].x, 0.05 * a[i].size), reason: reason);
    expect(a[i].y, closeTo(e[i].y, 0.05 * a[i].size), reason: reason);
  }
}

void main() {
  group('Module: html', () {
    // Reference html-basic.pdf (structural, see the header).
    test('html loads html2canvas asynchronously', () async {
      final JsPdf doc = await _render('<h1>Basic HTML</h1>');

      _compareText(doc, 'html-basic.pdf');
      final List<_Run> runs = _runs(doc.output() as String);
      expect(runs.map((_Run r) => r.text), <String>['Basic', 'HTML']);
      // h1: bold 32px (2em) serif -> Times-Bold (F10); 32px -> 32 mm
      // (scale 1).
      expect(runs.map((_Run r) => r.font).toSet(), <String>{'F10'});
      for (final _Run r in runs) {
        expect(r.size, closeTo(32 * _kMm, 1e-9));
        // The container is as wide as the (detached) source: 0px, so every
        // word wraps at x = 0.
        expect(r.x, 0);
      }
      expect(runs[1].y, lessThan(runs[0].y));
    });

    // References html-width-*-windowWidth-*.pdf (structural).
    test('respects width and windowWidth options', () async {
      final JsPdf doc210$250 =
          await _render(_lorem, width: 210, windowWidth: 250);
      _compareText(doc210$250, 'html-width-210-windowWidth-250.pdf');

      final JsPdf doc210$500 =
          await _render(_lorem, width: 210, windowWidth: 500);
      _compareText(doc210$500, 'html-width-210-windowWidth-500.pdf');

      final JsPdf doc210$1000 =
          await _render(_lorem, width: 210, windowWidth: 1000);
      _compareText(doc210$1000, 'html-width-210-windowWidth-1000.pdf');

      final JsPdf doc100$500 =
          await _render(_lorem, width: 100, windowWidth: 500);
      _compareText(doc100$500, 'html-width-100-windowWidth-500.pdf');

      final JsPdf doc300$500 =
          await _render(_lorem, width: 300, windowWidth: 500);
      _compareText(doc300$500, 'html-width-300-windowWidth-500.pdf');

      // The html2canvas scale is width / windowWidth: a 16px font is
      // 16 * scale mm, and the windowWidth-wide layout fits in `width` mm.
      void expectScale(JsPdf doc, double width, double windowWidth) {
        for (final _Run r in _runs(doc.output() as String)) {
          expect(r.size, closeTo(16 * width / windowWidth * _kMm, 1e-9));
          expect(r.x, lessThan(width * _kMm));
        }
      }

      expectScale(doc210$250, 210, 250);
      expectScale(doc210$500, 210, 500);
      expectScale(doc210$1000, 210, 1000);
      expectScale(doc100$500, 100, 500);
      expectScale(doc300$500, 300, 500);

      // A wider window gives fewer lines.
      int lines(JsPdf doc) =>
          _runs(doc.output() as String).map((_Run r) => r.y).toSet().length;
      expect(lines(doc210$250), greaterThan(lines(doc210$500)));
      expect(lines(doc210$500), greaterThan(lines(doc210$1000)));

      // Same windowWidth: the same layout, scaled by width.
      final List<_Run> r100 = _runs(doc100$500.output() as String);
      final List<_Run> r210 = _runs(doc210$500.output() as String);
      final List<_Run> r300 = _runs(doc300$500.output() as String);
      expect(r210.length, r100.length);
      expect(r300.length, r100.length);
      final double top = doc100$500.getPageHeight() * _kMm;
      for (int i = 0; i < r100.length; i++) {
        expect(r210[i].text, r100[i].text);
        expect(r300[i].text, r100[i].text);
        expect(r210[i].x, closeTo(r100[i].x * 2.1, 0.03));
        expect(r300[i].x, closeTo(r100[i].x * 3, 0.03));
        expect(top - r300[i].y, closeTo((top - r100[i].y) * 3, 0.03));
      }
    });

    // Reference html-width-300-windowWidth-500-scale-2.pdf (structural).
    test('width should not overwrite user-provided html2canvas.scale option',
        () async {
      final JsPdf doc = await _render(
        _lorem,
        width: 300,
        windowWidth: 500,
        html2canvas: const Html2CanvasOptions(scale: 2),
      );
      _compareText(doc, 'html-width-300-windowWidth-500-scale-2.pdf');

      // Scale 2, not 300 / 500, with the 500px wide layout.
      final List<_Run> runs = _runs(doc.output() as String);
      final List<_Run> scaled = _runs(
          (await _render(_lorem, width: 300, windowWidth: 500)).output()
              as String);
      expect(runs.length, scaled.length);
      for (int i = 0; i < runs.length; i++) {
        expect(runs[i].size, closeTo(16 * 2 * _kMm, 1e-9));
        expect(runs[i].text, scaled[i].text);
        expect(runs[i].x, closeTo(scaled[i].x / 0.6 * 2, 0.05));
      }
    });

    // Reference html-width-default-windowWidth-default.pdf (structural).
    test(
        'width and windowWidth should only have an effect if both are supplied',
        () async {
      final JsPdf docWidthOnly = await _render(_lorem, width: 300);
      _compareText(docWidthOnly, 'html-width-default-windowWidth-default.pdf');

      final JsPdf docWindowWidthOnly = await _render(_lorem, windowWidth: 500);
      _compareText(
          docWindowWidthOnly, 'html-width-default-windowWidth-default.pdf');

      // Both render exactly like the defaults (scale 1, source width).
      final String defaults =
          resetFile((await _render(_lorem)).output() as String);
      expect(resetFile(docWidthOnly.output() as String), defaults);
      expect(resetFile(docWindowWidthOnly.output() as String), defaults);
      for (final _Run r in _runs(docWidthOnly.output() as String)) {
        expect(r.size, closeTo(16 * _kMm, 1e-9));
      }
    });

    test('renders font-faces', () {},
        skip: 'xit upstream (html-font-faces.pdf)');

    test('html margin insets properly', () async {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(floatPrecision: 2, unit: 'pt'));
      doc.line(30, 10, 100, 10);
      doc.line(30, 10, 30, 100);
      await _html(doc, _redBox, margin: const <double>[10, 30]);
      comparePdf(doc.output() as String, 'html-margin.pdf', 'html');
    });

    test('html margin on page break', () async {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          floatPrecision: 2, unit: 'pt', format: <double>[100, 100]));
      await _html(doc,
          "<div style='background: red; width: 10px; height: 200px;'></div>",
          margin: const <double>[10, 30, 10, 30]);
      _frameAllPages(doc);
      doc.line(0, 50, 100, 50);
      comparePdf(doc.output() as String, 'html-margin-page-break.pdf', 'html');
    });

    test('page break with image', () async {
      // Current Chrome's UA stylesheet gives replaced elements
      // `overflow: clip`, so html2canvas 1.4 adds an overflow clip effect
      // around the <img> (an extra `q <path> W n ... Q`). The reference was
      // produced when <img> had `overflow: visible`; restore that to compare
      // byte for byte.
      final html.StyleElement uaStyle = html.StyleElement()
        ..text = 'img { overflow: visible; }';
      html.document.head!.append(uaStyle);
      addTearDown(uaStyle.remove);

      final JsPdf doc = JsPdf(const JsPdfOptions(
          floatPrecision: 2,
          unit: 'pt',
          format: <double>[100, 100],
          lineWidth: 1));
      await _html(doc,
          '<img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==" width="10" height="200">',
          margin: const <double>[10, 30, 10, 30]);
      _frameAllPages(doc);
      doc.line(0, 50, 100, 50);
      comparePdf(
          doc.output() as String, 'html-margin-page-break-image.pdf', 'html');
    });

    test('html x, y offsets properly', () async {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(floatPrecision: 2, unit: 'pt'));
      doc.line(30, 10, 100, 10);
      doc.line(30, 10, 30, 100);
      await _html(doc, _redBox, x: 30, y: 10);
      comparePdf(doc.output() as String, 'html-x-y.pdf', 'html');
    });

    test('is able to render html multiple times', () async {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(floatPrecision: 2, unit: 'pt'));
      await doc.html(_redBox, const HtmlToPdfOptions(x: 30, y: 10));
      await doc.html(_redBox, const HtmlToPdfOptions(x: 50, y: 10));
      await doc.html(_redBox, const HtmlToPdfOptions(x: 10, y: 10));
      comparePdf(doc.output() as String, 'html-multiple.pdf', 'html');
    });

    test('html x, y + margin offsets properly', () async {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(floatPrecision: 2, unit: 'pt'));
      doc.line(30, 10, 100, 10);
      doc.line(30, 10, 30, 100);
      await _html(doc, _redBox, x: 10, y: 3, margin: const <double>[7, 20]);
      comparePdf(doc.output() as String, 'html-margin-x-y.pdf', 'html');
    });

    // Reference html-margin-x-y-text.pdf (structural).
    test('html x, y + margin offsets properly', () async {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(floatPrecision: 2, unit: 'pt'));
      doc.line(30, 10, 100, 10);
      doc.line(30, 10, 30, 100);
      await _html(doc, '<span>Lorem Ipsum</span>',
          x: 10, y: 3, margin: const <double>[7, 20]);
      _compareText(doc, 'html-margin-x-y-text.pdf');

      // The content origin is (x + margin.left, y + margin.top) = (30, 10),
      // where the guide lines meet: the first baseline is within the first
      // 16px line below it.
      final List<_Run> runs = _runs(doc.output() as String);
      expect(runs.map((_Run r) => r.text), <String>['Lorem', 'Ipsum']);
      expect(runs.first.x, 30);
      final double baseline = doc.getPageHeight() - runs.first.y;
      expect(baseline, greaterThan(10 + 16 * 0.5));
      expect(baseline, lessThan(10 + 16 * 1.25));
    });

    final String text =
        List<String>.generate(200, (int i) => 'ABC$i').join(' ');

    /// Text runs grouped by page.
    Map<int, List<_Run>> runsByPage(JsPdf doc) {
      final Map<int, List<_Run>> byPage = <int, List<_Run>>{};
      for (final _Run r in _runs(doc.output() as String)) {
        (byPage[r.page] ??= <_Run>[]).add(r);
      }
      return byPage;
    }

    // Reference html-margin-page-break-text.pdf (structural).
    test("page break with autoPaging: 'text'", () async {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(floatPrecision: 2, unit: 'pt'));
      await _html(doc, '<span>$text</span>',
          margin: const <double>[10, 30, 10, 30], autoPaging: 'text');
      _frameAllPages(doc);
      _compareText(doc, 'html-margin-page-break-text.pdf');

      // 'text': lines are never cut; each line is painted once, on one
      // page, completely inside the margins.
      expect(doc.getNumberOfPages(), greaterThan(1));
      final List<_Run> runs = _runs(doc.output() as String);
      expect(runs.map((_Run r) => r.text),
          List<String>.generate(200, (int i) => 'ABC$i'));
      final double height = doc.getPageHeight();
      for (final _Run r in runs) {
        expect(r.x, 30);
        expect(height - r.y, greaterThan(10 + 16 * 0.5));
        expect(height - r.y, lessThan(height - 10));
      }
      expect(runsByPage(doc).length, doc.getNumberOfPages());
    });

    // Reference html-margin-page-break-slice.pdf (structural).
    test("page break with autoPaging: 'slice'", () async {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(floatPrecision: 2, unit: 'pt'));
      await _html(doc, '<span>$text</span>',
          margin: const <double>[10, 30, 10, 30], autoPaging: 'slice');
      _frameAllPages(doc);
      _compareText(doc, 'html-margin-page-break-slice.pdf');

      // 'slice': the canvas is cut at the page breaks; a line crossing a
      // break is painted on both pages (clipped to the margins), so the
      // runs are the 200 words in order with only such duplicates.
      expect(doc.getNumberOfPages(), greaterThan(1));
      final Map<int, List<_Run>> byPage = runsByPage(doc);
      expect(byPage.length, doc.getNumberOfPages());
      final List<String> words = <String>[];
      for (int p = 1; p <= byPage.length; p++) {
        final List<_Run> runs = byPage[p]!;
        if (words.isNotEmpty && words.last == runs.first.text) {
          words.removeLast();
        }
        words.addAll(runs.map((_Run r) => r.text));
      }
      expect(words, List<String>.generate(200, (int i) => 'ABC$i'));
    });
  });
}
