// Port of jsPDF test/specs/form-objects.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

void main() {
  group('Form objects', () {
    test('should use correct bounding box for scale factors other than 1', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          unit: 'mm', format: <double>[200, 200], orientation: 'p'));

      doc.advancedAPI();

      doc.beginFormObject(-50, -50, 100, 100, doc.unitMatrix);
      doc.rect(-50, -50, 100, 100).fill();
      doc.endFormObject('0');

      doc.doFormObject('0', PdfMatrix(1, 0, 0, 1, 100, 100));

      doc.setDrawColor(255, 0, 0);
      doc.rect(50, 50, 100, 100).stroke();
      doc.rect(0, 0, 200, 200).stroke();

      doc.compatAPI();

      comparePdf(doc.output() as String, 'form-objects-scale-factor.pdf',
          'form-objects');
    });
  });
}
