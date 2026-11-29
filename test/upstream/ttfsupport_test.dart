// Port of jsPDF test/specs/ttfsupport.spec.js.
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';
import 'resource_loader.dart';

/// `./test/reference/PTSans.ttf` upstream: a file path on the VM, a URL on
/// the test server in the browser.
final String _ptSansPath = packageFileUrl('test/upstream/reference/PTSans.ttf');

void main() {
  group('TTFSupport', () {
    test('should parse directly the file', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
        filters: <String>['ASCIIHexEncode'],
        putOnlyUsedFonts: true,
        floatPrecision: 2,
      ));
      doc.allowFsRead = <String>[_ptSansPath];
      final String ptSans = doc.loadFile(_ptSansPath)!;
      doc.addFileToVFS('PTSans.ttf', ptSans);
      doc.addFont('PTSans.ttf', 'PTSans', fontStyle: 'normal');

      doc.setFont('PTSans'); // set font
      doc.setFontSize(10);
      doc.text('А ну чики брики и в дамки!', 10, 10);
      comparePdf(doc.output() as String, 'russian-1line.pdf', 'unicode');
    });

    test('should parse directly the file var 2', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
        filters: <String>['ASCIIHexEncode'],
        putOnlyUsedFonts: true,
        floatPrecision: 2,
      ));

      doc.allowFsRead = <String>[_ptSansPath];
      doc.addFont(_ptSansPath, 'PTSans', fontStyle: 'normal');
      doc.setFont('PTSans'); // set font
      doc.setFontSize(10);
      doc.text('А ну чики брики и в дамки!', 10, 10);
      comparePdf(doc.output() as String, 'russian-1line.pdf', 'unicode');
    });
  });
}
