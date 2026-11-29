// Port of jsPDF test/utils/compare.js.
//
// The upstream specs (test/specs/*.spec.js) are ported to
// test/upstream/*_test.dart. They compare the generated PDF line by line with
// the reference PDFs of jsPDF (test/upstream/reference/), after resetting the
// creation date, the file ID and the producer.
library;

import 'dart:typed_data';

import 'package:test/test.dart';

import 'resource_loader.dart';

/// Directory of the reference files (copied from jsPDF test/reference).
const String referenceDir = 'test/upstream/reference';

/// Root of the upstream test files: jsPDF's `loadBinaryResource(
/// "reference/x.ttf")` reads `test/upstream/reference/x.ttf`.
const String upstreamDir = 'test/upstream';

/// Reads `test/upstream/<path>` (e.g. `reference/Amiri-Regular.ttf`) as a
/// binary (latin1) string, like `loadBinaryResource(url, true)` in jsPDF.
String loadBinaryResource(String path) =>
    String.fromCharCodes(loadBinaryBytes(path));

/// Reads `test/upstream/<path>` as bytes.
Uint8List loadBinaryBytes(String path) {
  final Uint8List? bytes = readPackageFile('$upstreamDir/$path');
  if (bytes == null) {
    throw StateError("Error loading '$upstreamDir/$path'");
  }
  return bytes;
}

/// Whether `test/upstream/<path>` exists.
bool upstreamFileExists(String path) =>
    readPackageFile('$upstreamDir/$path') != null;

/// jsPDF `resetFile`.
String resetFile(String pdfFile) {
  return pdfFile
      .replaceFirst(RegExp(r'/CreationDate \([^)]+\)'),
          "/CreationDate (D:19871210000000+00'00')")
      .replaceFirst(
          RegExp(r'(/ID \[ (<[0-9a-fA-F]+> ){2}\])'),
          '/ID [ <00000000000000000000000000000000> '
          '<00000000000000000000000000000000> ]')
      .replaceFirst(RegExp(r'/Producer \([^)]+\)'), '/Producer (jsPDF 0.0.0)');
}

String _trim(String s) => s.replaceAll(RegExp(r'^\s+|\s+$'), '');

/// Port of jsPDF `comparePdf(actual, expectedFile, suite)`.
///
/// Set the environment variable `JSPDF_WRITE_ACTUAL=1` to write the actual
/// output next to the reference as `<name>.actual.pdf` (for debugging).
void comparePdf(String actual, String expectedFile, [String? suite]) {
  if (!upstreamFileExists('reference/$expectedFile')) {
    fail("Error loading 'reference/$expectedFile'");
  }
  final String expected =
      resetFile(_trim(loadBinaryResource('reference/$expectedFile')));
  final String got = resetFile(_trim(actual));
  if (environmentVariable('JSPDF_WRITE_ACTUAL') == '1' && got != expected) {
    writeActualOutput(
        expectedFile, got.codeUnits.map((int c) => c & 0xff).toList());
  }
  final List<String> a = got.replaceAll('\r', '').split('\n');
  final List<String> e = expected.replaceAll('\r', '').split('\n');
  if (_listEquals(a, e)) {
    return;
  }
  fail('reference/$expectedFile differs '
      '(${a.length} lines, expected ${e.length}):\n${_diff(a, e)}');
}

bool _listEquals(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// First differences, as `line: -expected / +actual`.
String _diff(List<String> actual, List<String> expected, {int max = 12}) {
  String clip(String s) => s.length > 160 ? '${s.substring(0, 160)}...' : s;
  final StringBuffer out = StringBuffer();
  int shown = 0;
  final int n =
      actual.length > expected.length ? actual.length : expected.length;
  for (int i = 0; i < n && shown < max; i++) {
    final String? a = i < actual.length ? actual[i] : null;
    final String? e = i < expected.length ? expected[i] : null;
    if (a == e) continue;
    out
      ..writeln('  ${i + 1}: - ${e == null ? '<none>' : clip(e)}')
      ..writeln('  ${i + 1}: + ${a == null ? '<none>' : clip(a)}');
    shown++;
  }
  return out.toString();
}
