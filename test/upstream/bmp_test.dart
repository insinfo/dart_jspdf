@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'lossless_image_compare.dart';
import 'fixtures.dart';

JsPdf _doc() => JsPdf(const JsPdfOptions(
    orientation: 'p', unit: 'pt', format: 'a4', floatPrecision: 2));

void main() {
  group('Module: BMPSupport', () {
    test('bmp1p', () {
      final JsPdf doc = _doc();
      doc.addImage(fixture('bmp1p'), 'BMP', 100, 200, 100, 30, null, null);

      compareLosslessImagePdf(doc.output() as String, 'bmp1p.pdf');
    });

    test('bmp4p', () {
      final JsPdf doc = _doc();
      doc.addImage(fixture('bmp4p'), 'BMP', 100, 200, 120, 30, null, null);

      compareLosslessImagePdf(doc.output() as String, 'bmp4p.pdf');
    });

    test('bmp8p', () {
      final JsPdf doc = _doc();
      doc.addImage(fixture('bmp8p'), 'BMP', 100, 200, 100, 30, null, null);

      compareLosslessImagePdf(doc.output() as String, 'bmp8p.pdf');
    });

    test('bmp24p', () {
      final JsPdf doc = _doc();
      doc.addImage(fixture('bmp24p'), 'BMP', 100, 200, 100, 30, null, null);

      compareLosslessImagePdf(doc.output() as String, 'bmp24p.pdf');
    });

    test('bmp32p', () {
      final JsPdf doc = _doc();
      doc.addImage(fixture('bmp32p'), 'BMP', 100, 200, 152, 35, null, null);

      compareLosslessImagePdf(doc.output() as String, 'bmp32p.pdf');
    });
  });
}
