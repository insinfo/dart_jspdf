@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

void main() {
  group('Module: Filters', () {
    test('ASCIIHexDecode', () {
      expect(processDataByFilters('61 62 2e6364 65', 'ASCIIHexDecode').data,
          'ab.cde');
      expect(processDataByFilters('61 62 2e6364 657>', 'ASCIIHexDecode').data,
          'ab.cdep');
      expect(processDataByFilters('7>', 'ASCIIHexDecode').data, 'p');
      expect(processDataByFilters('eRROR', 'ASCIIHexDecode').data, '');
    });

    test('ASCIIHexEncode', () {
      expect(processDataByFilters('ab.cde', 'ASCIIHexEncode').data,
          '61622e636465>');
      expect(processDataByFilters('ab.cdep', 'ASCIIHexEncode').data,
          '61622e63646570>');
      expect(processDataByFilters('p', 'ASCIIHexEncode').data, '70>');
    });

    test('ASCII85Encode', () {
      expect(processDataByFilters('Man is distinguished', 'ASCII85Encode').data,
          '9jqo^BlbD-BleB1DJ+*+F(f,q~>');
    });

    test('ASCII85Decode', () {
      expect(processDataByFilters('E,9)oF*2M7/c~>', 'ASCII85Decode').data,
          'pleasure.');
      expect(processDataByFilters('E,9  )oF*2M  7/c~>', 'ASCII85Decode').data,
          'pleasure.');
    });

    test('Invalid', () {
      expect(
          () =>
              processDataByFilters('Man is distinguished', <String>['invalid']),
          throwsA(predicate((Object? e) =>
              e is ArgumentError &&
              e.message == 'The filter: "invalid" is not implemented')));
    });

    test('FlateEncode', () {
      expect(
          processDataByFilters('Man is distinguished',
              <String>['FlateEncode', 'ASCIIHexEncode']).data,
          '789cf34dcc53c82c5648c92c2ec9cc4b2fcd2cce484d01004c9c07ad>');
    });
  });
}
