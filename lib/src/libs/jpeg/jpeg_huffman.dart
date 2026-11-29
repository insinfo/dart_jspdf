part of '../jpeg_decoder.dart';

/// Number of bits resolved by the Huffman fast lookup table.
const int _kLookupBits = 9;

/// `(1 << n) - 1` for n in 0..16.
final Int32List _kBitMask = Int32List.fromList(<int>[
  0, 1, 3, 7, 15, 31, 63, 127, 255, 511, 1023, 2047, 4095, 8191, 16383, //
  32767, 65535,
]);

/// A canonical Huffman decoding table (T.81 Annex C / F.2.2.3).
class _HuffmanTable {
  /// Builds the table from the 16 code counts and the symbol list.
  ///
  /// Throws a [FormatException] for an over-subscribed code.
  _HuffmanTable(List<int> bits, List<int> symbols)
      : values = Uint8List.fromList(symbols) {
    int code = 0;
    int k = 0;
    for (int len = 1; len <= 16; len++) {
      final int count = bits[len - 1];
      if (count == 0) {
        maxCode[len] = -1;
        code <<= 1;
        continue;
      }
      // Codes of `len` bits must fit in `len` bits. (libjpeg also rejects
      // an all-ones code; being lenient there is harmless.)
      if (code + count > (1 << len)) {
        throw const FormatException('JPEG: invalid Huffman table.');
      }
      valOffset[len] = k - code;
      for (int i = 0; i < count; i++) {
        if (len <= _kLookupBits) {
          final int shift = _kLookupBits - len;
          final int base = code << shift;
          final int entry = (len << 8) | values[k];
          for (int j = 0; j < (1 << shift); j++) {
            lookup[base + j] = entry;
          }
        }
        code++;
        k++;
      }
      maxCode[len] = code - 1;
      code <<= 1;
    }
  }

  /// Fast lookup indexed by the next [_kLookupBits] bits:
  /// `(length << 8) | symbol`, or 0 when the code is longer.
  final Uint16List lookup = Uint16List(1 << _kLookupBits);

  /// Largest code of each length (index 1..16), -1 when there is none.
  final Int32List maxCode = Int32List(18);

  /// `symbolIndex = valOffset[len] + code` for codes of length `len`.
  final Int32List valOffset = Int32List(18);

  /// Symbols in code order.
  final Uint8List values;
}

/// Entropy decoder shared interface (Huffman or arithmetic).
abstract class _EntropyDecoder {
  /// Prepares decoding of [scan] whose entropy-coded data starts at [pos].
  void start(_Scan scan, int pos);

  /// Processes the restart marker expected at the end of a restart
  /// interval and resets the decoder state (see [_resyncToRestart]).
  void restart();

  /// True while the rest of the current restart interval must be skipped
  /// (data exhausted or corrupt).
  bool get skip;

  /// Decodes one block of component [c] into `blk[off..off+63]`.
  void decodeBlock(_Component c, Int16List blk, int off);

  /// Current byte position in the file (never past the next marker).
  int get position;
}

/// Finds the next marker (0xFF followed by a non-zero, non-0xFF byte) at or
/// after [p]. Returns its offset, or -1 when the data ends first.
int _findMarker(Uint8List d, int p) {
  final int last = d.length - 1;
  while (p < last) {
    if (d[p] == 0xFF) {
      final int b = d[p + 1];
      if (b != 0 && b != 0xFF) return p;
      p += b == 0 ? 2 : 1;
    } else {
      p++;
    }
  }
  return -1;
}

/// Locates the restart marker expected after a restart interval, following
/// libjpeg's `jpeg_resync_to_restart` policy so that a lost or damaged
/// interval does not shift the following ones.
///
/// Returns -1 at the end of data, otherwise `(position << 1) | stuck` where
/// `stuck` is 1 when decoding must stop at a marker that is left in place
/// (a later RSTn or a non-restart marker) and 0 when the expected marker
/// was consumed.
int _resyncToRestart(Uint8List d, int pos, int expected) {
  for (;;) {
    final int p = _findMarker(d, pos);
    if (p < 0) return -1;
    final int m = d[p + 1];
    if (m < 0xC0) {
      pos = p + 2; // not a valid marker: discard it
      continue;
    }
    if (m < 0xD0 || m > 0xD7) return (p << 1) | 1;
    final int n = m - 0xD0;
    if (n == ((expected + 1) & 7) || n == ((expected + 2) & 7)) {
      return (p << 1) | 1; // an interval was lost: keep the marker for later
    }
    if (n == ((expected - 1) & 7) || n == ((expected - 2) & 7)) {
      pos = p + 2; // a stale restart marker: skip it
      continue;
    }
    return (p + 2) << 1;
  }
}

/// Huffman entropy decoder for sequential and progressive scans
/// (T.81 Annex F.2 and G.2).
class _HuffmanDecoder implements _EntropyDecoder {
  _HuffmanDecoder(this._data) : _len = _data.length;

  final Uint8List _data;
  final int _len;

  int _pos = 0;
  int _buf = 0; // holds `_bits` valid low bits (always < 2^32)
  int _bits = 0;
  int _zeroBits = 0; // trailing zero bits inserted after a marker / EOF
  bool _hitMarker = false;
  bool _corrupt = false;
  int _eobrun = 0;

  late _Scan _scan;
  int _nextRst = 0;
  int _mode = 0;

  @override
  int get position => _pos;

  @override
  bool get skip => _corrupt || _bits < _zeroBits;

  @override
  void start(_Scan scan, int pos) {
    _scan = scan;
    _mode = scan.mode;
    _pos = pos;
    _nextRst = 0;
    _resetState();
  }

  void _resetState() {
    _buf = 0;
    _bits = 0;
    _zeroBits = 0;
    _hitMarker = false;
    _corrupt = false;
    _eobrun = 0;
    for (final _Component c in _scan.components) {
      c.pred = 0;
    }
  }

  @override
  void restart() {
    final bool wasSkipping = skip;
    final int r = _resyncToRestart(_data, _pos, _nextRst);
    _nextRst = (_nextRst + 1) & 7;
    _resetState();
    if (r < 0 || (r & 1) != 0) {
      // Stuck at a marker (or at the end of data): the interval is read as
      // zero bits, so at most its first MCU is decoded and the rest stays
      // gray. libjpeg keeps skipping when it was already out of data.
      _pos = r < 0 ? _len : r >> 1;
      _corrupt = wasSkipping;
    } else {
      _pos = r >> 1;
    }
  }

  /// Tops the bit buffer up to more than 24 bits. After a marker (or the end
  /// of data) zero bits are inserted, as libjpeg does.
  void _fill() {
    while (_bits <= 24) {
      int b = 0;
      if (!_hitMarker) {
        if (_pos < _len) {
          b = _data[_pos];
          if (b == 0xFF) {
            final int n = _pos + 1 < _len ? _data[_pos + 1] : 0xD9;
            if (n == 0) {
              _pos += 2;
            } else {
              _hitMarker = true;
              b = 0;
            }
          } else {
            _pos++;
          }
        } else {
          _hitMarker = true;
        }
      }
      if (_hitMarker) _zeroBits += 8;
      _buf = ((_buf & 0xFFFFFF) << 8) | b;
      _bits += 8;
    }
  }

  // Shift amounts below are always in 0..31; the `& 31` lets dart2js emit
  // a plain `>>>` instead of a range-checking helper.

  int _getBits(int n) {
    if (_bits < n) _fill();
    _bits -= n;
    return (_buf >> (_bits & 31)) & _kBitMask[n];
  }

  int _getBit() {
    if (_bits < 1) _fill();
    _bits--;
    return (_buf >> (_bits & 31)) & 1;
  }

  int _decode(_HuffmanTable t) {
    if (_bits < 16) _fill();
    final int e = t.lookup[(_buf >> ((_bits - _kLookupBits) & 31)) & 0x1FF];
    if (e != 0) {
      _bits -= e >> 8;
      return e & 0xFF;
    }
    for (int l = _kLookupBits + 1; l <= 16; l++) {
      final int code = (_buf >> ((_bits - l) & 31)) & _kBitMask[l];
      if (code <= t.maxCode[l]) {
        _bits -= l;
        return t.values[t.valOffset[l] + code];
      }
    }
    _corrupt = true; // no such code: skip to the next restart marker
    return 0;
  }

  /// Reads an [s]-bit magnitude and sign-extends it (T.81 F.2.2.1).
  int _receiveExtend(int s) {
    if (s == 0) return 0;
    if (s > 16) {
      _corrupt = true;
      return 0;
    }
    final int v = _getBits(s);
    return v <= _kBitMask[s - 1] ? v - _kBitMask[s] : v;
  }

  @override
  void decodeBlock(_Component c, Int16List blk, int off) {
    switch (_mode) {
      case _kModeSequential:
        _decodeSequential(c, blk, off);
      case _kModeDcFirst:
        final int s = _decode(c.dcTable!);
        c.pred += _receiveExtend(s);
        blk[off] = c.pred * (1 << _scan.al);
      case _kModeDcRefine:
        if (_getBit() != 0) blk[off] |= 1 << _scan.al;
      case _kModeAcFirst:
        _decodeAcFirst(c, blk, off);
      default:
        _decodeAcRefine(c, blk, off);
    }
  }

  void _decodeSequential(_Component c, Int16List blk, int off) {
    final int s = _decode(c.dcTable!);
    c.pred += _receiveExtend(s);
    blk[off] = c.pred;
    final _HuffmanTable ac = c.acTable!;
    int k = 1;
    while (k < 64) {
      final int rs = _decode(ac);
      final int r = rs >> 4;
      final int size = rs & 15;
      if (size != 0) {
        k += r;
        blk[off + _kNaturalOrder[k]] = _receiveExtend(size);
        k++;
      } else {
        if (r != 15) break;
        k += 16;
      }
    }
  }

  void _decodeAcFirst(_Component c, Int16List blk, int off) {
    if (_eobrun > 0) {
      _eobrun--;
      return;
    }
    final _HuffmanTable ac = c.acTable!;
    final int se = _scan.se;
    final int scale = 1 << _scan.al;
    for (int k = _scan.ss; k <= se; k++) {
      final int rs = _decode(ac);
      final int r = rs >> 4;
      final int size = rs & 15;
      if (size != 0) {
        k += r;
        blk[off + _kNaturalOrder[k]] = _receiveExtend(size) * scale;
      } else {
        if (r < 15) {
          _eobrun = (1 << r) - 1;
          if (r > 0) _eobrun += _getBits(r);
          break;
        }
        k += 15;
      }
    }
  }

  void _decodeAcRefine(_Component c, Int16List blk, int off) {
    final _HuffmanTable ac = c.acTable!;
    final int se = _scan.se;
    final int p1 = 1 << _scan.al;
    final int m1 = -p1;
    int k = _scan.ss;
    if (_eobrun == 0) {
      for (; k <= se; k++) {
        final int rs = _decode(ac);
        int r = rs >> 4;
        final int size = rs & 15;
        int value = 0;
        if (size != 0) {
          value = _getBit() != 0 ? p1 : m1;
        } else if (r != 15) {
          _eobrun = 1 << r;
          if (r > 0) _eobrun += _getBits(r);
          break;
        }
        // Skip `r` zero coefficients, refining the non-zero ones met on
        // the way (T.81 G.1.2.3).
        do {
          final int idx = off + _kNaturalOrder[k];
          final int coef = blk[idx];
          if (coef != 0) {
            if (_getBit() != 0 && (coef & p1) == 0) {
              blk[idx] = coef >= 0 ? coef + p1 : coef + m1;
            }
          } else {
            if (--r < 0) break;
          }
          k++;
        } while (k <= se);
        if (value != 0) blk[off + _kNaturalOrder[k]] = value;
      }
    }
    if (_eobrun > 0) {
      for (; k <= se; k++) {
        final int idx = off + _kNaturalOrder[k];
        final int coef = blk[idx];
        if (coef != 0 && _getBit() != 0 && (coef & p1) == 0) {
          blk[idx] = coef >= 0 ? coef + p1 : coef + m1;
        }
      }
      _eobrun--;
    }
  }
}
