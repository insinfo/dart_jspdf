// Object-by-object comparison of a PDF with a jsPDF reference, for the
// cases where the Dart port intentionally differs from jsPDF (see
// [comparePdfObjects]).
@TestOn('vm')
library;

import 'package:test/test.dart';

import 'compare.dart';

/// Decides whether an actual line that differs from the reference is an
/// accepted, intentional difference. [expected] is `null` when the actual
/// object has an extra line.
typedef AllowedDifference = bool Function(String? expected, String actual);

/// Body lines of every `n 0 obj ... endobj`, by object number, plus the
/// trailer dictionary under key `-1`.
Map<int, List<String>> _objects(String pdf) {
  final Map<int, List<String>> out = <int, List<String>>{};
  final List<String> lines = pdf.replaceAll('\r', '').split('\n');
  int? current;
  List<String> body = <String>[];
  for (int i = 0; i < lines.length; i++) {
    final String line = lines[i];
    final RegExpMatch? start = RegExp(r'^(\d+) 0 obj$').firstMatch(line);
    if (current == null && start != null) {
      current = int.parse(start.group(1)!);
      body = <String>[];
    } else if (current != null && line == 'endobj') {
      out[current] = body;
      current = null;
    } else if (current != null) {
      body.add(line);
    } else if (line == 'trailer') {
      final List<String> trailer = <String>[];
      for (int j = i + 1; j < lines.length && lines[j] != 'startxref'; j++) {
        trailer.add(lines[j]);
      }
      out[-1] = trailer;
      break;
    }
  }
  return out;
}

/// Compares [actual] with `reference/<expectedFile>` object by object (the
/// object order in the file and the xref offsets are ignored): both must
/// have the same objects, and every line must match unless [allowed]
/// accepts the difference. Lines are aligned by skipping accepted extra
/// actual lines.
void comparePdfObjects(String actual, String expectedFile,
    {required AllowedDifference allowed}) {
  final Map<int, List<String>> e =
      _objects(resetFile(loadBinaryResource('reference/$expectedFile').trim()));
  final Map<int, List<String>> a = _objects(resetFile(actual.trim()));
  expect(a.keys.toSet(), e.keys.toSet(),
      reason: 'object numbers of reference/$expectedFile');
  for (final int n in e.keys) {
    final List<String> exp = e[n]!;
    final List<String> act = a[n]!;
    int i = 0;
    int j = 0;
    while (i < exp.length || j < act.length) {
      if (i < exp.length && j < act.length && exp[i] == act[j]) {
        i++;
        j++;
      } else if (j < act.length && allowed(null, act[j])) {
        j++; // accepted extra line
      } else if (i < exp.length && j < act.length && allowed(exp[i], act[j])) {
        i++;
        j++; // accepted changed line
      } else {
        fail('reference/$expectedFile, object ${n == -1 ? 'trailer' : n}: '
            'expected ${i < exp.length ? exp[i] : '<end>'}, '
            'got ${j < act.length ? act[j] : '<end>'}');
      }
    }
  }
}

final RegExp _refs = RegExp(r'(\d+) 0 R');

/// Intentional AcroForm differences of the Dart port (PDF specification
/// 12.7.3): the `/AcroForm` dictionary has a default `/DA` and the `/DR`
/// fonts, text fields keep their `/DA`, and `/Fields` lists only root
/// fields (jsPDF also lists radio-group kids).
bool acroFormDifference(String? expected, String actual) {
  if (expected == null) {
    return actual.startsWith('/DA (') || actual.startsWith('/DR << /Font <<');
  }
  if (expected.startsWith('/Fields [') && actual.startsWith('/Fields [')) {
    final Set<String> exp =
        _refs.allMatches(expected).map((RegExpMatch m) => m[1]!).toSet();
    final Set<String> act =
        _refs.allMatches(actual).map((RegExpMatch m) => m[1]!).toSet();
    return act.isNotEmpty && exp.containsAll(act);
  }
  return false;
}
