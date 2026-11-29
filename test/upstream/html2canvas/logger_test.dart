// Port of html2canvas src/core/__tests__/logger.ts.
//
// Upstream spies on `console.info`; the Dart [Html2CanvasLogger] writes to
// its `sink` (`level`, `'<id> <time>ms <message>'`), which is the spy here.
library;

import 'dart:math';

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:test/test.dart';

void main() {
  group('logger', () {
    late List<List<String>> infoSpy;

    setUp(() {
      infoSpy = <List<String>>[];
    });

    void sink(String level, String message) {
      if (level == 'info') infoSpy.add(<String>[level, message]);
    }

    test('should call console.info when logger enabled', () {
      final String id = Random().nextDouble().toString();
      final Html2CanvasLogger logger =
          Html2CanvasLogger(id: id, enabled: true, sink: sink);
      logger.info('testing');
      expect(infoSpy, isNotEmpty);
      expect(
        infoSpy.last.last,
        matches(RegExp('^${RegExp.escape(id)} \\d+ms testing\$')),
      );
    });

    test("shouldn't call console.info when logger disabled", () {
      final String id = Random().nextDouble().toString();
      final Html2CanvasLogger logger =
          Html2CanvasLogger(id: id, enabled: false, sink: sink);
      logger.info('testing');
      expect(infoSpy, isEmpty);
    });
  });
}
