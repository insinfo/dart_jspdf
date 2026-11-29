// Port of jsPDF test/specs/vfs.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

JsPdf _doc() =>
    JsPdf(const JsPdfOptions(orientation: 'p', unit: 'pt', format: 'a4'));

void main() {
  group('Module: vFS', () {
    test('addFileToVFS and positive getFileFromVFS', () {
      final JsPdf doc = _doc();
      doc.addFileToVFS('test.pdf', 'BADFACE');
      expect(doc.getFileFromVFS('test.pdf'), 'BADFACE');
      doc.addFileToVFS('test2.pdf', 'BADFACE2');
      expect(doc.getFileFromVFS('test2.pdf'), 'BADFACE2');
      doc.addFileToVFS('test.pdf', 'BADFACE');
      expect(doc.getFileFromVFS('test.pdf'), 'BADFACE');
    });

    test('addFileToVFS and check if getFileFromVFS works...', () {
      JsPdf doc = _doc();
      doc.addFileToVFS('test.pdf', 'BADFACE');
      expect(doc.getFileFromVFS('test.pdf'), 'BADFACE');
      doc = _doc();
      doc.addFileToVFS('test.pdf', 'BADFACE');
      expect(doc.getFileFromVFS('test.pdf'), 'BADFACE');
      doc.addFileToVFS('test2.pdf', 'BADFACE2');
      expect(doc.getFileFromVFS('test2.pdf'), 'BADFACE2');
    });

    test('getFileFromVFS null', () {
      final JsPdf doc = _doc();
      expect(doc.getFileFromVFS('test.pdf'), null);
    });

    test('existsFileInVFS false', () {
      final JsPdf doc = _doc();
      expect(doc.existsFileInVFS('test.pdf'), false);
    });

    test('existsFileInVFS true', () {
      final JsPdf doc = _doc();
      doc.addFileToVFS('test.pdf', 'BADFACE');
      expect(doc.existsFileInVFS('test.pdf'), true);
    });
  });
}
