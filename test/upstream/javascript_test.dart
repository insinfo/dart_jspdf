// Port of jsPDF test/specs/javascript.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

void main() {
  group('Module: JavaScript', () {
    test('should correctly escape parentheses in addJS', () {
      final JsPdf doc = JsPdf();
      doc.addJS("alert('Hello (world)');");
      final String output = doc.output() as String;
      expect(output, contains(r"/JS (alert\('Hello \(world\)'\);)"));
    });

    test('should correctly escape nested parentheses in addJS', () {
      final JsPdf doc = JsPdf();
      doc.addJS("function test() { alert('((nested))'); }");
      final String output = doc.output() as String;
      expect(output,
          contains(r"/JS (function test\(\) { alert\('\(\(nested\)\)'\); })"));
    });

    test('should not double-escape parentheses in addJS', () {
      final JsPdf doc = JsPdf();
      doc.addJS(r"alert('Hello \(world\)');");
      final String output = doc.output() as String;
      expect(output, contains(r"/JS (alert\('Hello \(world\)'\);)"));
    });

    test('should not double-escape parentheses at the start in addJS', () {
      final JsPdf doc = JsPdf();
      doc.addJS(r'\(');
      final String output = doc.output() as String;
      expect(output, contains(r'/JS (\()'));
    });

    test('should escape parentheses at the start in addJS', () {
      final JsPdf doc = JsPdf();
      doc.addJS('(');
      final String output = doc.output() as String;
      expect(output, contains(r'/JS (\()'));
    });

    test('should escape parentheses after escaped backslash in addJS', () {
      final JsPdf doc = JsPdf();
      doc.addJS(r'\\(\\)');
      final String output = doc.output() as String;

      expect(output, contains(r'/JS (\\\(\\\))'));
    });
  });
}
