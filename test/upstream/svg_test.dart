// Port of jsPDF test/specs/svg.spec.js.
//
// Upstream `addSvgAsImage` rasterizes the SVG with canvg into a JPEG image
// (and the spec is an `xit` because the raster "gives different results in
// all browsers"). The Dart port intentionally renders the SVG as vector
// content through the svg2pdf port, so `addSvgAsImage.pdf` cannot match byte
// for byte: the test below checks the structure/behavior instead.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

void main() {
  group('Module: svg', () {
    test('addSvgAsImage loads canvg asynchronously', () {
      final JsPdf doc = JsPdf(
        const JsPdfOptions(
          unit: 'px',
          format: <double>[900, 500],
          orientation: 'l',
          floatPrecision: 2,
        ),
      );
      final String svg = loadBinaryResource('reference/piechart.svg');
      doc.addSvgAsImage(svg, 0, 0, 815, 481);
      final String pdf = doc.output() as String;

      // Same page as the upstream reference (px without the px_scaling
      // hotfix: 1 px = 96/72 pt).
      final String reference =
          loadBinaryResource('reference/addSvgAsImage.pdf');
      final String mediaBox =
          RegExp(r'/MediaBox \[[^\]]*\]').firstMatch(reference)!.group(0)!;
      expect(pdf, contains(mediaBox));
      expect(doc.getNumberOfPages(), 1);

      // Vector output instead of the canvg JPEG: no image XObject, but the
      // two pie slices are filled paths with their SVG colors.
      expect(pdf, isNot(contains('/Subtype /Image')));
      final RegExpMatch content = RegExp(
        r'4 0 obj\n<<\n/Length \d+\n>>\nstream\n([\s\S]*?)\nendstream',
      ).firstMatch(pdf)!;
      final String stream = content.group(1)!;
      // #5cbae6 and #b6d957 (floatPrecision: 2).
      expect(stream, contains('0.36 0.73 0.9 rg'));
      expect(stream, contains('0.71 0.85 0.34 rg'));
      expect(RegExp(r' c\n').allMatches(stream).length, greaterThan(2));
      expect(RegExp(r'\nf\n|\nf\*\n').hasMatch(stream), isTrue);
    });
  });
}
