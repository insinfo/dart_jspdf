@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'lossless_image_compare.dart';
import 'fixtures.dart';

void main() {
  group('Module: WebPSupport', () {
    test('webp', () {
      final String webp = fixture('webp');
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', floatPrecision: 2));
      doc.addImage(webp, 'WEBP', 100, 200, 386, 395);

      compareLosslessImagePdf(doc.output() as String, 'webp.pdf');
    });

    test('multiple webp', () {
      final String webp = fixture('webp');
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', floatPrecision: 2));
      doc.addImage(webp, 'WEBP', 100, 25, 386, 395);
      doc.addImage(webp, 'WEBP', 100, 425, 386, 395);

      compareLosslessImagePdf(doc.output() as String, 'webp-multiple.pdf');
    });
  });
}
