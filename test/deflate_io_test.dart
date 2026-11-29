@TestOn('vm')
library;

import 'dart:io' as io;
import 'dart:math';
import 'dart:typed_data';

import 'package:jspdf/src/libs/zlib.dart';
import 'package:test/test.dart';

/// Cross-checks the pure Dart encoder against the platform zlib decoder.
void main() {
  test('platform zlib decodes the pure Dart encoder output', () {
    final Random random = Random(7);
    for (int round = 0; round < 40; round++) {
      final int n = random.nextInt(120000);
      final int alphabet = 1 + random.nextInt(255);
      final Uint8List data = Uint8List.fromList(
          List<int>.generate(n, (_) => random.nextInt(alphabet)));
      for (final int level in <int>[1, 6, 9]) {
        final Uint8List encoded = zlibEncode(data, level: level);
        expect(io.ZLibCodec().decode(encoded), data,
            reason: 'round $round n=$n alphabet=$alphabet level=$level');
      }
    }
  });

  test('pure Dart encoder is competitive with platform zlib', () {
    final Uint8List data =
        Uint8List.fromList(io.File('lib/src/jspdf.dart').readAsBytesSync());
    final int ours = zlibEncode(data, level: 6).length;
    final int platform = io.ZLibCodec(level: 6).encode(data).length;
    expect(ours, lessThan(platform * 1.25));
  });
}
