@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';
import 'fixtures.dart';

void main() {
  group('Module: JPEGSupport', () {
    test('one blackpixel', () {
      final String blackpixel = fixture('blackpixel');
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', floatPrecision: 2));
      doc.addImage(blackpixel, 'JPEG', 15, 40, 1, 1);

      comparePdf(doc.output() as String, 'blackpixel.pdf', 'addimage');
    });

    test('jpg', () {
      final String jpg = fixture('jpg');
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', floatPrecision: 2));
      doc.addImage(jpg, 'JPEG', 100, 200, 280, 210, null, null);

      comparePdf(doc.output() as String, 'jpg.pdf', 'addimage');
    });
  });
}
