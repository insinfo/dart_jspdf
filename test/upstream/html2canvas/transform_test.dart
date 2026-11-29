// Port of html2canvas src/css/property-descriptors/__tests__/transform-tests.ts.
library;

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:test/test.dart';

CssMatrix? parseValue(String value) => parseTransform(Parser.parseValue(value));

void main() {
  group('property-descriptors', () {
    group('transform', () {
      test('none', () => expect(parseValue('none'), null));
      test(
          'matrix(1.0, 2.0, 3.0, 4.0, 5.0, 6.0)',
          () => expect(parseValue('matrix(1.0, 2.0, 3.0, 4.0, 5.0, 6.0)'),
              <double>[1, 2, 3, 4, 5, 6]));
      test(
          'matrix3d(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)',
          () => expect(
              parseValue(
                  'matrix3d(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)'),
              <double>[1, 0, 0, 1, 0, 0]));
    });
  });
}
