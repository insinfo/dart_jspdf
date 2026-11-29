// Port of jsPDF test/specs/context2d.spec.js.
library;

import 'dart:math' as math;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';
import 'context2d_drawimage_data.dart';

JsPdf _doc({
  String unit = 'pt',
  Object format = 'a4',
  int? floatPrecision,
}) =>
    JsPdf(JsPdfOptions(
      orientation: 'p',
      unit: unit,
      format: format,
      floatPrecision: floatPrecision ?? 16,
    ));

String _mediaBox(String pdf) =>
    RegExp(r'/MediaBox \[[^\]]*\]').firstMatch(pdf)![0]!;

/// Fill colours of [pdf] as `r g b` rounded to 2 decimals (`v g` gray
/// fills count as `v v v`).
Set<String> _fillColors(String pdf) {
  String f(String v) => double.parse(v).toStringAsFixed(2);
  return <String>{
    for (final RegExpMatch m
        in RegExp(r'(?:^|\s)([\d.]+) ([\d.]+) ([\d.]+) rg').allMatches(pdf))
      '${f(m[1]!)} ${f(m[2]!)} ${f(m[3]!)}',
    for (final RegExpMatch m
        in RegExp(r'(?:^|\s)([\d.]+) g(?=\s)').allMatches(pdf))
      '${f(m[1]!)} ${f(m[1]!)} ${f(m[1]!)}',
  };
}

/// Text strings shown with `Tj` in [pdf].
Set<String> _texts(String pdf) => RegExp(r'\(((?:\\.|[^\\)])*)\) Tj')
    .allMatches(pdf)
    .map((RegExpMatch m) => m[1]!)
    .toSet();

void main() {
  group('Context2D: standard tests', () {
    // Both specs run only in the browser upstream (`!isNode`) and render an
    // SVG with Canvg, a JavaScript SVG-to-canvas library.
    // Canvg is a separate JavaScript library (not part of jsPDF) that
    // draws the SVG through the canvas API. The port renders SVG with its
    // svg2pdf port instead (vector output with its own operators), so the
    // same SVG is drawn on the same page and the test checks that every
    // fill colour and every text string of the reference is drawn.
    void directSvg(String svgFile, String pdfFile) {
      final String svg = loadBinaryResource('reference/$svgFile');
      final JsPdf doc = _doc(format: 'c1', floatPrecision: 3);
      final Context2D ctx = doc.context2d;
      ctx.fillStyle = '#ffffff';
      ctx.fillRect(0, 0, 1000, 700);
      doc.svgSync(svg, const Svg2pdfOptions(width: 1000, height: 500));
      final String expected = loadBinaryResource('reference/$pdfFile');
      final String actual = doc.output() as String;
      expect(actual, contains(_mediaBox(expected)), reason: 'page size');
      expect(_fillColors(actual), containsAll(_fillColors(expected)));
      expect(_texts(actual), containsAll(_texts(expected)));
    }

    test('bar_graph_with_text_and_lines - direct svg', () {
      directSvg('bar_graph_with_text_and_lines.svg',
          'bar_graph_with_text_and_lines.pdf');
    });

    test('piechart - direct svg', () {
      directSvg('piechart.svg', 'piechart.pdf');
    });

    test('context2d: paths', () {
      final JsPdf doc = _doc(format: 'letter', floatPrecision: 2);
      final Context2D context = doc.context2d;

      context.arc(150, 150, 50, 0, math.pi, false);
      context.lineTo(300, 300);
      context.stroke();

      context.fillStyle = 'red';
      context.fillRect(545, 205, 50, 40);

      comparePdf(doc.output() as String, 'paths.pdf', 'context2d');
    });

    test('context2d: fonts', () {
      final JsPdf doc = _doc(floatPrecision: 2);

      final Context2D ctx = doc.context2d;
      double y = 0;
      const double pad = 10;
      const double textHeight = 20;

      ctx.font = '10pt times';
      ctx.fillText('10pt times', 20, y + textHeight);
      y += textHeight + pad;

      ctx.font = '10pt courier';
      ctx.fillText('10pt courier', 20, y + textHeight);
      y += textHeight + pad;

      ctx.font = 'bold 10pt courier';
      ctx.fillText('bold 10pt courier', 20, y + textHeight);
      y += textHeight + pad;

      ctx.font = 'italic 10pt courier';
      ctx.fillText('10pt courier italic', 20, y + textHeight);
      y += textHeight + pad;

      ctx.font = 'italic bold 10pt courier';
      ctx.fillText('italic bold 10pt courier', 20, y + textHeight);
      y += textHeight + pad;

      ctx.font = 'bold 50pt courier';
      ctx.fillText('bold 50pt courier', 20, y + 50);
      y += 50 + pad;

      ctx.font = 'bold 50pt courier';
      ctx.strokeText('bold 50pt courier', 20, y + 50);
      y += 50 + pad;

      ctx.font = 'bold 20pt courier';
      ctx.strokeText('bold 20pt courier', 20, y + 20);
      y += 20 + pad;

      ctx.font = 'bold 20pt courier';
      ctx.fillText('bold 20pt courier', 20, y + 20);
      y += 20 + pad;

      ctx.font = 'bold 20pt arial';
      ctx.fillText('bold 20pt arial', 20, y + 20);
      y += 20 + pad;

      comparePdf(doc.output() as String, 'fonts.pdf', 'context2d');
    });

    test('context2d: custom fonts', () {
      final String ptSans = loadBinaryResource('reference/PTSans.ttf');

      final JsPdf doc = _doc(floatPrecision: 2);
      doc.addFileToVFS('PTSans.ttf', ptSans);
      doc.addFont('PTSans.ttf', 'PTSans', fontStyle: 'normal');

      final Context2D ctx = doc.context2d;
      ctx.font = 'normal 16pt PTSans';
      ctx.fillText('А ну чики брики и в дамки!', 20, 20);

      comparePdf(
          doc.output() as String, 'context2d-custom-fonts.pdf', 'context2d');
    });

    test('context2d: custom fonts name regex', () {
      final String faSolid = loadBinaryResource('reference/fa-solid-900.ttf');

      final JsPdf doc = _doc(floatPrecision: 2);
      doc.addFileToVFS('fa-solid-900.ttf', faSolid);
      doc.addFont('fa-solid-900.ttf', 'Font Awesome 6 Free Solid',
          fontStyle: 'normal');

      final Context2D ctx = doc.context2d;
      ctx.font = 'normal 16pt "Font Awesome 6 Free Solid"';

      expect(doc.getFont().fontName, 'Font Awesome 6 Free Solid');
    });

    test('context2d: css color names', () {
      final JsPdf doc = _doc(floatPrecision: 2);
      final Context2D ctx = doc.context2d;

      double y = 0;
      const double pad = 10;
      const double textHeight = 20;
      ctx.font = '20pt times';

      ctx.save();
      y += textHeight + pad;

      ctx.fillStyle = 'red';
      ctx.fillText('Red', 20, y + textHeight);
      y += textHeight + pad;

      ctx.fillStyle = 'green';
      ctx.fillText('Green', 20, y + textHeight);
      y += textHeight + pad;

      ctx.strokeStyle = 'blue';
      ctx.strokeText('Blue', 20, y + textHeight);
      y += textHeight + pad;
      ctx.restore();

      comparePdf(doc.output() as String, 'csscolornames.pdf', 'context2d');
    });

    test('context2d: drawImage', () {
      const String imgData = context2dDrawImageData;

      final JsPdf doc = _doc(floatPrecision: 2);
      final Context2D ctx = doc.context2d;

      double y = 0;
      const double pad = 20;
      y += pad;
      ctx.drawImage(imgData, 20, y, 50, 50);
      y += 50 + pad;
      ctx.drawImage(imgData, 20, y, 200, 200);
      y += 200 + pad;
      ctx.drawImage(imgData, 20, y, 400, 400);
      comparePdf(doc.output() as String, 'drawImage.pdf', 'context2d');
    });

    test('context2d: curves', () {
      final JsPdf doc = _doc(floatPrecision: 3);
      final Context2D ctx = doc.context2d;

      double y = 0;
      const double pad = 20;

      y = pad;

      ctx.save();
      ctx.lineWidth = 6;
      ctx.strokeStyle = '#333';
      ctx.beginPath();
      ctx.moveTo(100, y);
      ctx.bezierCurveTo(150, y + 100, 350, y + 100, 400, y);
      ctx.stroke();
      ctx.restore();

      y += 100 + pad;
      ctx.save();
      ctx.lineWidth = 6;
      ctx.strokeStyle = '#333';
      ctx.beginPath();
      ctx.moveTo(100, y);
      ctx.bezierCurveTo(150, y + 100, 350, y + 100, 400, y);
      ctx.fill();
      ctx.restore();

      y += 100 + pad;
      ctx.save();
      ctx.lineWidth = 6;
      ctx.strokeStyle = '#333';
      ctx.beginPath();
      ctx.moveTo(100, y);
      ctx.quadraticCurveTo(250, y + 100, 400, y);
      ctx.stroke();
      ctx.restore();

      y += 100 + pad;
      ctx.save();
      ctx.lineWidth = 6;
      ctx.strokeStyle = '#333';
      ctx.beginPath();
      ctx.moveTo(100, y);
      ctx.quadraticCurveTo(250, y + 100, 400, y);
      ctx.fill();
      ctx.restore();
      comparePdf(doc.output() as String, 'curves.pdf', 'context2d');
    });

    test('context2d: strokeStyle and fillstyle', () {
      final JsPdf doc = _doc(floatPrecision: 3);
      final Context2D ctx = doc.context2d;

      double y = 0;
      const double h = 20;
      const double pad = 20;

      y = pad;

      // test fill style
      ctx.fillStyle = '#ff0000';
      ctx.fillRect(20, y, 20, h);
      y += h + pad;

      ctx.fillStyle = '#00ff00';
      ctx.fillRect(20, y, 20, h);
      y += h + pad;

      ctx.fillStyle = '#0000ff';
      ctx.fillRect(20, y, 20, h);
      y += h + pad;

      // test stroke style
      ctx.strokeStyle = '#ff0000';
      ctx.strokeRect(20, y, 20, h);
      y += h + pad;

      ctx.strokeStyle = '#00ff00';
      ctx.strokeRect(20, y, 20, h);
      y += h + pad;

      ctx.strokeStyle = '#0000ff';
      ctx.strokeRect(20, y, 20, h);
      y += h + pad;

      comparePdf(
          doc.output() as String, 'fillStyle_strokeStyle.pdf', 'context2d');
    });

    test('context2d: arc', () {
      // new jsPDF({floatPrecision: 2}, "pt", "a4")
      final JsPdf doc = JsPdf(
          const JsPdfOptions(unit: 'pt', format: 'a4', floatPrecision: 2));
      final Context2D ctx = doc.context2d;

      double y = 0;
      const double pad = 20;

      ctx.strokeStyle = 'black';
      ctx.fillStyle = 'black';

      y = pad + 40;
      ctx.beginPath();
      ctx.arc(50, y, 20, -math.pi / 3, math.pi, false);
      ctx.stroke();
      y += pad + 40;

      ctx.beginPath();
      ctx.arc(50, y, 20, -math.pi / 3, math.pi, true);
      ctx.stroke();
      y += pad + 40;

      ctx.beginPath();
      ctx.arc(50, y, 20, 0, math.pi, false);
      ctx.stroke();
      y += pad + 40;

      ctx.beginPath();
      ctx.arc(50, y, 20, 0, math.pi, true);
      ctx.stroke();
      y += pad + 40;

      ctx.beginPath();
      ctx.arc(50, y, 20, 0, 2 * math.pi, false);
      ctx.stroke();
      y += pad + 40;

      ctx.beginPath();
      ctx.arc(50, y, 20, 0, 2 * math.pi, false);
      ctx.fill();
      y += pad + 40;

      ctx.beginPath();
      ctx.arc(50, y, 20, 0, math.pi, false);
      ctx.fill();
      y += pad + 40;

      ctx.beginPath();
      ctx.arc(50, y, 20, 0, math.pi);
      ctx.closePath();
      ctx.stroke();
      y += pad + 40;

      ctx.beginPath();
      ctx.arc(50, y, 20, -math.pi / 3, math.pi, true);
      ctx.closePath();
      ctx.stroke();

      ctx.lineWidth = 4;
      ctx.strokeStyle = 'red';
      y = 80;
      ctx.beginPath();
      ctx.moveTo(150, y);
      ctx.lineTo(150, y + 35);
      ctx.arc(150, y, 65, 0, math.pi * 0.8);
      ctx.closePath();
      ctx.fill();
      ctx.stroke();

      y = 160;
      ctx.beginPath();
      ctx.moveTo(150, y);
      ctx.arc(150, y, 65, 0, math.pi * 0.8);
      ctx.fill();
      ctx.stroke();

      y = 280;
      ctx.beginPath();
      ctx.moveTo(150, y);
      ctx.arc(150, y, 30, 0, 2 * math.pi);
      ctx.fill();
      ctx.stroke();

      comparePdf(doc.output() as String, 'arc.pdf', 'context2d');
    });

    test('context2d: fillRect and strokeRect', () {
      final JsPdf doc = _doc(floatPrecision: 3);
      final Context2D ctx = doc.context2d;

      double y = 20;
      const double h = 20;
      const double pad = 20;

      ctx.fillRect(20, y, 20, h);
      y += h + pad;

      ctx.fillStyle = '#f5f5f5';
      ctx.fillRect(20, y, 20, h);
      y += h + pad;

      ctx.strokeRect(20, y, 20, h);
      y += h + pad;

      comparePdf(
          doc.output() as String, 'fillRect_strokeRect.pdf', 'context2d');
    });

    test('context2d: setLineCap', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      final Context2D ctx = doc.context2d;

      double y = 20;
      const double pad = 20;

      ctx.lineWidth = 5;
      ctx.lineCap = 'butt';
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.stroke();
      y += pad;
      ctx.lineCap = 'round';
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.stroke();
      y += pad;
      ctx.lineCap = 'square';
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.stroke();
      y += pad;

      comparePdf(doc.output() as String, 'lineCap.pdf', 'context2d');
    }, skip: 'Disabled upstream (xit): lineCap.pdf is outdated.');

    test('context2d: lineJoin', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      final Context2D ctx = doc.context2d;

      double y = 20;
      const double pad = 20;

      ctx.beginPath();
      ctx.lineWidth = 10;
      ctx.lineJoin = 'miter';
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.lineTo(250, y + 50);
      ctx.stroke();
      ctx.closePath();
      y += pad + 10;
      ctx.beginPath();
      ctx.lineJoin = 'bevel';
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.lineTo(250, y + 50);
      ctx.stroke();
      ctx.closePath();
      y += pad + 10;
      ctx.beginPath();
      ctx.lineJoin = 'round';
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.lineTo(250, y + 50);
      ctx.stroke();
      ctx.closePath();
      y += pad + 10;
      y += 50;

      comparePdf(doc.output() as String, 'lineJoin.pdf', 'context2d');
    }, skip: 'Disabled upstream (xit): lineJoin.pdf is outdated.');

    test('context2d: moveTo, lineTo, stroke, fill', () {
      final JsPdf doc = _doc(floatPrecision: 3);
      final Context2D ctx = doc.context2d;

      double y = 20;

      // stroked diamond
      ctx.beginPath();
      ctx.moveTo(30, y);
      ctx.lineTo(50, y + 20);
      ctx.lineTo(30, y + 40);
      ctx.lineTo(10, y + 20);
      ctx.lineTo(30, y);
      ctx.stroke();
      ctx.closePath();
      y += 50;

      // filled diamond
      ctx.beginPath();
      ctx.moveTo(30, y);
      ctx.lineTo(50, y + 20);
      ctx.lineTo(30, y + 40);
      ctx.lineTo(10, y + 20);
      ctx.lineTo(30, y);
      ctx.fill();
      ctx.closePath();
      y += 50;
      comparePdf(
          doc.output() as String, 'moveTo_lineTo_stroke_fill.pdf', 'context2d');
    });

    test('context2d: setLineDash(), lineDashOffset', () {
      final JsPdf doc = _doc(floatPrecision: 2);
      final Context2D ctx = doc.context2d;

      double y = 20;
      const double pad = 20;

      ctx.lineWidth = 5;
      ctx.beginPath();
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.stroke();
      y += pad;
      ctx.save();
      ctx.beginPath();
      ctx.setLineDash(<double>[10, 20]);
      ctx.lineDashOffset = 10;
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.stroke();
      y += pad;
      ctx.beginPath();
      ctx.setLineDash(<double>[]);
      ctx.lineDashOffset = 0;
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.stroke();
      y += pad;
      ctx.beginPath();
      ctx.setLineDash(<double>[10, 20]);
      ctx.lineDashOffset = 10;
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.stroke();
      y += pad;
      ctx.save();
      ctx.beginPath();
      ctx.setLineDash(<double>[]);
      ctx.lineDashOffset = 0;
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.stroke();
      y += pad;
      ctx.restore();
      ctx.beginPath();
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.stroke();
      y += pad;
      ctx.save();
      ctx.beginPath();
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.stroke();
      y += pad;
      ctx.restore();
      ctx.beginPath();
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.stroke();
      y += pad;
      ctx.restore();
      ctx.beginPath();
      ctx.moveTo(20, y);
      ctx.lineTo(200, y);
      ctx.stroke();

      comparePdf(doc.output() as String, 'lineDash.pdf', 'context2d');
    });

    test('context2d: getLineDash()', () {
      final JsPdf doc = _doc(floatPrecision: 2);
      final Context2D ctx = doc.context2d;

      expect(ctx.getLineDash(), <double>[]);

      ctx.setLineDash(<double>[1, 2]);
      expect(ctx.getLineDash(), <double>[1, 2]);

      ctx.setLineDash(<double>[1, 2, 3]);
      expect(ctx.getLineDash(), <double>[1, 2, 3, 1, 2, 3]);
    });

    test('context2d: textBaseline', () {
      final JsPdf doc = _doc(floatPrecision: 3);
      final Context2D ctx = doc.context2d;

      double y = 20;
      const double pad = 20;

      ctx.strokeStyle = '#dddddd';
      ctx.font = '20pt times';

      ctx.moveTo(20, y);
      ctx.lineTo(150, y);
      ctx.stroke();
      ctx.textBaseline = 'alphabetic';
      ctx.fillText('Alphabetic Q', 20, y);
      y += 40 + pad;

      ctx.moveTo(20, y);
      ctx.lineTo(150, y);
      ctx.stroke();
      ctx.textBaseline = 'ideographic';
      ctx.fillText('Ideographic Q', 20, y);
      y += 40 + pad;

      ctx.moveTo(20, y);
      ctx.lineTo(150, y);
      ctx.stroke();
      ctx.textBaseline = 'top';
      ctx.fillText('Top Q', 20, y);
      y += 40 + pad;

      ctx.moveTo(20, y);
      ctx.lineTo(150, y);
      ctx.stroke();
      ctx.textBaseline = 'bottom';
      ctx.fillText('Bottom Q', 20, y);
      y += 40 + pad;

      ctx.moveTo(20, y);
      ctx.lineTo(150, y);
      ctx.stroke();
      ctx.textBaseline = 'middle';
      ctx.fillText('Middle Q', 20, y);
      y += 40 + pad;

      ctx.moveTo(20, y);
      ctx.lineTo(150, y);
      ctx.stroke();
      ctx.textBaseline = 'hanging';
      ctx.fillText('Hanging Q', 20, y);
      y += 40 + pad;
      comparePdf(doc.output() as String, 'textBaseline.pdf', 'context2d');
    });

    test('autoPaging with 10 or more pages', () {
      final JsPdf doc = JsPdf(
          const JsPdfOptions(format: <double>[100, 100], floatPrecision: 2));
      final Context2D ctx = doc.context2d;
      ctx.autoPaging = true;
      ctx.fillStyle = 'red';
      // rectangle starting from page 8 going to page 9
      ctx.fillRect(0, 750, 20, 100);
      ctx.fillStyle = 'blue';
      // rectangle starting from page 9 going to page 10
      ctx.fillRect(0, 850, 20, 100);

      comparePdf(doc.output() as String, 'autoPaging10Pages.pdf', 'context2d');
    });

    test('lineWidth should be nonnegative', () {
      final JsPdf doc = _doc(floatPrecision: 3);
      final Context2D ctx = doc.context2d;
      final List<String> writeArray = <String>[];
      doc.internal.setCustomOutputDestination(writeArray);

      ctx.beginPath();
      ctx.strokeStyle = '#FF0000';
      ctx.transform(-1, 0, 0, 1, 0, 0);
      ctx.moveTo(0, 0);
      ctx.lineTo(100, 100);
      ctx.stroke();

      expect(writeArray, <String>[
        '1. 0. 0. RG',
        '1. w', // <- should be nonnegative
        '0. 841.89 m',
        '-100. 741.89 l',
        'S',
        '1. w',
      ]);
    });

    test('margin property shorthands', () {
      final JsPdf doc = JsPdf();
      final Context2D ctx = doc.context2d;
      expect(ctx.margin, <double>[0, 0, 0, 0]);
      ctx.margin = 1;
      expect(ctx.margin, <double>[1, 1, 1, 1]);
      ctx.margin = <double>[1];
      expect(ctx.margin, <double>[1, 1, 1, 1]);
      ctx.margin = <double>[1, 2];
      expect(ctx.margin, <double>[1, 2, 1, 2]);
      ctx.margin = <double>[1, 2, 3];
      expect(ctx.margin, <double>[1, 2, 3, 2]);
      ctx.margin = <double>[1, 2, 3, 4];
      expect(ctx.margin, <double>[1, 2, 3, 4]);
    });

    test('font face map cache invalidation', () {
      final String ptSans = loadBinaryResource('reference/PTSans.ttf');

      final JsPdf doc = _doc(floatPrecision: 2);
      doc.addFileToVFS('CustomFont', ptSans);
      doc.addFont('CustomFont', 'CustomFont', fontStyle: 'normal');

      final Context2D ctx = doc.context2d;

      // Set up font faces for context2d
      ctx.fontFaces = <FontFace>[
        const FontFace(
          family: 'CustomFont',
          weight: 'normal',
          style: 'normal',
          ref: FontFaceRef(name: 'CustomFont', style: 'normal'),
        ),
      ];

      // Set a font that uses the font face map
      ctx.font = '12pt CustomFont, Arial, sans-serif';

      // Add a new font to the document (simulating dynamic font loading)
      // This should trigger font face map cache invalidation
      doc.addFileToVFS('NewCustomFont', ptSans);
      doc.addFont('NewCustomFont', 'NewCustomFont', fontStyle: 'normal');

      // Change font again - this should rebuild the font face map
      // and not use stale cached data
      ctx.font = '12pt NewCustomFont, CustomFont, Arial, sans-serif';
      expect(doc.getFont().fontName, 'NewCustomFont');

      // Test that we can still use the original font face
      ctx.font = '12pt CustomFont, Arial, sans-serif';
      expect(doc.getFont().fontName, 'CustomFont');

      // Draw some text to ensure the font handling works
      ctx.fillText('Font state management test', 20, 20);

      // The test passes if no errors are thrown during font changes
      expect(true, isTrue);
    });
  });
}
