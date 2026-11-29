// Port of jsPDF test/specs/cell.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

List<Map<String, dynamic>> _generateData(int amount) {
  final List<Map<String, dynamic>> result = <Map<String, dynamic>>[];
  final Map<String, dynamic> data = <String, dynamic>{
    'coin': '100',
    'game_group': 'GameGroup',
    'game_name': 'XPTO2',
    'game_version': '25',
    'machine': '20485861',
    'vlt': '0',
  };
  for (int i = 0; i < amount; i += 1) {
    result.add(data);
  }
  return result;
}

List<TableColumn> _createHeaders(List<String> keys) => keys
    .map(
      (String key) => TableColumn(
        name: key,
        prompt: key,
        width: 65,
        align: CellAlign.center,
        padding: 0,
      ),
    )
    .toList();

const List<String> _headerNames = <String>[
  'coin',
  'game_group',
  'game_name',
  'game_version',
  'machine',
  'vlt',
];

JsPdf _landscapeDoc() => JsPdf(
      const JsPdfOptions(
        putOnlyUsedFonts: true,
        orientation: 'landscape',
        floatPrecision: 2,
      ),
    );

void main() {
  group('Module: Cell', () {
    test('getTextDimensions', () {
      final JsPdf doc =
          JsPdf(const JsPdfOptions(orientation: 'p', unit: 'pt', format: 'a4'));
      expect(
        doc.getTextDimensions(doc.splitTextToSize('Octocat loves jsPDF', 50)).w,
        43.35999999999999,
      );
      expect(
        doc.getTextDimensions(doc.splitTextToSize('Octocat loves jsPDF', 50)).h,
        71.19999999999999,
      );
      expect(
          doc.getTextDimensions('Octocat loves jsPDF').w, 144.48000000000002);
      expect(doc.getTextDimensions('Octocat loves jsPDF').h, 16);
      expect(
        doc.getTextDimensions('Octocat loves jsPDF', maxWidth: 150).w,
        144.48000000000002,
      );
      expect(
        doc.getTextDimensions('Octocat loves jsPDF', maxWidth: 150).h,
        16,
      );
      expect(
        doc.getTextDimensions('Octocat loves jsPDF', maxWidth: 100).h,
        34.4,
      );
      expect(
        doc.getTextDimensions('Octocat loves jsPDF', maxWidth: 100).w,
        96.64000000000001,
      );
      expect(
        doc
            .getTextDimensions(
              'Octocat loves jsPDF\njsPDF loves Octocat',
              maxWidth: 100,
            )
            .h,
        71.19999999999999,
      );
      expect(
        doc
            .getTextDimensions(
              'Octocat loves jsPDF\njsPDF loves Octocat',
              maxWidth: 100,
            )
            .w,
        96.64000000000001,
      );
      expect(doc.getTextDimensions('').w, 0);
      expect(doc.getTextDimensions('').h, 0);
      expect(doc.getTextDimensions(<String>['']).w, 0);
      expect(doc.getTextDimensions(<String>['']).h, 0);
      expect(
        () => doc.getTextDimensions(null),
        throwsA(
          isA<ArgumentError>().having(
            (ArgumentError e) => e.message,
            'message',
            'getTextDimensions expects text-parameter to be of type String or '
                'type Number or an Array of Strings.',
          ),
        ),
      );
    });

    final List<TableColumn> header = _createHeaders(_headerNames);

    test('table with CellConfig[]', () {
      final JsPdf doc = _landscapeDoc();
      doc.table(1, 1, _generateData(100), header);
      comparePdf(doc.output() as String, 'table.pdf');
    });

    test('table with string[] and without autoSize', () {
      final JsPdf doc = _landscapeDoc();
      doc.table(1, 1, _generateData(100), _headerNames);
      comparePdf(doc.output() as String, 'table-autoSize-headerNames.pdf');
    });

    test('table with string[] and autoSize', () {
      final JsPdf doc = _landscapeDoc();
      doc.table(
        1,
        1,
        _generateData(100),
        _headerNames,
        const TableConfig(autoSize: true),
      );
      comparePdf(doc.output() as String, 'table-autoSize-headerNames.pdf');
    });

    test('table-autoSize', () {
      final JsPdf doc = _landscapeDoc();
      doc.table(
        1,
        1,
        _generateData(100),
        header,
        const TableConfig(autoSize: true),
      );
      comparePdf(doc.output() as String, 'table-autoSize.pdf');
    });

    test('table-formatted', () {
      final JsPdf doc = _landscapeDoc();
      doc.table(
        1,
        1,
        _generateData(100),
        header,
        TableConfig(
          rowStart: (Map<String, dynamic> e, JsPdf docInstance) {
            // docInstance equal to doc
            final int row = e['row'] as int;
            if (17 < row && row < 36) {
              docInstance.setTextColor(255, 0, 0);
            } else {
              docInstance.setTextColor(0, 0, 0);
            }
          },
          cellStart: (Map<String, dynamic> e, JsPdf docInstance) {
            // docInstance equal to doc
            if (e['row'] == 27 && e['col'] == 3) {
              docInstance.setFont(null, fontStyle: 'bold');
            } else {
              docInstance.setFont(null, fontStyle: 'normal');
            }
          },
        ),
      );
      comparePdf(doc.output() as String, 'table-formatted.pdf');
    });

    test('table error handling', () {
      final JsPdf doc = JsPdf(
        const JsPdfOptions(putOnlyUsedFonts: true, orientation: 'landscape'),
      );
      // JS passes `undefined` as data; the Dart parameter is a non-nullable
      // list, so the equivalent "no data" input is an empty list.
      expect(
        () => doc.table(
          1,
          1,
          <Map<String, dynamic>>[],
          header,
          const TableConfig(autoSize: true),
        ),
        throwsA(
          isA<ArgumentError>().having(
            (ArgumentError e) => e.message,
            'message',
            'No data for PDF table.',
          ),
        ),
      );
      expect(
        () => doc.printHeaderRow(1, false),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            'Property tableHeaderRow does not exist.',
          ),
        ),
      );
    });
  });
}
