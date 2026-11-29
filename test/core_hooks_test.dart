import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

void main() {
  group('core build hooks', () {
    test('publishes build lifecycle events in order', () {
      final JsPdf pdf = JsPdf();
      final List<String> seen = <String>[];
      for (final String topic in <String>[
        'buildDocument',
        'putPage',
        'postPutPages',
        'putResources',
        'postPutResources',
        'putCatalog',
      ]) {
        pdf.events.subscribe(topic, (_) => seen.add(topic));
      }
      pdf.output();
      expect(seen, <String>[
        'buildDocument',
        'putPage',
        'postPutPages',
        'putResources',
        'postPutResources',
        'putCatalog',
      ]);
    });

    test('autoPrint writes a Named Print action referenced by the catalog', () {
      final JsPdf pdf = JsPdf()..autoPrint();
      final String out = pdf.output() as String;
      expect(out, contains('/S /Named'));
      final RegExpMatch? m = RegExp(r'/OpenAction (\d+) 0 R').firstMatch(out);
      expect(m, isNotNull);
      expect(out, contains('${m!.group(1)} 0 obj'));
    });

    test('autoPrint state is per document', () {
      final JsPdf a = JsPdf()..autoPrint();
      final JsPdf b = JsPdf();
      a.output();
      expect(b.output() as String, isNot(contains('/S /Named')));
    });

    test('addJS embeds JavaScript names tree once', () {
      final JsPdf pdf = JsPdf()
        ..addJS('app.alert("a")')
        ..addJS('app.alert("b")');
      final String out = pdf.output() as String;
      expect(out, contains('/Names <</JavaScript'));
      expect('/S /JavaScript'.allMatches(out).length, 1);
      expect(out, contains(r'app.alert\("b"\)'));
    });

    test('registerResource adds named entries to the resource dictionary', () {
      final JsPdf pdf = JsPdf();
      pdf.registerResource('Pattern', 'P1', () {
        final int id = pdf.internal.newObject();
        pdf.internal.out('<< /PatternType 2 >>');
        pdf.internal.out('endobj');
        return id;
      });
      final String out = pdf.output() as String;
      final RegExpMatch? m =
          RegExp(r'/Pattern <<\s*/P1 (\d+) 0 R').firstMatch(out);
      expect(m, isNotNull);
      expect(out, contains('${m!.group(1)} 0 obj\n<< /PatternType 2 >>'));
    });

    test('lazy annotations are evaluated at build time', () {
      final JsPdf pdf = JsPdf();
      pdf.internal.pagesContext[1]!.annotations.add(<String, dynamic>{
        'type': 'custom',
        'pdf': () =>
            '<< /Type /Annot /Subtype /Text /P ${pdf.internal.pagesContext[1]!.objId} 0 R >>',
      });
      final String out = pdf.output() as String;
      // jsPDF writes `/Annots [`, one entry per line, then `]`.
      expect(out,
          contains('/Annots [\n<< /Type /Annot /Subtype /Text /P 3 0 R >>\n]'));
    });
  });
}
