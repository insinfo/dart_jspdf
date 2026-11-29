@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';
import 'fixtures.dart';

void main() {
  group('Module: addimage', () {
    final String jpg = fixture('jpg');

    test('image rotation 45', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', floatPrecision: 2));
      doc.addImage(jpg, 'JPEG', 300, 200, 280, 210, null, null, 45);

      comparePdf(doc.output() as String, 'rotation-45.pdf', 'addimage');
    });

    test('image rotation 90', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p', unit: 'pt', format: 'a4', floatPrecision: 2));
      doc.addImage(jpg, 'JPEG', 300, 200, 280, 210, null, null, 90);

      comparePdf(doc.output() as String, 'rotation-90.pdf', 'addimage');
    });

    test('sHashCode', () {
      // JS: doc.__addimage__.sHashCode
      expect(sHashCode(), 0);
      expect(sHashCode('testtest'), -1145835484);
    });

    test('addImage: canvas in addImage', () {},
        skip: 'Browser only upstream: needs an HTMLCanvasElement.');

    test('addImage: empty canvas in addImage should throw', () {},
        skip: 'Browser only upstream: needs an HTMLCanvasElement.');

    test('addImage: HTMLImageElement in addImage', () {},
        skip: 'Browser only upstream: needs an HTMLImageElement and a '
            'canvas.');
  });
}
