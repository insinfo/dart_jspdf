import 'dart:convert';
import 'dart:io';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

void main() {
  tearDown(JsPdf.apiEvents.clear);

  test('addFonts api event registers fonts in every new document', () {
    final String roboto =
        base64.encode(File('test/assets/Roboto-Regular.ttf').readAsBytesSync());
    int calls = 0;
    JsPdf.apiEvents
        .add(JsPdfApiEvent('addFonts', (JsPdf doc, List<dynamic> args) {
      calls++;
      final Map<dynamic, dynamic> data = args.single as Map<dynamic, dynamic>;
      expect(data['fonts'], isNotEmpty);
      doc
        ..addFileToVFS('Roboto-Regular.ttf', roboto)
        ..addFont('Roboto-Regular.ttf', 'Roboto');
    }));
    for (int i = 0; i < 2; i++) {
      final JsPdf doc = JsPdf()
        ..setFont('Roboto')
        ..text('Olá', 10, 10);
      expect(doc.getFont().fontName, 'Roboto');
      expect(doc.output() as String,
          matches(RegExp(r'/BaseFont /[A-Z]{6}\+Roboto')));
    }
    expect(calls, 2);
  });

  test('events are subscribed newest first and once is honoured', () {
    final List<String> log = <String>[];
    JsPdf.apiEvents
      ..add(JsPdfApiEvent('addPage', (JsPdf doc, _) => log.add('a')))
      ..add(
          JsPdfApiEvent('addPage', (JsPdf doc, _) => log.add('b'), once: true));
    JsPdf()
      ..addPage()
      ..addPage();
    // The first page is added in the constructor (once → only 'b' there).
    expect(log, <String>['b', 'a', 'a', 'a']);
  });
}
