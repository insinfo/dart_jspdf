// comparePdf variant for PDFs with Flate-compressed streams.
//
// jsPDF compresses with pako/fflate; the Dart port uses its own DEFLATE
// encoder, so the compressed bytes (and therefore /Length values and xref
// offsets) legitimately differ while the decoded content is identical. This
// helper decodes the streams of both files (ASCIIHexDecode and FlateDecode
// filter chains), writes the decoded bytes as hex lines, masks /Length,
// xref offsets and startxref, and compares the result line by line.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

import 'compare.dart';

/// Transforms the decoded bytes of a stream whose dictionary is [dict].
typedef StreamTransform = Uint8List Function(String dict, Uint8List data);

/// Like [comparePdf], but compares the decoded content of the
/// ASCIIHexDecode/FlateDecode streams instead of their encoded bytes.
///
/// [transformExpected] / [transformActual] may rewrite decoded streams
/// before the comparison (see [unpredict16BitSwap]).
void comparePdfInflated(String actual, String expectedFile,
    {StreamTransform? transformExpected, StreamTransform? transformActual}) {
  final File file = File('$referenceDir/$expectedFile');
  if (!file.existsSync()) {
    fail("Error loading 'reference/$expectedFile'");
  }
  final List<String> e = _normalize(
      loadBinaryResource('reference/$expectedFile'), transformExpected);
  final List<String> a = _normalize(actual, transformActual);
  final StringBuffer diff = StringBuffer();
  int shown = 0;
  final int n = a.length > e.length ? a.length : e.length;
  for (int i = 0; i < n && shown < 12; i++) {
    final String? x = i < a.length ? a[i] : null;
    final String? y = i < e.length ? e[i] : null;
    if (x == y) continue;
    String clip(String? s) => s == null
        ? '<none>'
        : s.length > 160
            ? '${s.substring(0, 160)}...'
            : s;
    diff
      ..writeln('  ${i + 1}: - ${clip(y)}')
      ..writeln('  ${i + 1}: + ${clip(x)}');
    shown++;
  }
  if (shown > 0) {
    fail('reference/$expectedFile differs after decoding the streams '
        '(${a.length} lines, expected ${e.length}):\n$diff');
  }
}

List<String> _normalize(String pdf, StreamTransform? transform) {
  final String text = resetFile(pdf.replaceAll(RegExp(r'^\s+|\s+$'), ''));
  final StringBuffer out = StringBuffer();
  int last = 0;
  for (final _Stream m in _allStreams(text)) {
    out.write(text.substring(last, m.dictStart));
    final String dict = m.dict;
    Uint8List data =
        Uint8List.fromList(m.data.codeUnits.map((int c) => c & 0xff).toList());
    final List<String> filters = _filters(dict);
    final List<String> remaining = <String>[];
    for (final String f in filters) {
      if (remaining.isEmpty && f == 'ASCIIHexDecode') {
        data = _asciiHexDecode(data);
      } else if (remaining.isEmpty && f == 'FlateDecode') {
        data = Uint8List.fromList(ZLibDecoder().convert(data));
      } else {
        remaining.add(f);
      }
    }
    // Fully decoded (or unfiltered) streams are compared as hex lines.
    final bool decoded = remaining.isEmpty;
    if (decoded && transform != null) {
      data = transform(dict, data);
    }
    out
      ..write(decoded
          ? dict.replaceAll(RegExp(r'/Length \d+'), '/Length <n>')
          : dict)
      ..write('\nstream\n');
    if (decoded) {
      out.write('<decoded ${data.length} bytes>');
      for (int i = 0; i < data.length; i += 64) {
        out.write('\n');
        final int end = i + 64 > data.length ? data.length : i + 64;
        for (final int b in data.sublist(i, end)) {
          out.write(b.toRadixString(16).padLeft(2, '0'));
        }
      }
    } else {
      out.write(m.data);
    }
    out.write('\nendstream');
    last = m.end;
  }
  out.write(text.substring(last));
  return out
      .toString()
      .replaceAll(RegExp(r'^\d{10} \d{5} n ?$', multiLine: true), '<offset> n')
      .replaceAll(RegExp(r'startxref\r?\n\d+'), 'startxref\n<n>')
      .replaceAll('\r', '')
      .split('\n');
}

class _Stream {
  _Stream(this.dictStart, this.dict, this.data, this.end);
  final int dictStart;
  final String dict;
  final String data;
  final int end;
}

/// The streams of [text]: the dictionary is the text between `obj` and
/// `stream`, the data the text between `stream` and the next `endstream`
/// preceded by the stream `/Length`.
Iterable<_Stream> _allStreams(String text) sync* {
  int from = 0;
  while (true) {
    final int streamStart = text.indexOf('\nstream\n', from);
    if (streamStart < 0) return;
    final int dictStart = text.lastIndexOf(' obj\n', streamStart) + 5;
    final String dict = text.substring(dictStart, streamStart);
    final int dataStart = streamStart + '\nstream\n'.length;
    final RegExpMatch? length = RegExp(r'/Length (\d+)').firstMatch(dict);
    int dataEnd = -1;
    if (length != null) {
      final int candidate = dataStart + int.parse(length.group(1)!);
      if (text.startsWith('\nendstream', candidate)) {
        dataEnd = candidate;
      }
    }
    if (dataEnd < 0) {
      dataEnd = text.indexOf('\nendstream', dataStart);
    }
    if (dataEnd < 0) return;
    final int end = dataEnd + '\nendstream'.length;
    yield _Stream(dictStart, dict, text.substring(dataStart, dataEnd), end);
    from = end;
  }
}

List<String> _filters(String dict) {
  final RegExpMatch? m =
      RegExp(r'/Filter\s*(\[[^\]]*\]|/[A-Za-z0-9]+)').firstMatch(dict);
  if (m == null) return const <String>[];
  return RegExp(r'/([A-Za-z0-9]+)')
      .allMatches(m.group(1)!)
      .map((RegExpMatch f) => f.group(1)!)
      .toList();
}

Uint8List _asciiHexDecode(Uint8List data) {
  final String s =
      String.fromCharCodes(data).replaceAll(RegExp(r'\s'), '').split('>').first;
  final String hex = s.length.isOdd ? '${s}0' : s;
  final Uint8List out = Uint8List(hex.length ~/ 2);
  for (int i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

/// Undoes the PNG predictor (DecodeParms `/Predictor >= 10`) of a decoded
/// image stream, returning the raw samples.
Uint8List unpredict(String dict, Uint8List data) {
  int param(String name, int fallback) {
    final RegExpMatch? m = RegExp('/$name (\\d+)').firstMatch(dict);
    return m == null ? fallback : int.parse(m.group(1)!);
  }

  final RegExpMatch? p = RegExp(r'/Predictor (\d+)').firstMatch(dict);
  if (p == null || int.parse(p.group(1)!) < 10) {
    return data;
  }
  final int colors = param('Colors', 1);
  final int bpc = param('BitsPerComponent', 8);
  final int columns = param('Columns', 1);
  final int bpp = (colors * bpc / 8).ceil();
  final int rowLength = (columns * colors * bpc / 8).ceil();
  final int rows = data.length ~/ (rowLength + 1);
  final Uint8List out = Uint8List(rows * rowLength);
  for (int r = 0; r < rows; r++) {
    final int type = data[r * (rowLength + 1)];
    for (int i = 0; i < rowLength; i++) {
      final int x = data[r * (rowLength + 1) + 1 + i];
      final int left = i >= bpp ? out[r * rowLength + i - bpp] : 0;
      final int up = r > 0 ? out[(r - 1) * rowLength + i] : 0;
      final int upLeft =
          r > 0 && i >= bpp ? out[(r - 1) * rowLength + i - bpp] : 0;
      int v;
      switch (type) {
        case 1:
          v = x + left;
        case 2:
          v = x + up;
        case 3:
          v = x + ((left + up) >> 1);
        case 4:
          final int pa = (up - upLeft).abs();
          final int pb = (left - upLeft).abs();
          final int pc = (left + up - upLeft - upLeft).abs();
          v = x +
              (pa <= pb && pa <= pc
                  ? left
                  : pb <= pc
                      ? up
                      : upLeft);
        default:
          v = x;
      }
      out[r * rowLength + i] = v & 0xff;
    }
  }
  return out;
}

/// For 16-bit images (`/BitsPerComponent 16`): undoes the PNG predictor and
/// swaps the two bytes of every sample.
///
/// jsPDF's processAlphaPNG reads fast-png's `Uint16Array` through a
/// big-endian `DataView` of its (little-endian) buffer, so the reference
/// PDFs of 16-bit PNGs with an alpha channel contain byte-swapped samples.
/// The Dart port writes the correct (big-endian) samples, so the reference
/// is swapped back before comparing.
Uint8List unpredict16BitSwap(String dict, Uint8List data) {
  if (!dict.contains('/BitsPerComponent 16')) {
    return data;
  }
  final Uint8List raw = unpredict(dict, data);
  final Uint8List out = Uint8List.fromList(raw);
  for (int i = 0; i + 1 < out.length; i += 2) {
    out[i] = raw[i + 1];
    out[i + 1] = raw[i];
  }
  return out;
}

/// For 16-bit images: undoes the PNG predictor (the counterpart of
/// [unpredict16BitSwap] for the actual PDF).
Uint8List unpredict16Bit(String dict, Uint8List data) =>
    dict.contains('/BitsPerComponent 16') ? unpredict(dict, data) : data;
