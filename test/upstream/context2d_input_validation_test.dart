// Port of jsPDF test/specs/context2d.input-validation.spec.js.
//
// The upstream specs pass the string "invalid" where a number is expected;
// jsPDF rejects it with `isNaN(value)`. Dart's static types make a String
// argument a compile-time error, so the numeric cases use `double.nan`
// (the value `isNaN` actually detects). Non-string texts (`false`) are also
// rejected by the type system: they are checked through a dynamic call.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

const double invalid = double.nan;

Matcher throwsInvalid(String method) => throwsA(isA<ArgumentError>().having(
    (ArgumentError e) => e.message,
    'message',
    'Invalid arguments passed to jsPDF.context2d.$method'));

void main() {
  group('Module: Context2D Input Validation', () {
    test('context2d: moveTo', () {
      final JsPdf doc = JsPdf();
      expect(() => doc.context2d.moveTo(1, 1), returnsNormally);
      expect(() => doc.context2d.moveTo(invalid, 1), throwsInvalid('moveTo'));
      expect(() => doc.context2d.moveTo(1, invalid), throwsInvalid('moveTo'));
    });

    test('context2d: lineTo ', () {
      final JsPdf doc = JsPdf();
      expect(() => doc.context2d.lineTo(1, 1), returnsNormally);
      expect(() => doc.context2d.lineTo(invalid, 1), throwsInvalid('lineTo'));
      expect(() => doc.context2d.lineTo(1, invalid), throwsInvalid('lineTo'));
    });

    test('context2d: quadraticCurveTo', () {
      final JsPdf doc = JsPdf();
      final Matcher error = throwsInvalid('quadraticCurveTo');
      expect(() => doc.context2d.quadraticCurveTo(1, 1, 1, 1), returnsNormally);
      expect(() => doc.context2d.quadraticCurveTo(invalid, 1, 1, 1), error);
      expect(() => doc.context2d.quadraticCurveTo(1, invalid, 1, 1), error);
      expect(() => doc.context2d.quadraticCurveTo(1, 1, invalid, 1), error);
      expect(() => doc.context2d.quadraticCurveTo(1, 1, 1, invalid), error);
    });

    test('context2d: bezierCurveTo', () {
      final JsPdf doc = JsPdf();
      final Matcher error = throwsInvalid('bezierCurveTo');
      expect(
          () => doc.context2d.bezierCurveTo(1, 1, 1, 1, 1, 1), returnsNormally);
      expect(() => doc.context2d.bezierCurveTo(invalid, 1, 1, 1, 1, 1), error);
      expect(() => doc.context2d.bezierCurveTo(1, invalid, 1, 1, 1, 1), error);
      expect(() => doc.context2d.bezierCurveTo(1, 1, invalid, 1, 1, 1), error);
      expect(() => doc.context2d.bezierCurveTo(1, 1, 1, invalid, 1, 1), error);
      expect(() => doc.context2d.bezierCurveTo(1, 1, 1, 1, invalid, 1), error);
      expect(() => doc.context2d.bezierCurveTo(1, 1, 1, 1, 1, invalid), error);
    });

    test('context2d: arc', () {
      final JsPdf doc = JsPdf();
      final Matcher error = throwsInvalid('arc');
      expect(() => doc.context2d.arc(1, 1, 1, 1, 1, true), returnsNormally);
      expect(() => doc.context2d.arc(invalid, 1, 1, 1, 1, true), error);
      expect(() => doc.context2d.arc(1, invalid, 1, 1, 1, true), error);
      expect(() => doc.context2d.arc(1, 1, invalid, 1, 1, true), error);
      expect(() => doc.context2d.arc(1, 1, 1, invalid, 1, true), error);
      expect(() => doc.context2d.arc(1, 1, 1, 1, invalid, true), error);
      // `counterclockwise` is not validated: jsPDF converts "invalid" with
      // `Boolean()`, i.e. to true.
      expect(() => doc.context2d.arc(1, 1, 1, 1, 1, true), returnsNormally);
    });

    test('context2d: rect', () {
      final JsPdf doc = JsPdf();
      final Matcher error = throwsInvalid('rect');
      expect(() => doc.context2d.rect(1, 1, 1, 1), returnsNormally);
      expect(() => doc.context2d.rect(invalid, 1, 1, 1), error);
      expect(() => doc.context2d.rect(1, invalid, 1, 1), error);
      expect(() => doc.context2d.rect(1, 1, invalid, 1), error);
      expect(() => doc.context2d.rect(1, 1, 1, invalid), error);
    });

    test('context2d: fillRect', () {
      final JsPdf doc = JsPdf();
      final Matcher error = throwsInvalid('fillRect');
      expect(() => doc.context2d.fillRect(1, 1, 1, 1), returnsNormally);
      expect(() => doc.context2d.fillRect(invalid, 1, 1, 1), error);
      expect(() => doc.context2d.fillRect(1, invalid, 1, 1), error);
      expect(() => doc.context2d.fillRect(1, 1, invalid, 1), error);
      expect(() => doc.context2d.fillRect(1, 1, 1, invalid), error);
    });

    test('context2d: strokeRect', () {
      final JsPdf doc = JsPdf();
      final Matcher error = throwsInvalid('strokeRect');
      expect(() => doc.context2d.strokeRect(1, 1, 1, 1), returnsNormally);
      expect(() => doc.context2d.strokeRect(invalid, 1, 1, 1), error);
      expect(() => doc.context2d.strokeRect(1, invalid, 1, 1), error);
      expect(() => doc.context2d.strokeRect(1, 1, invalid, 1), error);
      expect(() => doc.context2d.strokeRect(1, 1, 1, invalid), error);
    });

    test('context2d: clearRect', () {
      JsPdf doc = JsPdf();
      final Matcher error = throwsInvalid('clearRect');
      expect(() => doc.context2d.clearRect(1, 1, 1, 1), returnsNormally);
      expect(() => doc.context2d.clearRect(invalid, 1, 1, 1), error);
      expect(() => doc.context2d.clearRect(1, invalid, 1, 1), error);
      expect(() => doc.context2d.clearRect(1, 1, invalid, 1), error);
      expect(() => doc.context2d.clearRect(1, 1, 1, invalid), error);
      doc = JsPdf();
      doc.context2d.ignoreClearRect = true;
      // `clearRect` returns `undefined` in jsPDF (void in Dart).
      expect(() => doc.context2d.clearRect(1, 1, 1, 1), returnsNormally);
    });

    test('context2d: fillText', () {
      final JsPdf doc = JsPdf();
      final Matcher error = throwsInvalid('fillText');
      expect(() => doc.context2d.fillText('valid', 1, 1, 1), returnsNormally);
      // `fillText(false, ...)`: a non-String text is a type error in Dart.
      expect(() => (doc.context2d as dynamic).fillText(false, 1.0, 1.0, 1.0),
          throwsA(isA<TypeError>()));
      expect(() => doc.context2d.fillText('valid', invalid, 1, 1), error);
      expect(() => doc.context2d.fillText('valid', 1, invalid, 1), error);
    });

    test('context2d: strokeText', () {
      final JsPdf doc = JsPdf();
      final Matcher error = throwsInvalid('strokeText');
      expect(() => doc.context2d.strokeText('valid', 1, 1, 1), returnsNormally);
      // `strokeText(false, ...)`: a non-String text is a type error in Dart.
      expect(() => (doc.context2d as dynamic).strokeText(false, 1.0, 1.0, 1.0),
          throwsA(isA<TypeError>()));
      expect(() => doc.context2d.strokeText('valid', invalid, 1, 1), error);
      expect(() => doc.context2d.strokeText('valid', 1, invalid, 1), error);
    });

    test('context2d: measureText', () {
      final JsPdf doc = JsPdf();
      expect(() => doc.context2d.measureText('valid'), returnsNormally);
      // `measureText(false)`: a non-String text is a type error in Dart.
      expect(() => (doc.context2d as dynamic).measureText(false),
          throwsA(isA<TypeError>()));
    });

    test('context2d: scale', () {
      final JsPdf doc = JsPdf();
      expect(() => doc.context2d.scale(1, 1), returnsNormally);
      expect(() => doc.context2d.scale(invalid, 1), throwsInvalid('scale'));
      expect(() => doc.context2d.scale(1, invalid), throwsInvalid('scale'));
    });

    test('context2d: rotate', () {
      final JsPdf doc = JsPdf();
      expect(() => doc.context2d.rotate(1), returnsNormally);
      expect(() => doc.context2d.rotate(invalid), throwsInvalid('rotate'));
    });

    test('context2d: translate', () {
      final JsPdf doc = JsPdf();
      final Matcher error = throwsInvalid('translate');
      expect(() => doc.context2d.translate(1, 1), returnsNormally);
      expect(() => doc.context2d.translate(invalid, 1), error);
      expect(() => doc.context2d.translate(1, invalid), error);
    });

    test('context2d: transform', () {
      final JsPdf doc = JsPdf();
      final Matcher error = throwsInvalid('transform');
      expect(() => doc.context2d.transform(1, 1, 1, 1, 1, 1), returnsNormally);
      expect(() => doc.context2d.transform(invalid, 1, 1, 1, 1, 1), error);
      expect(() => doc.context2d.transform(1, invalid, 1, 1, 1, 1), error);
      expect(() => doc.context2d.transform(1, 1, invalid, 1, 1, 1), error);
      expect(() => doc.context2d.transform(1, 1, 1, invalid, 1, 1), error);
      expect(() => doc.context2d.transform(1, 1, 1, 1, invalid, 1), error);
      expect(() => doc.context2d.transform(1, 1, 1, 1, 1, invalid), error);
    });

    test('context2d: toDataURL', () {
      final JsPdf doc = JsPdf();
      expect(
        () => doc.context2d.toDataURL(),
        throwsA(isA<UnsupportedError>().having(
            (UnsupportedError e) => e.message,
            'message',
            'toDataUrl not implemented.')),
      );
    });
  });
}
