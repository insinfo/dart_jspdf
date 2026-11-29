// Port of jsPDF test/specs/canvas.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

void main() {
  group('Context2D: standard tests', () {
    test('width', () {
      final JsPdf doc = JsPdf();
      doc.canvas.width = null; // `undefined`
      expect(doc.canvas.width, 150);
      doc.canvas.width = 1;
      expect(doc.canvas.width, 1);
    });

    test('height', () {
      final JsPdf doc = JsPdf();

      doc.canvas.height = null; // `undefined`
      expect(doc.canvas.height, 300);
      doc.canvas.height = 1;
      expect(doc.canvas.height, 1);
    });

    test('style', () {
      final JsPdf doc = JsPdf();

      doc.canvas.style['textAlign'] = 'right';
      expect(doc.canvas.style['textAlign'], 'right');
      doc.canvas.style = <String, dynamic>{};
    });

    test('getContext', () {
      final JsPdf doc = JsPdf();
      expect(doc.canvas.getContext('fantasy'), isNull);
      expect(doc.canvas.getContext('2d'), same(doc.context2d));
      expect(doc.canvas.getContext(), same(doc.context2d));
    });

    test('toDataURL', () {
      final JsPdf doc = JsPdf();
      expect(
        () => doc.canvas.toDataURL(),
        throwsA(isA<UnsupportedError>().having(
            (UnsupportedError e) => e.message,
            'message',
            'toDataURL is not implemented.')),
      );
    });

    test('getContext contextAttributes', () {
      JsPdf doc = JsPdf();
      doc.canvas.getContext('2d', <String, dynamic>{'pageWrapYEnabled': true});
      expect(doc.context2d.pageWrapYEnabled, true);
      doc.canvas.height = 300;
      expect(doc.context2d.pageWrapY, 301);
      doc.canvas.getContext('2d', <String, dynamic>{'pageWrapYEnabled': false});
      expect(doc.context2d.pageWrapYEnabled, false);

      doc = JsPdf();
      doc.canvas.getContext('2d', <String, dynamic>{'pageWrapXEnabled': true});
      expect(doc.context2d.pageWrapXEnabled, true);
      doc.canvas.width = 150;
      expect(doc.context2d.pageWrapX, 151);
      doc.canvas.getContext('2d', <String, dynamic>{'pageWrapXEnabled': false});
      expect(doc.context2d.pageWrapXEnabled, false);
      // Unknown attributes are ignored (`hasOwnProperty` check upstream; a
      // Dart object cannot gain new properties anyway).
      expect(
          () =>
              doc.canvas.getContext('2d', <String, dynamic>{'abcdefgh': true}),
          returnsNormally);
    });

    test('childNodes', () {
      final JsPdf doc = JsPdf();
      doc.canvas.childNodes = <dynamic>['a', 'ba'];
      expect(doc.canvas.childNodes, <dynamic>['a', 'ba']);
      doc.canvas.childNodes = <dynamic>[];
    });
  });
}
