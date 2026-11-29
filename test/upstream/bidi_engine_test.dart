// Port of jsPDF test/specs/bidiEngine.spec.js.
//
// `new jsPDF.__bidiEngine__(options)` is [BidiEngine]. As in the original,
// the `options` object is shared (and mutated) across the specs, so they
// must run in order.
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

void main() {
  group('Lib: Bidi Engine', () {
    Map<String, Object?> options = <String, Object?>{
      'isInputVisual': true,
      'isSymmetricSwapping': true,
      'isInputRtl': false,
      'isOutputRtl': false,
    };
    const String sourceString = 'a(b)cא<ו>ת& 123';
    late BidiEngine bidiEngine;
    setUpAll(() {
      bidiEngine = BidiEngine(options);
    });

    test('Visual left-to-right ->Logical left-to-right conversion', () {
      final Map<String, Object?> options = <String, Object?>{
        'isInputVisual': true,
        'isSymmetricSwapping': true,
        'isInputRtl': false,
        'isOutputRtl': false,
      };
      final List<int> levels = <int>[], sourceToTargetMap = <int>[];

      bidiEngine.setOptions(options);
      final String reorderedString = bidiEngine.doBidiReorder(
        sourceString,
        sourceToTargetMap,
        levels,
      );
      expect(reorderedString, equals('a(b)c123 &ת<ו>א'));
      expect(
        sourceToTargetMap,
        equals(<int>[0, 1, 2, 3, 4, 12, 13, 14, 11, 10, 9, 8, 7, 6, 5]),
      );
      expect(
        levels,
        equals(<int>[0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2]),
      );
    });

    test('Logical right-to-left -> Visual left-to-right conversion', () {
      final List<int> levels = <int>[], sourceToTargetMap = <int>[];
      options = <String, Object?>{};
      options['isOutputVisual'] = true;
      options['isInputRtl'] = true;
      options['isOutputRtl'] = false;
      options['isSymmetricSwapping'] = true;
      bidiEngine.setOptions(options);

      final String reorderedString = bidiEngine.doBidiReorder(
        sourceString,
        sourceToTargetMap,
        levels,
      );
      expect(reorderedString, equals('123 &ת<ו>אa(b)c'));
      expect(
        sourceToTargetMap,
        equals(<int>[12, 13, 14, 11, 10, 9, 8, 7, 6, 5, 0, 1, 2, 3, 4]),
      );
      expect(
        levels,
        equals(<int>[2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2]),
      );
    });

    test('Logical left-to-right -> Logical right-to-left conversion', () {
      final List<int> levels = <int>[], sourceToTargetMap = <int>[];

      options['isInputVisual'] = options['isOutputVisual'] = false;
      options['isInputRtl'] = false;
      options['isOutputRtl'] = true;
      options['isSymmetricSwapping'] = false;
      bidiEngine.setOptions(options);

      final String reorderedString = bidiEngine.doBidiReorder(
        sourceString,
        sourceToTargetMap,
        levels,
      );
      expect(reorderedString, equals('א<ו>ת& a(b)c123'));
      expect(
        sourceToTargetMap,
        equals(<int>[5, 6, 7, 8, 9, 10, 11, 0, 1, 2, 3, 4, 12, 13, 14]),
      );
      expect(
        levels,
        equals(<int>[1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2]),
      );
    });

    test('Logical right-to-left -> Logical  left-to-right conversion', () {
      final List<int> levels = <int>[], sourceToTargetMap = <int>[];

      options['isInputVisual'] = options['isOutputVisual'] = false;
      options['isInputRtl'] = true;
      options['isOutputRtl'] = false;
      options['isSymmetricSwapping'] = false;
      bidiEngine.setOptions(options);

      final String reorderedString = bidiEngine.doBidiReorder(
        sourceString,
        sourceToTargetMap,
        levels,
      );
      expect(reorderedString, equals('123 &א<ו>תa(b)c'));
      expect(
        sourceToTargetMap,
        equals(<int>[12, 13, 14, 11, 10, 5, 6, 7, 8, 9, 0, 1, 2, 3, 4]),
      );
      expect(
        levels,
        equals(<int>[0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0]),
      );
    });

    test('Visual right-to-left -> Visual left-to-right conversion', () {
      final List<int> levels = <int>[], sourceToTargetMap = <int>[];

      options['isInputVisual'] = options['isOutputVisual'] = true;
      options['isInputRtl'] = true;
      options['isOutputRtl'] = false;
      options['isSymmetricSwapping'] = false;
      bidiEngine.setOptions(options);

      final String reorderedString = bidiEngine.doBidiReorder(
        sourceString,
        sourceToTargetMap,
        levels,
      );
      expect(reorderedString, equals('321 &ת>ו<אc)b(a'));
      expect(
        sourceToTargetMap,
        equals(<int>[14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0]),
      );
      expect(
        levels,
        equals(<int>[2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2]),
      );
    });

    test('Logical contextual -> Visual right-to-left conversion', () {
      final List<int> levels = <int>[], sourceToTargetMap = <int>[];

      options = <String, Object?>{};
      options['isInputVisual'] = false;
      options['isOutputVisual'] = true;
      options['isOutputRtl'] = true;
      options['isSymmetricSwapping'] = true;
      bidiEngine.setOptions(options);

      final String reorderedString = bidiEngine.doBidiReorder(
        'ת<ו>אa)b(c',
        sourceToTargetMap,
        levels,
      );
      expect(reorderedString, equals('ת>ו<אc(b)a'));
      expect(
        sourceToTargetMap,
        equals(<int>[0, 1, 2, 3, 4, 9, 8, 7, 6, 5]),
      );
      expect(levels, equals(<int>[1, 1, 1, 1, 1, 2, 2, 2, 2, 2]));
    });

    test('Logical left-to-right -> Visual right-to-left conversion', () {
      final List<int> levels = <int>[], sourceToTargetMap = <int>[];

      options['isInputVisual'] = false;
      options['isOutputVisual'] = true;
      options['isInputRtl'] = false;
      options['isOutputRtl'] = true;
      options['isSymmetricSwapping'] = true;
      bidiEngine.setOptions(options);

      final String reorderedString = bidiEngine.doBidiReorder(
        sourceString,
        sourceToTargetMap,
        levels,
      );
      expect(reorderedString, equals('א>ו<ת& 321c)b(a'));
      expect(
        sourceToTargetMap,
        equals(<int>[5, 6, 7, 8, 9, 10, 11, 14, 13, 12, 4, 3, 2, 1, 0]),
      );
      expect(
        levels,
        equals(<int>[0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2]),
      );
    });

    test('Visual right-to-left  -> Logical right-to-left conversion', () {
      final List<int> levels = <int>[], sourceToTargetMap = <int>[];

      options['isInputVisual'] = true;
      options['isOutputVisual'] = false;
      options['isOutputRtl'] = options['isInputRtl'] = true;
      options['isSymmetricSwapping'] = true;
      bidiEngine.setOptions(options);

      final String reorderedString = bidiEngine.doBidiReorder(
        sourceString,
        sourceToTargetMap,
        levels,
      );
      expect(reorderedString, equals('c)b(aא>ו<ת& 321'));
      expect(
        sourceToTargetMap,
        equals(<int>[4, 3, 2, 1, 0, 5, 6, 7, 8, 9, 10, 11, 14, 13, 12]),
      );
      expect(
        levels,
        equals(<int>[2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2]),
      );
    });
  });
}
