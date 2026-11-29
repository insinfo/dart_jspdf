// Browser-only cases of jsPDF test/specs/jspdf.unit.spec.js (the
// VM-runnable ones live in test/upstream/jspdf_unit_test.dart).
@TestOn('browser')
library;

import 'dart:html';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

void main() {
  group('Core: Unit Tests', () {
    test('jsPDF private function getBlob', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      // JS: typeof getBlob("A") === "object" && getBlob("A") instanceof Blob
      expect(doc.getBlob('A'), isA<Blob>());
      expect((doc.getBlob('A') as Blob).type, 'application/pdf');
    });
  });
}
