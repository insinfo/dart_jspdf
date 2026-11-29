// Port of jsPDF test/specs/shapes.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

/// Draws the rectangles of the "should draw rectangles" cases, using the
/// given color arguments (each list is spread into setDrawColor /
/// setFillColor).
void _drawRectangles(
  JsPdf doc, {
  required List<dynamic> red,
  required List<dynamic> black,
  required List<dynamic> white,
}) {
  void draw(List<dynamic> c) => Function.apply(doc.setDrawColor, c);
  void fill(List<dynamic> c) => Function.apply(doc.setFillColor, c);

  // Empty square
  doc.rect(20, 20, 10, 10);

  // Filled square
  doc.rect(40, 20, 10, 10, 'F');

  // Empty red square
  draw(red);
  doc.rect(60, 20, 10, 10);
  // Filled square with red borders
  draw(red);
  doc.rect(80, 20, 10, 10, 'FD');

  // Filled red square
  draw(black);
  fill(red);
  doc.rect(100, 20, 10, 10, 'F');

  // Filled red square with black borders
  draw(black);
  fill(red);
  doc.rect(120, 20, 10, 10, 'FD');

  // Black square with rounded corners
  draw(black);
  fill(white);
  doc.roundedRect(140, 20, 10, 10, 3, 3, 'FD');
}

void main() {
  group('Core: Shapes', () {
    test('should draw circles', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));

      doc.ellipse(40, 20, 10, 5);

      doc.setFillColor(0, 0, 255);
      doc.ellipse(80, 20, 10, 5, 'F');

      doc.setLineWidth(1);
      doc.setDrawColor(0);
      doc.setFillColor(255, 0, 0);
      doc.circle(120, 20, 5, 'FD');
      comparePdf(doc.output() as String, 'circles.pdf', 'shapes');
    });

    test('should draw rectangles (colors directly passed by channels)', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      // The upstream case uses setDrawColor(0) for black and
      // setFillColor(255, 255, 255) for white.
      _drawRectangles(doc,
          red: <dynamic>[255, 0, 0],
          black: <dynamic>[0],
          white: <dynamic>[255, 255, 255]);
      comparePdf(doc.output() as String, 'rectangles.pdf', 'shapes');
    });

    test('should draw rectangles (colors directly passed by short rgb)', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      _drawRectangles(doc,
          red: <dynamic>['#f00'],
          black: <dynamic>['#000'],
          white: <dynamic>['#fff']);
      comparePdf(doc.output() as String, 'rectangles.pdf', 'shapes');
    });

    test('should draw rectangles (colors directly passed by rgb)', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      _drawRectangles(doc,
          red: <dynamic>['#ff0000'],
          black: <dynamic>['#000000'],
          white: <dynamic>['#ffffff']);
      comparePdf(doc.output() as String, 'rectangles.pdf', 'shapes');
    });

    test('should draw rectangles (colors directly passed by colorNames)', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      _drawRectangles(doc,
          red: <dynamic>['red'],
          black: <dynamic>['black'],
          white: <dynamic>['white']);
      comparePdf(doc.output() as String, 'rectangles.pdf', 'shapes');
    });

    test('should draw a line', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 3));

      // horizontal line
      doc.line(20, 20, 60, 20);
      comparePdf(doc.output() as String, 'line.pdf', 'shapes');
    });

    test('should draw lines', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 3));

      // horizontal line
      doc.line(20, 20, 60, 20);

      doc.setLineWidth(0.5);
      doc.line(20, 25, 60, 25);

      doc.setLineWidth(1);
      doc.line(20, 30, 60, 30);

      doc.setLineWidth(1.5);
      doc.line(20, 35, 60, 35);

      // draw red lines
      doc.setDrawColor(255, 0, 0);

      doc.setLineWidth(0.1);

      // vertical line
      doc.line(100, 20, 100, 60);

      doc.setLineWidth(0.5);
      doc.line(105, 20, 105, 60);

      doc.setLineWidth(1);
      doc.line(110, 20, 110, 60);

      doc.setLineWidth(1.5);
      doc.line(115, 20, 115, 60);

      comparePdf(doc.output() as String, 'lines.pdf', 'shapes');
    });

    test('should use grey color mode', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setFillColor(22);
      doc.rect(20, 20, 10, 10, 'F');

      comparePdf(doc.output() as String, 'fill-color.pdf', 'shapes');
    });
  });
}
