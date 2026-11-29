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
  String expected =
      resetFile(_trim(loadBinaryResource('reference/$expectedFile')));
  String got = resetFile(_trim(actual));
  final String untagged = untagFontSubsets(got);
  if (untagged != got) {
    // Intentional difference: the port names embedded font subsets with a
    // tag (`ABCDEF+Name`, PDF 32000-1 9.6.4), which jsPDF omits. The tag is
    // removed, and the xref offsets (shifted by 7 bytes per name) are
    // checked on the actual file and then masked.
    expectValidXref(got);
    got = _maskXref(untagged);
    expected = _maskXref(expected);
  }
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

final RegExp _subsetTag = RegExp(r'(/(?:FontName|BaseFont) ?/)[A-Z]{6}\+');

/// Removes the subset tags of font names (`/BaseFont /ABCDEF+Name`).
String untagFontSubsets(String pdf) =>
    pdf.replaceAllMapped(_subsetTag, (Match m) => m[1]!);

String _maskXref(String pdf) => pdf
    .replaceAll(RegExp(r'^\d{10} 00000 n ?$', multiLine: true), '<offset> n')
    .replaceAll(RegExp(r'startxref\r?\n\d+'), 'startxref\n<offset>');

/// Every in-use xref entry of [pdf] points at its `n 0 obj` line.
void expectValidXref(String pdf) {
  final int xref = pdf.lastIndexOf('\nxref\n');
  expect(xref, greaterThan(0), reason: 'xref table');
  final List<String> lines = pdf.substring(xref + 1).split('\n');
  final List<String> range = lines[1].split(' ');
  final int first = int.parse(range[0]);
  final int count = int.parse(range[1]);
  for (int i = 0; i < count; i++) {
    final String entry = lines[2 + i];
    if (!entry.contains(' n')) continue;
    final int offset = int.parse(entry.substring(0, 10));
    expect(pdf.startsWith('${first + i} 0 obj', offset), isTrue,
        reason: 'xref entry ${first + i} at $offset');
  }
  final int startxref =
      int.parse(RegExp(r'startxref\r?\n(\d+)').firstMatch(pdf)!.group(1)!);
  expect(startxref, xref + 1, reason: 'startxref');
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
