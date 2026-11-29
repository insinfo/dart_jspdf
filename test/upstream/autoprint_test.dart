// Port of jsPDF test/specs/autoprint.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

void main() {
  group('Module: Autoprint', () {
    test('should generate an autoprinting document with non-conform variant ',
        () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('This is a test', 10, 10);
      doc.autoPrint();
      comparePdf(doc.output() as String, 'autoprint-nc.pdf', 'autoprint');
    });
    test('should generate an autoprinting document with javascript variant',
        () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('This is a test', 10, 10);
      doc.autoPrint(variant: AutoPrintVariant.javascript);
      comparePdf(doc.output() as String, 'autoprint-js.pdf', 'autoprint');
    });
  });
}
