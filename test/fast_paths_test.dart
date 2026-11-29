import 'dart:math';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

/// Characters the BiDi/Arabic fast paths accept, plus a few RTL ones that
/// must take the full algorithm.
const List<int> _ltrPool = <int>[
  0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, //
  0x2c, 0x2d, 0x2e, 0x2f, 0x30, 0x31, 0x39, 0x3a, 0x3c, 0x3e, 0x40, 0x41,
  0x5a, 0x5b, 0x5d, 0x61, 0x7a, 0x7b, 0x7d, 0x09, 0x0a, 0xa0, 0xab, 0xbb,
  0xb2, 0xb3, 0xb9, 0xe7, 0xe9, 0x0391, 0x03c9, 0x0410, 0x044f, 0x0531,
  0x0905, 0x0e01, 0x2014, 0x2018, 0x201c, 0x2026, 0x200e, 0x2039, 0x20ac,
  0x2190, 0x2212, 0x2264, 0x3042, 0x4e2d, 0xac00, 0xff08, 0xff09, 0x00b7,
];
const List<int> _rtlPool = <int>[
  0x05d0,
  0x05ea,
  0x0627,
  0x0644,
  0x0661,
  0x200f
];

String _random(Random r, {bool rtl = false}) {
  final int n = r.nextInt(24);
  return String.fromCharCodes(List<int>.generate(n, (_) {
    if (rtl && r.nextInt(5) == 0) return _rtlPool[r.nextInt(_rtlPool.length)];
    return _ltrPool[r.nextInt(_ltrPool.length)];
  }));
}

void main() {
  test('BiDi fast path equals the full algorithm for LTR-only text', () {
    final Random r = Random(1);
    final List<bool?> values = <bool?>[null, false, true];
    for (int iteration = 0; iteration < 3000; iteration++) {
      final Map<String, Object?> options = <String, Object?>{
        'isInputVisual': values[r.nextInt(3)],
        'isOutputVisual': values[r.nextInt(3)],
        'isInputRtl': values[r.nextInt(2)], // null or false: fast path
        'isOutputRtl': values[r.nextInt(2)],
        'isSymmetricSwapping': values[r.nextInt(3)],
      };
      final String first = _random(r);
      final String second = _random(r, rtl: true);
      final BidiEngine fast = BidiEngine(options);
      final BidiEngine full = BidiEngine(options);
      // A source-to-target map forces the full algorithm.
      expect(fast.doBidiReorder(first), full.doBidiReorder(first, <int>[]),
          reason: '$options ${first.codeUnits}');
      // The contextual direction kept for the next line must match too.
      expect(fast.doBidiReorder(second), full.doBidiReorder(second, <int>[]),
          reason: '$options ${second.codeUnits}');
    }
  });

  test('Arabic shaping fast path leaves non-Arabic text unchanged', () {
    final Random r = Random(2);
    for (int i = 0; i < 2000; i++) {
      final String text = _random(r);
      expect(ArabicParser.parseArabic(text), text);
    }
    // Text with Arabic letters is still shaped.
    expect(ArabicParser.parseArabic('سلام'), isNot('سلام'));
  });
}
