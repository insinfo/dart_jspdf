import 'dart:math';
import 'dart:typed_data';

import 'package:jspdf/src/libs/deflate.dart';
import 'package:jspdf/src/libs/zlib.dart';
import 'package:test/test.dart';

/// Web-safe tests for the pure Dart DEFLATE encoder (run on VM and Chrome).
void main() {
  final Random random = Random(42);

  Uint8List randomBytes(int n) =>
      Uint8List.fromList(List<int>.generate(n, (_) => random.nextInt(256)));

  Uint8List pdfLikeText(int lines) {
    final StringBuffer sb = StringBuffer();
    for (int i = 0; i < lines; i++) {
      sb.writeln(
          'BT /F1 12 Tf ${i * 1.5} ${800 - i} Td (Linha $i do PDF) Tj ET');
      sb.writeln('${i % 7} ${i % 13} 100 20 re f');
    }
    return Uint8List.fromList(sb.toString().codeUnits);
  }

  final Map<String, Uint8List> samples = <String, Uint8List>{
    'empty': Uint8List(0),
    'one byte': Uint8List.fromList(<int>[7]),
    'two bytes': Uint8List.fromList(<int>[1, 2]),
    'run of zeros': Uint8List(100000),
    'random 70k': randomBytes(70000),
    'pdf text': pdfLikeText(4000),
    'abcabc pattern': Uint8List.fromList(
        List<int>.generate(50000, (int i) => 'abcdefgh'.codeUnitAt(i % 7))),
    'match at end': Uint8List.fromList(<int>[
      ...'xyzxyzxyz'.codeUnits,
      ...'hello hello hello'.codeUnits,
    ]),
  };

  for (final MapEntry<String, Uint8List> sample in samples.entries) {
    for (final int level in <int>[0, 1, 4, 6, 9]) {
      test('roundtrip ${sample.key} level $level', () {
        final Uint8List encoded = zlibEncode(sample.value, level: level);
        expect(((encoded[0] << 8) | encoded[1]) % 31, 0);
        expect(zlibDecode(encoded), sample.value);
      });
    }
  }

  test('compresses repetitive PDF content substantially', () {
    final Uint8List data = pdfLikeText(4000);
    final Uint8List encoded = zlibEncode(data);
    expect(encoded.length, lessThan(data.length ~/ 5));
  });

  test('random data falls back to stored blocks (bounded overhead)', () {
    final Uint8List data = randomBytes(200000);
    final Uint8List raw = deflateRaw(data);
    expect(raw.length, lessThan(data.length + data.length ~/ 500 + 64));
  });

  test('ZLibCodec.encode now produces compressed output', () {
    final Uint8List data = Uint8List(10000);
    final Uint8List encoded = ZLibCodec().encode(data);
    expect(encoded.length, lessThan(200));
    expect(ZLibCodec().decode(encoded), data);
  });
}
