// Port of jsPDF test/specs/outline.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

void main() {
  group('Module: Outline', () {
    test('should create a bookmark in a pdf generated with units in points',
        () {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(unit: 'pt', floatPrecision: 2));
      doc.outline
          .add(null, 'Page 1', options: <String, dynamic>{'pageNumber': 1});
      doc.addPage();

      comparePdf(doc.output() as String, 'bookmark-pt.pdf', 'outline');
    });

    test('should create a bookmark in a pdf generated with units in inches',
        () {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(unit: 'in', floatPrecision: 2));
      doc.outline
          .add(null, 'Page 1', options: <String, dynamic>{'pageNumber': 1});
      doc.addPage();

      comparePdf(doc.output() as String, 'bookmark-in.pdf', 'outline');
    });

    test('should create a bookmark in a pdf generated with units in mm', () {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(unit: 'mm', floatPrecision: 2));
      doc.outline
          .add(null, 'Page 1', options: <String, dynamic>{'pageNumber': 1});
      doc.addPage();

      comparePdf(doc.output() as String, 'bookmark-mm.pdf', 'outline');
    });
  });
}
