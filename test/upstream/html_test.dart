// Port of jsPDF test/specs/html.spec.js.
//
// Upstream runs this spec only in Chrome: `doc.html()` lays the markup out in
// the browser DOM and paints it with html2canvas into `doc.context2d`, so the
// reference PDFs (html-*.pdf) encode Chrome layout and text metrics. On the
// Dart VM there is no DOM and `html()` falls back to the textual renderer.
// What does not depend on the DOM is ported (options, margins, the
// html2canvas option merge, callbacks, repeated rendering); comparisons whose
// content comes from the DOM layout are skipped with the precise reason.
// VM version (textual renderer); in the browser html() renders with the
// html2canvas port: see test/browser/upstream/html_browser_test.dart.
@TestOn('vm')
library;

import 'dart:async';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

const String _lorem = '<div>'
    'Lorem ipsum dolor sit amet consectetur adipisicing elit. Eveniet '
    'reprehenderit nihil natus magnam doloremque voluptate ab, laborum '
    'officiis corrupti eius voluptatibus quisquam illum esse corporis quod '
    'fugit quibusdam minima provident.'
    '</div>';

const String _redBox =
    "<div style='background: red; width: 10px; height: 10px;'></div>";

const String _domReason = 'needs a browser DOM: the reference is the '
    'html2canvas (Chrome) rendering into context2d';

/// JS `render(markup, opts)`: renders into a new `jsPDF({floatPrecision: 2})`
/// and resolves with the document passed to `callback`.
Future<JsPdf> _render(String markup, {double? width, double? windowWidth}) {
  final Completer<JsPdf> done = Completer<JsPdf>();
  final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
  doc.html(
    markup,
    HtmlToPdfOptions(
      width: width,
      windowWidth: windowWidth,
      callback: (dynamic pdf) => done.complete(pdf as JsPdf),
    ),
  );
  return done.future;
}

void main() {
  group('Module: html', () {
    // Reference html-basic.pdf: skipped comparison ($_domReason).
    test('html loads html2canvas asynchronously', () async {
      final JsPdf doc = await _render('<h1>Basic HTML</h1>');

      expect(doc.getNumberOfPages(), 1);
      expect(doc.output() as String, contains('(Basic HTML) Tj'));
    });

    // References html-width-*-windowWidth-*.pdf: skipped comparison
    // ($_domReason). The scale handed to html2canvas is width / windowWidth.
    test('respects width and windowWidth options', () async {
      const List<List<double>> cases = <List<double>>[
        <double>[210, 250],
        <double>[210, 500],
        <double>[210, 1000],
        <double>[100, 500],
        <double>[300, 500],
      ];
      for (final List<double> c in cases) {
        final JsPdf doc = await _render(_lorem, width: c[0], windowWidth: c[1]);
        expect(doc.output() as String, contains('Lorem'));
        final HtmlWorker worker = doc.htmlWorker(
          HtmlToPdfOptions(width: c[0], windowWidth: c[1]),
        );
        expect(worker.html2canvasOptions().scale, c[0] / c[1]);
      }
    });

    // Reference html-width-300-windowWidth-500-scale-2.pdf: skipped
    // comparison ($_domReason).
    test('width should not overwrite user-provided html2canvas.scale option',
        () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      final HtmlWorker worker = doc.htmlWorker(
        const HtmlToPdfOptions(
          width: 300,
          windowWidth: 500,
          html2canvas: Html2CanvasOptions(scale: 2),
        ),
      );
      expect(worker.html2canvasOptions().scale, 2);
    });

    // Reference html-width-default-windowWidth-default.pdf: skipped
    // comparison ($_domReason).
    test(
        'width and windowWidth should only have an effect if both are supplied',
        () async {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      expect(
        doc
            .htmlWorker(const HtmlToPdfOptions(width: 300))
            .html2canvasOptions()
            .scale,
        1,
      );
      expect(
        doc
            .htmlWorker(const HtmlToPdfOptions(windowWidth: 500))
            .html2canvasOptions()
            .scale,
        1,
      );
      // Rendering: windowWidth alone changes nothing. Unlike html2canvas, the
      // VM textual renderer intentionally uses `width` alone as the text
      // width (the caller's request): 300 mm is wider than the page, so
      // that document has fewer, longer lines.
      final JsPdf docDefault = await _render(_lorem);
      final JsPdf docWidthOnly = await _render(_lorem, width: 300);
      final JsPdf docWindowWidthOnly = await _render(_lorem, windowWidth: 500);
      expect(
        resetFile(docWindowWidthOnly.output() as String),
        resetFile(docDefault.output() as String),
      );
      int lines(JsPdf doc) =>
          RegExp(r' Tj').allMatches(doc.output() as String).length;
      expect(lines(docWidthOnly), lessThan(lines(docDefault)));
    });

    test(
      'renders font-faces',
      () {},
      skip: 'xit upstream; also $_domReason (html-font-faces.pdf)',
    );

    // Reference html-margin.pdf: skipped comparison ($_domReason).
    test('html margin insets properly', () async {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(floatPrecision: 2, unit: 'pt'));
      doc.line(30, 10, 100, 10);
      doc.line(30, 10, 30, 100);
      JsPdf? called;
      final HtmlToPdfOptions options = HtmlToPdfOptions(
        callback: (dynamic pdf) => called = pdf as JsPdf,
        margin: const <double>[10, 30],
      );
      await doc.html(_redBox, options);
      expect(identical(called, doc), isTrue);

      // html.js setMargin: [v, h] -> [v, h, v, h]; inner page size.
      final HtmlWorker worker = doc.htmlWorker(options)
        ..setPageSize(
          pageWidth: doc.getPageWidth(),
          pageHeight: doc.getPageHeight(),
          k: doc.scaleFactor,
        );
      expect(worker.state.options.margin, <double>[10, 30, 10, 30]);
      final PageSize pageSize = worker.state.pageSize!;
      expect(pageSize.inner.width, closeTo(595.28 - 60, 1e-9));
      expect(pageSize.inner.height, closeTo(841.89 - 20, 1e-9));
      expect(pageSize.inner.pxWidth, ((595.28 - 60) / 72 * 96).floorToDouble());
      expect(doc.getNumberOfPages(), 1);
    });

    test(
      'html margin on page break',
      () {},
      skip: 'the page breaks come from the html2canvas layout of a 200px '
          'tall div; $_domReason (html-margin-page-break.pdf)',
    );

    test(
      'page break with image',
      () {},
      skip: 'the page breaks come from the html2canvas layout of a 200px '
          'tall <img>; $_domReason (html-margin-page-break-image.pdf)',
    );

    test(
      'html x, y offsets properly',
      () {},
      skip: 'the only content is a background-colored div painted by '
          'html2canvas; $_domReason (html-x-y.pdf)',
    );

    // Reference html-multiple.pdf: skipped comparison ($_domReason).
    test('is able to render html multiple times', () async {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(floatPrecision: 2, unit: 'pt'));
      expect(
        await doc.html(_redBox, const HtmlToPdfOptions(x: 30, y: 10)),
        same(doc),
      );
      expect(
        await doc.html(_redBox, const HtmlToPdfOptions(x: 50, y: 10)),
        same(doc),
      );
      expect(
        await doc.html(_redBox, const HtmlToPdfOptions(x: 10, y: 10)),
        same(doc),
      );
      expect(doc.getNumberOfPages(), 1);
      expect(() => doc.output(), returnsNormally);
    });

    test(
      'html x, y + margin offsets properly',
      () {},
      skip: 'the only content is a background-colored div painted by '
          'html2canvas; $_domReason (html-margin-x-y.pdf)',
    );

    // Reference html-margin-x-y-text.pdf: skipped comparison ($_domReason).
    // The content origin is (x + margin.left, y + margin.top) = (30, 10),
    // where the two guide lines meet.
    test('html x, y + margin offsets properly', () async {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(floatPrecision: 2, unit: 'pt'));
      doc.line(30, 10, 100, 10);
      doc.line(30, 10, 30, 100);
      final Completer<void> done = Completer<void>();
      doc.html(
        '<span>Lorem Ipsum</span>',
        HtmlToPdfOptions(
          callback: (dynamic _) => done.complete(),
          x: 10,
          y: 3,
          margin: const <double>[7, 20],
        ),
      );
      await done.future;
      final String pdf = doc.output() as String;
      final RegExpMatch td =
          RegExp(r'(\S+) (\S+) Td\n\(Lorem Ipsum\) Tj').firstMatch(pdf)!;
      expect(double.parse(td.group(1)!), 30);
      // The textual renderer starts the first line at the top inset
      // (841.89 - 10 in PDF space).
      expect(double.parse(td.group(2)!), closeTo(841.89 - 10, 1e-9));
    });

    test(
      "page break with autoPaging: 'text'",
      () {},
      skip: 'the line breaks and the 5 pages come from the html2canvas '
          'layout (Chrome text metrics); $_domReason '
          '(html-margin-page-break-text.pdf)',
    );

    test(
      "page break with autoPaging: 'slice'",
      () {},
      skip: 'the line breaks and the 5 pages come from the html2canvas '
          'layout (Chrome text metrics); $_domReason '
          '(html-margin-page-break-slice.pdf)',
    );
  });
}
