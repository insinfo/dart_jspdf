// Port of jsPDF test/specs/language.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

void main() {
  group('Module: SetLanguage', () {
    test('set english (US)', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setLanguage('en-US');

      comparePdf(doc.output() as String, 'enUS.pdf', 'setlanguage');
    });

    test('refuse non-existing-language', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setLanguage('zz');

      comparePdf(doc.output() as String, 'blank.pdf', 'text');
    });
  });
}
