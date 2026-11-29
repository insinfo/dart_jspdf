part of '../jpeg_decoder.dart';

/// Arithmetic (QM-coder) entropy decoder for sequential and progressive
/// scans (T.81 Annex D, F.2.4 and G.2).
class _ArithmeticDecoder implements _EntropyDecoder {
  _ArithmeticDecoder(this._data, this._parser) : _len = _data.length;

  final Uint8List _data;
  final int _len;
  final _JpegParser _parser;

  int _pos = 0;
  int _c = 0; // code register (always < 2^24)
  int _a = 0; // interval register
  int _ct = 0; // bit counter; -1 flags a decoding error
  bool _hitMarker = false;

  /// DC statistics bins per conditioning table.
  final List<Uint8List> _dcStats =
      List<Uint8List>.generate(4, (int _) => Uint8List(64));

  /// AC statistics bins per conditioning table.
  final List<Uint8List> _acStats =
      List<Uint8List>.generate(4, (int _) => Uint8List(256));

  /// Bin used for "fixed probability" (0.5) decisions.
  final Uint8List _fixed = Uint8List(1);

  late _Scan _scan;
  int _nextRst = 0;
  int _mode = 0;

  @override
  int get position => _pos;

  @override
  bool get skip => _ct == -1;

  @override
  void start(_Scan scan, int pos) {
    _scan = scan;
    _mode = scan.mode;
    _pos = pos;
    _nextRst = 0;
    _resetState();
  }

  void _resetState() {
    final bool progressive = _mode != _kModeSequential;
    for (final _Component c in _scan.components) {
      if (!progressive || (_scan.ss == 0 && _scan.ah == 0)) {
        _dcStats[c.dcIndex].fillRange(0, 64, 0);
        c.pred = 0;
        c.dcContext = 0;
      }
      if (!progressive || _scan.ss != 0) {
        _acStats[c.acIndex].fillRange(0, 256, 0);
      }
    }
    _fixed[0] = 113;
    _c = 0;
    _a = 0;
    _ct = -16; // forces reading two bytes into C
    _hitMarker = false;
  }

  @override
  void restart() {
    final int r = _resyncToRestart(_data, _pos, _nextRst);
    _nextRst = (_nextRst + 1) & 7;
    _resetState();
    // When no usable restart marker follows, the decoder simply reads zero
    // data, as libjpeg does for arithmetic coded scans.
    _pos = r < 0 ? _len : r >> 1;
  }

  /// Decodes one binary decision with statistics bin `st[si]`
  /// (T.81 D.2.4 - D.2.6, organised like libjpeg's `arith_decode`).
  int _bit(Uint8List st, int si) {
    while (_a < 0x8000) {
      if (--_ct < 0) {
        int data = 0;
        if (!_hitMarker) {
          if (_pos < _len) {
            data = _data[_pos++];
            if (data == 0xFF) {
              int p = _pos;
              while (p < _len && _data[p] == 0xFF) {
                p++;
              }
              if (p < _len && _data[p] == 0) {
                data = 0xFF; // stuffed zero byte
                _pos = p + 1;
              } else {
                // A marker: from now on zero bytes are supplied, which is
                // legal in arithmetic coded data.
                _hitMarker = true;
                data = 0;
                _pos = p - 1;
              }
            }
          } else {
            _hitMarker = true;
          }
        }
        _c = (_c << 8) | data;
        _ct += 8;
        if (_ct < 0) {
          if (++_ct == 0) _a = 0x8000; // got the two initial bytes
        }
      }
      _a <<= 1;
    }
    int sv = st[si];
    int qe = _kQmTable[sv & 0x7F];
    final int nl = qe & 0xFF;
    qe >>= 8;
    final int nm = qe & 0xFF;
    qe >>= 8;
    final int t = _a - qe;
    _a = t;
    final int temp = t << _ct;
    if (_c >= temp) {
      _c -= temp;
      if (_a < qe) {
        _a = qe;
        st[si] = (sv & 0x80) ^ nm;
      } else {
        _a = qe;
        st[si] = (sv & 0x80) ^ nl;
        sv ^= 0x80;
      }
    } else if (_a < 0x8000) {
      if (_a < qe) {
        st[si] = (sv & 0x80) ^ nl;
        sv ^= 0x80;
      } else {
        st[si] = (sv & 0x80) ^ nm;
      }
    }
    return sv >> 7;
  }

  @override
  void decodeBlock(_Component c, Int16List blk, int off) {
    if (_ct == -1) return;
    switch (_mode) {
      case _kModeSequential:
        c.pred = (c.pred + _decodeDcDiff(c)) & 0xFFFF;
        blk[off] = c.pred;
        if (_ct != -1) _decodeAcSequential(c, blk, off);
      case _kModeDcFirst:
        c.pred = (c.pred + _decodeDcDiff(c)) & 0xFFFF;
        blk[off] = c.pred * (1 << _scan.al);
      case _kModeDcRefine:
        if (_bit(_fixed, 0) != 0) blk[off] |= 1 << _scan.al;
      case _kModeAcFirst:
        _decodeAcFirst(c, blk, off);
      default:
        _decodeAcRefine(c, blk, off);
    }
  }

  /// Decodes a DC difference (T.81 F.1.4.4.1, Figures F.19 - F.24).
  int _decodeDcDiff(_Component c) {
    final Uint8List st = _dcStats[c.dcIndex];
    int s = c.dcContext;
    if (_bit(st, s) == 0) {
      c.dcContext = 0;
      return 0;
    }
    final int sign = _bit(st, s + 1);
    s += 2 + sign;
    int m = _bit(st, s);
    if (m != 0) {
      s = 20;
      while (_bit(st, s) != 0) {
        m <<= 1;
        if (m == 0x8000) {
          _ct = -1; // magnitude overflow
          return 0;
        }
        s++;
      }
    }
    final int tbl = c.dcIndex;
    if (m < ((1 << _parser.arithDcL[tbl]) >> 1)) {
      c.dcContext = 0;
    } else if (m > ((1 << _parser.arithDcU[tbl]) >> 1)) {
      c.dcContext = 12 + sign * 4;
    } else {
      c.dcContext = 4 + sign * 4;
    }
    int v = m;
    s += 14;
    while ((m >>= 1) != 0) {
      if (_bit(st, s) != 0) v |= m;
    }
    v += 1;
    return sign != 0 ? -v : v;
  }

  /// Decodes the magnitude of a non-zero AC coefficient whose sign has been
  /// read; [s] is the bin index S0 + 2 for coefficient [k].
  int _decodeAcValue(Uint8List st, int s, int k, int kx) {
    int m = _bit(st, s);
    if (m != 0) {
      if (_bit(st, s) != 0) {
        m <<= 1;
        s = k <= kx ? 189 : 217;
        while (_bit(st, s) != 0) {
          m <<= 1;
          if (m == 0x8000) {
            _ct = -1;
            return 0;
          }
          s++;
        }
      }
    }
    int v = m;
    s += 14;
    while ((m >>= 1) != 0) {
      if (_bit(st, s) != 0) v |= m;
    }
    return v + 1;
  }

  void _decodeAcSequential(_Component c, Int16List blk, int off) {
    final Uint8List st = _acStats[c.acIndex];
    final int kx = _parser.arithAcK[c.acIndex];
    int k = 0;
    do {
      int s = 3 * k;
      if (_bit(st, s) != 0) break; // EOB
      for (;;) {
        k++;
        if (_bit(st, s + 1) != 0) break;
        s += 3;
        if (k >= 63) {
          _ct = -1; // spectral overflow
          return;
        }
      }
      final int sign = _bit(_fixed, 0);
      final int v = _decodeAcValue(st, s + 2, k, kx);
      if (_ct == -1) return;
      blk[off + _kNaturalOrder[k]] = sign != 0 ? -v : v;
    } while (k < 63);
  }

  void _decodeAcFirst(_Component c, Int16List blk, int off) {
    final Uint8List st = _acStats[c.acIndex];
    final int kx = _parser.arithAcK[c.acIndex];
    final int se = _scan.se;
    final int scale = 1 << _scan.al;
    for (int k = _scan.ss; k <= se; k++) {
      int s = 3 * (k - 1);
      if (_bit(st, s) != 0) break; // EOB
      while (_bit(st, s + 1) == 0) {
        s += 3;
        if (++k > se) {
          _ct = -1;
          return;
        }
      }
      final int sign = _bit(_fixed, 0);
      final int v = _decodeAcValue(st, s + 2, k, kx);
      if (_ct == -1) return;
      blk[off + _kNaturalOrder[k]] = (sign != 0 ? -v : v) * scale;
    }
  }

  void _decodeAcRefine(_Component c, Int16List blk, int off) {
    final Uint8List st = _acStats[c.acIndex];
    final int ss = _scan.ss;
    final int se = _scan.se;
    final int p1 = 1 << _scan.al;
    final int m1 = -p1;
    int kex = se;
    for (; kex > 0; kex--) {
      if (blk[off + _kNaturalOrder[kex]] != 0) break;
    }
    for (int k = ss; k <= se; k++) {
      int s = 3 * (k - 1);
      if (k > kex && _bit(st, s) != 0) break; // EOB
      for (;;) {
        final int idx = off + _kNaturalOrder[k];
        final int coef = blk[idx];
        if (coef != 0) {
          if (_bit(st, s + 2) != 0) blk[idx] = coef < 0 ? coef + m1 : coef + p1;
          break;
        }
        if (_bit(st, s + 1) != 0) {
          blk[idx] = _bit(_fixed, 0) != 0 ? m1 : p1;
          break;
        }
        s += 3;
        if (++k > se) {
          _ct = -1;
          return;
        }
      }
    }
  }
}
