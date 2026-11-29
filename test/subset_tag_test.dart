@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

String _b64(String path) => base64.encode(File(path).readAsBytesSync());

const String _dir = 'test/upstream/reference/fonts/Roboto';

List<String> _tags(String pdf) => RegExp(r'/BaseFont /([A-Z]{6})\+Roboto')
    .allMatches(pdf)
    .map((RegExpMatch m) => m[1]!)
    .toSet()
    .toList();

String _twoVariants() {
  final JsPdf doc = JsPdf()
    ..addFileToVFS('Roboto-Regular.ttf', _b64('$_dir/Roboto-Regular.ttf'))
    ..addFont('Roboto-Regular.ttf', 'Roboto')
    ..addFileToVFS('Roboto-Bold.ttf', _b64('$_dir/Roboto-Bold.ttf'))
    ..addFont('Roboto-Bold.ttf', 'Roboto', fontWeight: 'bold')
    ..setFont('Roboto', fontStyle: 'normal')
    ..text('nome', 10, 10)
    ..setFont('Roboto', fontStyle: 'bold')
    ..text('nome', 10, 20);
  return doc.output() as String;
}

void main() {
  test('variants of one family with the same glyphs get distinct tags', () {
    // PDF 32000-1 9.6.4: different subsets must have different tags.
    final List<String> tags = _twoVariants()
        .split('\n')
        .where((String l) => l.startsWith('/BaseFont /'))
        .expand(_tags)
        .toSet()
        .toList();
    expect(tags, hasLength(2));
  });

  test('tags are deterministic', () {
    expect(_tags(_twoVariants()), _tags(_twoVariants()));
  });
}
