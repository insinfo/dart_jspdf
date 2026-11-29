// Port of jsPDF test/specs/fontstyle.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

void main() {
  group('Font style and font weight', () {
    test('combine font style and font weight correctly', () {
      // jsPDF: doc.__private__.combineFontStyleAndFontWeight.
      const String Function(String, dynamic) combine =
          combineFontStyleAndFontWeight;

      expect(combine('normal', 'normal'), 'normal');
      expect(combine('normal', '400'), 'normal');
      expect(combine('normal', 400), 'normal');

      expect(combine('italic', 'normal'), 'italic');
      expect(combine('italic', '400'), 'italic');
      expect(combine('italic', 400), 'italic');

      expect(combine('normal', 'bold'), 'bold');
      expect(combine('normal', '700'), 'bold');
      expect(combine('normal', 700), 'bold');

      expect(combine('italic', 'bold'), 'bolditalic');
      expect(combine('italic', '700'), 'bolditalic');
      expect(combine('italic', 700), 'bolditalic');

      expect(combine('normal', '300'), '300normal');
      expect(combine('normal', 300), '300normal');

      expect(combine('italic', '300'), '300italic');
      expect(combine('italic', 300), '300italic');
    });
  });
}
