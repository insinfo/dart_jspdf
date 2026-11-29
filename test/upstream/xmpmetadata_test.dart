// Port of jsPDF test/specs/xmpmetadata.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

void main() {
  group('Module: xmp_metadata', () {
    test('make some metadata var. 1', () {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(putOnlyUsedFonts: true, floatPrecision: 2));
      doc.addMetadata('My metadata as a string.', 'http://my.namespace.uri/');
      comparePdf(doc.output() as String, 'xmpmetadata.pdf');
    });

    test('make some metadata var. 2', () {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(putOnlyUsedFonts: true, floatPrecision: 2));
      doc.addMetadata('My metadata as a string.');
      comparePdf(doc.output() as String, 'xmpmetadata-defaultNS.pdf');
    });

    test('should support rawXml overload', () {
      final JsPdf doc = JsPdf();
      const String rawXml =
          '<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description rdf:about="" xmlns:custom="http://custom.ns/"><custom:data>Raw XML Data</custom:data></rdf:Description></rdf:RDF></x:xmpmeta>';
      doc.addMetadata(rawXml, true);
      comparePdf(doc.output() as String, 'xmpmetadata-rawXml.pdf');
    });

    test('should escape XML content when rawXml is not used', () {
      final JsPdf doc = JsPdf();
      const String metadataWithXml =
          'Some metadata with <xml> & "special" characters';
      doc.addMetadata(metadataWithXml);
      comparePdf(doc.output() as String, 'xmpmetadata-escaped.pdf');
    });
  });
}
