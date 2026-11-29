@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'lossless_image_compare.dart';
import 'fixtures.dart';

void main() {
  group('Module: GIFSupport', () {
    test('gif89a', () {
      final String gif89a = fixture('gif89a');
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', floatPrecision: 2));
      doc.addImage(gif89a, 'GIF89A', 100, 200, 200, 70, null, null);

      compareLosslessImagePdf(doc.output() as String, 'gif.pdf');
    });
  });
}
