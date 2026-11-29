import 'dart:typed_data';

import 'webp_tables.dart';

/// Decoded VP8 key frame: YUV 4:2:0 planes, macroblock aligned.
class Vp8Frame {
  /// Visible width in pixels.
  final int width;

  /// Visible height in pixels.
  final int height;

  /// Luma plane (`yStride` bytes per row).
  final Uint8List y;

  /// Cb plane (`uvStride` bytes per row).
  final Uint8List u;

  /// Cr plane (`uvStride` bytes per row).
  final Uint8List v;

  /// Bytes per luma row.
  final int yStride;

  /// Bytes per chroma row.
  final int uvStride;

  /// Creates a frame.
  const Vp8Frame({
    required this.width,
    required this.height,
    required this.y,
    required this.u,
    required this.v,
    required this.yStride,
    required this.uvStride,
  });
}

/// VP8 (WebP lossy) key-frame decoder — Dart port.
///
/// Implements the boolean entropy decoder, frame/segment/filter/quantizer
/// headers, coefficient token parsing, intra prediction, inverse WHT/DCT and
/// the normal and simple in-loop filters, producing YUV 4:2:0 planes.
///
/// Ported from the VP8 part of libs/WebPDecoder.js of jsPDF (libwebpjs, a
/// transpilation of Google's libwebp) following the structure of libwebp so
/// output is bit-exact with libwebp. Written against RFC 6386.
///
/// All intermediate values stay well inside the signed 32-bit range and no
/// bitwise operator is applied to negative values except arithmetic `>>`,
/// which behaves identically on the Dart VM and dart2js.
class Vp8Decoder {
  final Uint8List _data;
  final int _offset;
  final int _length;

  /// Creates a decoder for the VP8 payload in `data[offset .. offset+length)`.
  Vp8Decoder(this._data, this._offset, this._length);

  /// Reads the frame dimensions from a VP8 payload.
  ///
  /// Returns `[width, height]` or `null` when it is not a VP8 key frame.
  static List<int>? readHeader(Uint8List data, int offset, int length) {
    if (length < 10 || offset + 10 > data.length) return null;
    final int bits =
        data[offset] | (data[offset + 1] << 8) | (data[offset + 2] << 16);
    if ((bits & 1) != 0) return null; // not a key frame
    if (((bits >> 1) & 7) > 3) return null; // unknown profile
    if (data[offset + 3] != 0x9d ||
        data[offset + 4] != 0x01 ||
        data[offset + 5] != 0x2a) {
      return null;
    }
    final int width = (data[offset + 6] | (data[offset + 7] << 8)) & 0x3fff;
    final int height = (data[offset + 8] | (data[offset + 9] << 8)) & 0x3fff;
    if (width == 0 || height == 0) return null;
    return <int>[width, height];
  }

  // ---------------------------------------------------------------------------
  // Decoder state
  // ---------------------------------------------------------------------------

  late int _width;
  late int _height;
  late int _mbW;
  late int _mbH;

  // Segment header.
  bool _useSegment = false;
  bool _updateMap = false;
  bool _absoluteDelta = true;
  final Int32List _quantizer = Int32List(_kNumMbSegments);
  final Int32List _filterStrength = Int32List(_kNumMbSegments);
  final Uint8List _segmentProba = Uint8List.fromList(<int>[255, 255, 255]);

  // Filter header.
  bool _simple = false;
  int _level = 0;
  int _sharpness = 0;
  bool _useLfDelta = false;
  final Int32List _refLfDelta = Int32List(4);
  final Int32List _modeLfDelta = Int32List(4);
  int _filterType = 0;

  // Per segment and i4x4 flag: [limit, ilevel, inner, hevThresh].
  final Int32List _fStrengths = Int32List(_kNumMbSegments * 2 * 4);

  // Dequantization: per segment [y1dc, y1ac, y2dc, y2ac, uvdc, uvac].
  final Int32List _dqm = Int32List(_kNumMbSegments * 6);

  // Token probabilities, flattened [4][8][3][11].
  final Uint8List _proba = Uint8List(_kNumTypes * _kNumBands * 33);
  bool _useSkipProba = false;
  int _skipP = 0;

  late List<_Vp8BitReader> _parts;
  late int _numPartsMinusOne;

  // ---------------------------------------------------------------------------
  // Decoding
  // ---------------------------------------------------------------------------

  /// Decodes the key frame and returns its YUV planes.
  Vp8Frame decode() {
    final Uint8List d = _data;
    final int end = _offset + _length;
    if (_length < 10 || end > d.length) {
      throw const FormatException('WebP: truncated VP8 frame.');
    }
    final int bits =
        d[_offset] | (d[_offset + 1] << 8) | (d[_offset + 2] << 16);
    if ((bits & 1) != 0) {
      throw const FormatException('WebP: VP8 frame is not a key frame.');
    }
    if (((bits >> 1) & 7) > 3) {
      throw const FormatException('WebP: unknown VP8 profile.');
    }
    final int partitionLength = bits >> 5;
    final List<int>? dims = readHeader(d, _offset, _length);
    if (dims == null) {
      throw const FormatException('WebP: invalid VP8 frame header.');
    }
    _width = dims[0];
    _height = dims[1];
    _mbW = (_width + 15) >> 4;
    _mbH = (_height + 15) >> 4;

    final int part0Start = _offset + 10;
    if (partitionLength > end - part0Start) {
      throw const FormatException('WebP: bad VP8 partition length.');
    }
    final _Vp8BitReader br =
        _Vp8BitReader(d, part0Start, part0Start + partitionLength);
    br.getValue(1); // color space
    br.getValue(1); // clamping type
    _parseSegmentHeader(br);
    _parseFilterHeader(br);
    _parsePartitions(br, part0Start + partitionLength, end);
    _parseQuant(br);
    br.getValue(1); // update_proba: ignored for key frames
    _parseProba(br);

    _precomputeFilterStrengths();
    return _decodeFrame(br);
  }

  void _parseSegmentHeader(_Vp8BitReader br) {
    _useSegment = br.getValue(1) == 1;
    if (_useSegment) {
      _updateMap = br.getValue(1) == 1;
      if (br.getValue(1) == 1) {
        _absoluteDelta = br.getValue(1) == 1;
        for (int s = 0; s < _kNumMbSegments; ++s) {
          _quantizer[s] = br.getValue(1) == 1 ? br.getSignedValue(7) : 0;
        }
        for (int s = 0; s < _kNumMbSegments; ++s) {
          _filterStrength[s] = br.getValue(1) == 1 ? br.getSignedValue(6) : 0;
        }
      }
      if (_updateMap) {
        for (int s = 0; s < 3; ++s) {
          _segmentProba[s] = br.getValue(1) == 1 ? br.getValue(8) : 255;
        }
      }
    } else {
      _updateMap = false;
    }
  }

  void _parseFilterHeader(_Vp8BitReader br) {
    _simple = br.getValue(1) == 1;
    _level = br.getValue(6);
    _sharpness = br.getValue(3);
    _useLfDelta = br.getValue(1) == 1;
    if (_useLfDelta) {
      if (br.getValue(1) == 1) {
        for (int i = 0; i < 4; ++i) {
          if (br.getValue(1) == 1) _refLfDelta[i] = br.getSignedValue(6);
        }
        for (int i = 0; i < 4; ++i) {
          if (br.getValue(1) == 1) _modeLfDelta[i] = br.getSignedValue(6);
        }
      }
    }
    _filterType = _level == 0 ? 0 : (_simple ? 1 : 2);
  }

  void _parsePartitions(_Vp8BitReader br, int start, int end) {
    final int lastPart = (1 << br.getValue(2)) - 1;
    _numPartsMinusOne = lastPart;
    int sizeLeft = end - start;
    if (sizeLeft < 3 * lastPart) {
      throw const FormatException('WebP: truncated VP8 partitions.');
    }
    int sz = start;
    int partStart = start + lastPart * 3;
    sizeLeft -= lastPart * 3;
    final List<_Vp8BitReader> parts = <_Vp8BitReader>[];
    for (int p = 0; p < lastPart; ++p) {
      int psize = _data[sz] | (_data[sz + 1] << 8) | (_data[sz + 2] << 16);
      if (psize > sizeLeft) psize = sizeLeft;
      parts.add(_Vp8BitReader(_data, partStart, partStart + psize));
      partStart += psize;
      sizeLeft -= psize;
      sz += 3;
    }
    parts.add(_Vp8BitReader(_data, partStart, partStart + sizeLeft));
    _parts = parts;
  }

  void _parseQuant(_Vp8BitReader br) {
    final int baseQ0 = br.getValue(7);
    final int dqy1Dc = br.getValue(1) == 1 ? br.getSignedValue(4) : 0;
    final int dqy2Dc = br.getValue(1) == 1 ? br.getSignedValue(4) : 0;
    final int dqy2Ac = br.getValue(1) == 1 ? br.getSignedValue(4) : 0;
    final int dquvDc = br.getValue(1) == 1 ? br.getSignedValue(4) : 0;
    final int dquvAc = br.getValue(1) == 1 ? br.getSignedValue(4) : 0;
    for (int i = 0; i < _kNumMbSegments; ++i) {
      int q;
      if (_useSegment) {
        q = _quantizer[i];
        if (!_absoluteDelta) q += baseQ0;
      } else {
        if (i > 0) {
          for (int k = 0; k < 6; ++k) {
            _dqm[i * 6 + k] = _dqm[k];
          }
          continue;
        }
        q = baseQ0;
      }
      final int m = i * 6;
      _dqm[m + 0] = kVp8DcTable[_clip(q + dqy1Dc, 127)];
      _dqm[m + 1] = kVp8AcTable[_clip(q, 127)];
      _dqm[m + 2] = kVp8DcTable[_clip(q + dqy2Dc, 127)] * 2;
      // x * 155 / 100 is bitwise equal to (x * 101581) >> 16 for x <= 284.
      int y2ac = (kVp8AcTable[_clip(q + dqy2Ac, 127)] * 101581) >> 16;
      if (y2ac < 8) y2ac = 8;
      _dqm[m + 3] = y2ac;
      _dqm[m + 4] = kVp8DcTable[_clip(q + dquvDc, 117)];
      _dqm[m + 5] = kVp8AcTable[_clip(q + dquvAc, 127)];
    }
  }

  static int _clip(int v, int m) => v < 0 ? 0 : (v > m ? m : v);

  void _parseProba(_Vp8BitReader br) {
    for (int i = 0; i < _proba.length; ++i) {
      _proba[i] = br.getBit(kVp8CoeffsUpdateProba[i]) == 1
          ? br.getValue(8)
          : kVp8CoeffsProba0[i];
    }
    _useSkipProba = br.getValue(1) == 1;
    if (_useSkipProba) _skipP = br.getValue(8);
  }

  void _precomputeFilterStrengths() {
    if (_filterType == 0) return;
    for (int s = 0; s < _kNumMbSegments; ++s) {
      int baseLevel;
      if (_useSegment) {
        baseLevel = _filterStrength[s];
        if (!_absoluteDelta) baseLevel += _level;
      } else {
        baseLevel = _level;
      }
      for (int i4x4 = 0; i4x4 <= 1; ++i4x4) {
        final int o = (s * 2 + i4x4) * 4;
        int level = baseLevel;
        if (_useLfDelta) {
          level += _refLfDelta[0];
          if (i4x4 == 1) level += _modeLfDelta[0];
        }
        level = level < 0 ? 0 : (level > 63 ? 63 : level);
        if (level > 0) {
          int ilevel = level;
          if (_sharpness > 0) {
            if (_sharpness > 4) {
              ilevel >>= 2;
            } else {
              ilevel >>= 1;
            }
            if (ilevel > 9 - _sharpness) ilevel = 9 - _sharpness;
          }
          if (ilevel < 1) ilevel = 1;
          _fStrengths[o + 0] = 2 * level + ilevel;
          _fStrengths[o + 1] = ilevel;
          _fStrengths[o + 3] = level >= 40 ? 2 : (level >= 15 ? 1 : 0);
        } else {
          _fStrengths[o + 0] = 0;
        }
        _fStrengths[o + 2] = i4x4;
      }
    }
  }

  Vp8Frame _decodeFrame(_Vp8BitReader br) {
    final int mbW = _mbW;
    final int mbH = _mbH;
    final int yStride = mbW * 16;
    final int uvStride = mbW * 8;
    final Uint8List yPlane = Uint8List(yStride * mbH * 16);
    final Uint8List uPlane = Uint8List(uvStride * mbH * 8);
    final Uint8List vPlane = Uint8List(uvStride * mbH * 8);

    // Intra mode contexts.
    final Uint8List intraT = Uint8List(mbW * 4);
    final Uint8List intraL = Uint8List(4);
    // Non-zero coefficient contexts.
    final Int32List topNz = Int32List(mbW);
    final Int32List topNzDc = Int32List(mbW);
    // Unfiltered top samples for intra prediction.
    final Uint8List yT = Uint8List(mbW * 16);
    final Uint8List uT = Uint8List(mbW * 8);
    final Uint8List vT = Uint8List(mbW * 8);
    // Per-row parsed modes.
    final Uint8List rowI4 = Uint8List(mbW);
    final Uint8List rowModes = Uint8List(mbW * 16);
    final Uint8List rowUv = Uint8List(mbW);
    final Uint8List rowSeg = Uint8List(mbW);
    final Uint8List rowSkip = Uint8List(mbW);
    // Per-macroblock filter parameters: [limit, ilevel, inner, hev].
    final Int32List fInfo = Int32List(mbW * mbH * 4);

    final Uint8List yuv = Uint8List(_kYuvSize);
    final Int16List coeffs = Int16List(384);
    final Uint8List blockNz = Uint8List(24);
    final Int16List dc = Int16List(16);

    for (int mbY = 0; mbY < mbH; ++mbY) {
      // Parse the intra modes of the whole row (partition 0).
      intraL.fillRange(0, 4, 0);
      for (int mbX = 0; mbX < mbW; ++mbX) {
        _parseIntraMode(
            br, mbX, intraT, intraL, rowI4, rowModes, rowUv, rowSeg, rowSkip);
      }
      final _Vp8BitReader tokenBr = _parts[mbY & _numPartsMinusOne];
      int leftNz = 0;
      int leftNzDc = 0;

      // Initialize the left samples and top-left corner of the work buffer.
      for (int j = 0; j < 16; ++j) {
        yuv[_kYOff + j * _kBps - 1] = 129;
      }
      for (int j = 0; j < 8; ++j) {
        yuv[_kUOff + j * _kBps - 1] = 129;
        yuv[_kVOff + j * _kBps - 1] = 129;
      }
      if (mbY > 0) {
        yuv[_kYOff - 1 - _kBps] = 129;
        yuv[_kUOff - 1 - _kBps] = 129;
        yuv[_kVOff - 1 - _kBps] = 129;
      } else {
        yuv.fillRange(_kYOff - _kBps - 1, _kYOff - _kBps - 1 + 21, 127);
        yuv.fillRange(_kUOff - _kBps - 1, _kUOff - _kBps - 1 + 9, 127);
        yuv.fillRange(_kVOff - _kBps - 1, _kVOff - _kBps - 1 + 9, 127);
      }

      for (int mbX = 0; mbX < mbW; ++mbX) {
        final bool isI4 = rowI4[mbX] == 1;
        final int segment = rowSeg[mbX];

        // --- Residuals -------------------------------------------------------
        bool skip = _useSkipProba && rowSkip[mbX] == 1;
        if (!skip) {
          coeffs.fillRange(0, 384, 0);
          final int q = segment * 6;
          int first;
          int acType;
          if (!isI4) {
            dc.fillRange(0, 16, 0);
            final int ctx = topNzDc[mbX] + leftNzDc;
            final int nz =
                _getCoeffs(tokenBr, 1, ctx, _dqm[q + 2], _dqm[q + 3], 0, dc, 0);
            final int nzDc = nz > 0 ? 1 : 0;
            topNzDc[mbX] = nzDc;
            leftNzDc = nzDc;
            if (nz > 1) {
              _transformWht(dc, coeffs);
            } else {
              final int dc0 = _asr(dc[0] + 3, 3);
              for (int i = 0; i < 256; i += 16) {
                coeffs[i] = dc0;
              }
            }
            first = 1;
            acType = 0;
          } else {
            first = 0;
            acType = 3;
          }

          bool anyNonZero = false;
          int tnz = topNz[mbX] & 0x0f;
          int lnz = leftNz & 0x0f;
          for (int y = 0; y < 4; ++y) {
            int l = lnz & 1;
            for (int x = 0; x < 4; ++x) {
              final int n = y * 4 + x;
              final int ctx = l + (tnz & 1);
              final int nz = _getCoeffs(tokenBr, acType, ctx, _dqm[q],
                  _dqm[q + 1], first, coeffs, n * 16);
              l = nz > first ? 1 : 0;
              tnz = (tnz >> 1) | (l << 7);
              final int flag = (nz > 1 || coeffs[n * 16] != 0) ? 1 : 0;
              blockNz[n] = flag;
              if (flag != 0) anyNonZero = true;
            }
            tnz >>= 4;
            lnz = (lnz >> 1) | (l << 7);
          }
          int outTNz = tnz;
          int outLNz = lnz >> 4;

          for (int ch = 0; ch < 4; ch += 2) {
            tnz = topNz[mbX] >> (4 + ch);
            lnz = leftNz >> (4 + ch);
            for (int y = 0; y < 2; ++y) {
              int l = lnz & 1;
              for (int x = 0; x < 2; ++x) {
                final int n = 16 + ch * 2 + y * 2 + x;
                final int ctx = l + (tnz & 1);
                final int nz = _getCoeffs(tokenBr, 2, ctx, _dqm[q + 4],
                    _dqm[q + 5], 0, coeffs, n * 16);
                l = nz > 0 ? 1 : 0;
                tnz = (tnz >> 1) | (l << 3);
                final int flag = (nz > 1 || coeffs[n * 16] != 0) ? 1 : 0;
                blockNz[n] = flag;
                if (flag != 0) anyNonZero = true;
              }
              tnz >>= 2;
              lnz = (lnz >> 1) | (l << 5);
            }
            outTNz |= (tnz << 4) << ch;
            outLNz |= (lnz & 0xf0) << ch;
          }
          topNz[mbX] = outTNz & 0xff;
          leftNz = outLNz & 0xff;
          skip = !anyNonZero;
        } else {
          topNz[mbX] = 0;
          leftNz = 0;
          if (!isI4) {
            topNzDc[mbX] = 0;
            leftNzDc = 0;
          }
          blockNz.fillRange(0, 24, 0);
        }

        if (_filterType > 0) {
          final int o = (segment * 2 + (isI4 ? 1 : 0)) * 4;
          final int f = (mbY * mbW + mbX) * 4;
          fInfo[f] = _fStrengths[o];
          fInfo[f + 1] = _fStrengths[o + 1];
          fInfo[f + 2] = _fStrengths[o + 2] | (skip ? 0 : 1);
          fInfo[f + 3] = _fStrengths[o + 3];
        }

        // --- Reconstruction --------------------------------------------------
        if (mbX > 0) {
          for (int j = -1; j < 16; ++j) {
            final int r = _kYOff + j * _kBps;
            yuv[r - 4] = yuv[r + 12];
            yuv[r - 3] = yuv[r + 13];
            yuv[r - 2] = yuv[r + 14];
            yuv[r - 1] = yuv[r + 15];
          }
          for (int j = -1; j < 8; ++j) {
            final int ru = _kUOff + j * _kBps;
            final int rv = _kVOff + j * _kBps;
            for (int k = 0; k < 4; ++k) {
              yuv[ru - 4 + k] = yuv[ru + 4 + k];
              yuv[rv - 4 + k] = yuv[rv + 4 + k];
            }
          }
        }
        if (mbY > 0) {
          yuv.setRange(_kYOff - _kBps, _kYOff - _kBps + 16, yT, mbX * 16);
          yuv.setRange(_kUOff - _kBps, _kUOff - _kBps + 8, uT, mbX * 8);
          yuv.setRange(_kVOff - _kBps, _kVOff - _kBps + 8, vT, mbX * 8);
        }

        if (isI4) {
          final int topRight = _kYOff - _kBps + 16;
          if (mbY > 0) {
            if (mbX >= mbW - 1) {
              yuv.fillRange(topRight, topRight + 4, yT[mbX * 16 + 15]);
            } else {
              yuv.setRange(topRight, topRight + 4, yT, (mbX + 1) * 16);
            }
          }
          for (int k = 1; k <= 3; ++k) {
            final int r = topRight + k * 4 * _kBps;
            yuv[r] = yuv[topRight];
            yuv[r + 1] = yuv[topRight + 1];
            yuv[r + 2] = yuv[topRight + 2];
            yuv[r + 3] = yuv[topRight + 3];
          }
          for (int n = 0; n < 16; ++n) {
            final int dst = _kYOff + _kScan[n];
            _predLuma4(rowModes[mbX * 16 + n], yuv, dst);
            if (blockNz[n] != 0) _transformOne(coeffs, n * 16, yuv, dst);
          }
        } else {
          final int mode = _checkMode(mbX, mbY, rowModes[mbX * 16]);
          _predLuma16(mode, yuv, _kYOff);
          for (int n = 0; n < 16; ++n) {
            if (blockNz[n] != 0) {
              _transformOne(coeffs, n * 16, yuv, _kYOff + _kScan[n]);
            }
          }
        }
        final int uvMode = _checkMode(mbX, mbY, rowUv[mbX]);
        _predChroma8(uvMode, yuv, _kUOff);
        _predChroma8(uvMode, yuv, _kVOff);
        for (int n = 0; n < 4; ++n) {
          final int off = (n & 1) * 4 + (n >> 1) * 4 * _kBps;
          if (blockNz[16 + n] != 0) {
            _transformOne(coeffs, (16 + n) * 16, yuv, _kUOff + off);
          }
          if (blockNz[20 + n] != 0) {
            _transformOne(coeffs, (20 + n) * 16, yuv, _kVOff + off);
          }
        }

        // Stash the (unfiltered) bottom samples for the next row.
        if (mbY < mbH - 1) {
          yT.setRange(mbX * 16, mbX * 16 + 16, yuv, _kYOff + 15 * _kBps);
          uT.setRange(mbX * 8, mbX * 8 + 8, yuv, _kUOff + 7 * _kBps);
          vT.setRange(mbX * 8, mbX * 8 + 8, yuv, _kVOff + 7 * _kBps);
        }

        // Copy the macroblock into the frame planes.
        for (int j = 0; j < 16; ++j) {
          yPlane.setRange(
              (mbY * 16 + j) * yStride + mbX * 16,
              (mbY * 16 + j) * yStride + mbX * 16 + 16,
              yuv,
              _kYOff + j * _kBps);
        }
        for (int j = 0; j < 8; ++j) {
          final int o = (mbY * 8 + j) * uvStride + mbX * 8;
          uPlane.setRange(o, o + 8, yuv, _kUOff + j * _kBps);
          vPlane.setRange(o, o + 8, yuv, _kVOff + j * _kBps);
        }
      }
    }

    if (_filterType > 0) {
      for (int mbY = 0; mbY < mbH; ++mbY) {
        for (int mbX = 0; mbX < mbW; ++mbX) {
          _doFilter(fInfo, mbX, mbY, yPlane, uPlane, vPlane, yStride, uvStride);
        }
      }
    }

    return Vp8Frame(
      width: _width,
      height: _height,
      y: yPlane,
      u: uPlane,
      v: vPlane,
      yStride: yStride,
      uvStride: uvStride,
    );
  }

  void _parseIntraMode(
    _Vp8BitReader br,
    int mbX,
    Uint8List intraT,
    Uint8List intraL,
    Uint8List rowI4,
    Uint8List rowModes,
    Uint8List rowUv,
    Uint8List rowSeg,
    Uint8List rowSkip,
  ) {
    final int top = mbX * 4;
    if (_updateMap) {
      rowSeg[mbX] = br.getBit(_segmentProba[0]) == 0
          ? br.getBit(_segmentProba[1])
          : br.getBit(_segmentProba[2]) + 2;
    } else {
      rowSeg[mbX] = 0;
    }
    rowSkip[mbX] = _useSkipProba ? br.getBit(_skipP) : 0;
    final bool isI4 = br.getBit(145) == 0;
    rowI4[mbX] = isI4 ? 1 : 0;
    if (!isI4) {
      final int ymode = br.getBit(156) == 1
          ? (br.getBit(128) == 1 ? _kTmPred : _kHPred)
          : (br.getBit(163) == 1 ? _kVPred : _kDcPred);
      rowModes[mbX * 16] = ymode;
      intraT.fillRange(top, top + 4, ymode);
      intraL.fillRange(0, 4, ymode);
    } else {
      for (int y = 0; y < 4; ++y) {
        int ymode = intraL[y];
        for (int x = 0; x < 4; ++x) {
          final int prob = (intraT[top + x] * _kNumBModes + ymode) * 9;
          int i = _kYModesIntra4[br.getBit(kVp8BModesProba[prob])];
          while (i > 0) {
            i = _kYModesIntra4[2 * i + br.getBit(kVp8BModesProba[prob + i])];
          }
          ymode = -i;
          intraT[top + x] = ymode;
          rowModes[mbX * 16 + y * 4 + x] = ymode;
        }
        intraL[y] = ymode;
      }
    }
    rowUv[mbX] = br.getBit(142) == 0
        ? _kDcPred
        : br.getBit(114) == 0
            ? _kVPred
            : (br.getBit(183) == 1 ? _kTmPred : _kHPred);
  }

  /// Parses the tokens of one 4x4 block; returns the index after the last
  /// non-zero coefficient (libwebp `GetCoeffs`).
  int _getCoeffs(_Vp8BitReader br, int type, int ctx, int dq0, int dq1, int n,
      Int16List out, int outOff) {
    final Uint8List proba = _proba;
    final int typeBase = type * _kNumBands * 33;
    int p = typeBase + _kBands[n] * 33 + ctx * 11;
    for (; n < 16; ++n) {
      if (br.getBit(proba[p]) == 0) return n; // end of block
      while (br.getBit(proba[p + 1]) == 0) {
        // zero coefficient
        if (++n == 16) return 16;
        p = typeBase + _kBands[n] * 33;
      }
      final int pNext = typeBase + _kBands[n + 1] * 33;
      int v;
      if (br.getBit(proba[p + 2]) == 0) {
        v = 1;
        p = pNext + 11;
      } else {
        v = _getLargeValue(br, p);
        p = pNext + 22;
      }
      final int signed = br.getBit(128) == 1 ? -v : v;
      out[outOff + _kZigzag[n]] = signed * (n > 0 ? dq1 : dq0);
    }
    return 16;
  }

  int _getLargeValue(_Vp8BitReader br, int p) {
    final Uint8List proba = _proba;
    int v;
    if (br.getBit(proba[p + 3]) == 0) {
      if (br.getBit(proba[p + 4]) == 0) {
        v = 2;
      } else {
        v = 3 + br.getBit(proba[p + 5]);
      }
    } else {
      if (br.getBit(proba[p + 6]) == 0) {
        if (br.getBit(proba[p + 7]) == 0) {
          v = 5 + br.getBit(159);
        } else {
          v = 7 + 2 * br.getBit(165);
          v += br.getBit(145);
        }
      } else {
        final int bit1 = br.getBit(proba[p + 8]);
        final int bit0 = br.getBit(proba[p + 9 + bit1]);
        final int cat = 2 * bit1 + bit0;
        v = 0;
        final List<int> tab = _kCat3456[cat];
        for (int i = 0; i < tab.length; ++i) {
          v += v + br.getBit(tab[i]);
        }
        v += 3 + (8 << cat);
      }
    }
    return v;
  }

  // ---------------------------------------------------------------------------
  // Transforms
  // ---------------------------------------------------------------------------

  static void _transformWht(Int16List input, Int16List out) {
    final Int32List tmp = Int32List(16);
    for (int i = 0; i < 4; ++i) {
      final int a0 = input[0 + i] + input[12 + i];
      final int a1 = input[4 + i] + input[8 + i];
      final int a2 = input[4 + i] - input[8 + i];
      final int a3 = input[0 + i] - input[12 + i];
      tmp[0 + i] = a0 + a1;
      tmp[8 + i] = a0 - a1;
      tmp[4 + i] = a3 + a2;
      tmp[12 + i] = a3 - a2;
    }
    int o = 0;
    for (int i = 0; i < 4; ++i) {
      final int dc = tmp[0 + i * 4] + 3;
      final int a0 = dc + tmp[3 + i * 4];
      final int a1 = tmp[1 + i * 4] + tmp[2 + i * 4];
      final int a2 = tmp[1 + i * 4] - tmp[2 + i * 4];
      final int a3 = dc - tmp[3 + i * 4];
      out[o + 0] = _asr(a0 + a1, 3);
      out[o + 16] = _asr(a3 + a2, 3);
      out[o + 32] = _asr(a0 - a1, 3);
      out[o + 48] = _asr(a3 - a2, 3);
      o += 64;
    }
  }

  static int _mul1(int a) => _asr(a * 20091, 16) + a;
  static int _mul2(int a) => _asr(a * 35468, 16);

  final Int32List _tmp = Int32List(16);

  /// Inverse DCT of one 4x4 block, added to the prediction at [dst].
  void _transformOne(Int16List input, int inOff, Uint8List dstBuf, int dst) {
    final Int32List tmp = _tmp;
    int t = 0;
    for (int i = 0; i < 4; ++i) {
      final int i0 = input[inOff + i];
      final int i4 = input[inOff + 4 + i];
      final int i8 = input[inOff + 8 + i];
      final int i12 = input[inOff + 12 + i];
      final int a = i0 + i8;
      final int b = i0 - i8;
      final int c = _mul2(i4) - _mul1(i12);
      final int d = _mul1(i4) + _mul2(i12);
      tmp[t + 0] = a + d;
      tmp[t + 1] = b + c;
      tmp[t + 2] = b - c;
      tmp[t + 3] = a - d;
      t += 4;
    }
    for (int i = 0; i < 4; ++i) {
      final int dc = tmp[i] + 4;
      final int a = dc + tmp[8 + i];
      final int b = dc - tmp[8 + i];
      final int c = _mul2(tmp[4 + i]) - _mul1(tmp[12 + i]);
      final int d = _mul1(tmp[4 + i]) + _mul2(tmp[12 + i]);
      final int row = dst + i * _kBps;
      dstBuf[row] = _clip8(dstBuf[row] + _asr(a + d, 3));
      dstBuf[row + 1] = _clip8(dstBuf[row + 1] + _asr(b + c, 3));
      dstBuf[row + 2] = _clip8(dstBuf[row + 2] + _asr(b - c, 3));
      dstBuf[row + 3] = _clip8(dstBuf[row + 3] + _asr(a - d, 3));
    }
  }

  static int _clip8(int v) => v < 0 ? 0 : (v > 255 ? 255 : v);

  // ---------------------------------------------------------------------------
  // Intra prediction (on the BPS-strided work buffer)
  // ---------------------------------------------------------------------------

  static int _checkMode(int mbX, int mbY, int mode) {
    if (mode == _kDcPred) {
      if (mbX == 0) {
        return mbY == 0 ? _kDcPredNoTopLeft : _kDcPredNoLeft;
      }
      return mbY == 0 ? _kDcPredNoTop : _kDcPred;
    }
    return mode;
  }

  static void _fill(Uint8List b, int dst, int size, int value) {
    for (int j = 0; j < size; ++j) {
      b.fillRange(dst + j * _kBps, dst + j * _kBps + size, value);
    }
  }

  static void _trueMotion(Uint8List b, int dst, int size) {
    final int top = dst - _kBps;
    final int topLeft = b[top - 1];
    for (int y = 0; y < size; ++y) {
      final int row = dst + y * _kBps;
      final int base = b[row - 1] - topLeft;
      for (int x = 0; x < size; ++x) {
        b[row + x] = _clip8(base + b[top + x]);
      }
    }
  }

  static void _verticalPred(Uint8List b, int dst, int size) {
    for (int j = 0; j < size; ++j) {
      b.setRange(dst + j * _kBps, dst + j * _kBps + size, b, dst - _kBps);
    }
  }

  static void _horizontalPred(Uint8List b, int dst, int size) {
    for (int j = 0; j < size; ++j) {
      final int row = dst + j * _kBps;
      b.fillRange(row, row + size, b[row - 1]);
    }
  }

  static void _predLuma16(int mode, Uint8List b, int dst) {
    switch (mode) {
      case _kDcPred:
        int dc = 16;
        for (int j = 0; j < 16; ++j) {
          dc += b[dst - 1 + j * _kBps] + b[dst + j - _kBps];
        }
        _fill(b, dst, 16, dc >> 5);
      case _kTmPred:
        _trueMotion(b, dst, 16);
      case _kVPred:
        _verticalPred(b, dst, 16);
      case _kHPred:
        _horizontalPred(b, dst, 16);
      case _kDcPredNoTop:
        int dc = 8;
        for (int j = 0; j < 16; ++j) {
          dc += b[dst - 1 + j * _kBps];
        }
        _fill(b, dst, 16, dc >> 4);
      case _kDcPredNoLeft:
        int dc = 8;
        for (int j = 0; j < 16; ++j) {
          dc += b[dst + j - _kBps];
        }
        _fill(b, dst, 16, dc >> 4);
      default:
        _fill(b, dst, 16, 0x80);
    }
  }

  static void _predChroma8(int mode, Uint8List b, int dst) {
    switch (mode) {
      case _kDcPred:
        int dc = 8;
        for (int j = 0; j < 8; ++j) {
          dc += b[dst + j - _kBps] + b[dst - 1 + j * _kBps];
        }
        _fill(b, dst, 8, dc >> 4);
      case _kTmPred:
        _trueMotion(b, dst, 8);
      case _kVPred:
        _verticalPred(b, dst, 8);
      case _kHPred:
        _horizontalPred(b, dst, 8);
      case _kDcPredNoTop:
        int dc = 4;
        for (int j = 0; j < 8; ++j) {
          dc += b[dst - 1 + j * _kBps];
        }
        _fill(b, dst, 8, dc >> 3);
      case _kDcPredNoLeft:
        int dc = 4;
        for (int j = 0; j < 8; ++j) {
          dc += b[dst + j - _kBps];
        }
        _fill(b, dst, 8, dc >> 3);
      default:
        _fill(b, dst, 8, 0x80);
    }
  }

  static int _avg3(int a, int b, int c) => (a + 2 * b + c + 2) >> 2;
  static int _avg2(int a, int b) => (a + b + 1) >> 1;

  static void _predLuma4(int mode, Uint8List b, int dst) {
    const int s = _kBps;
    final int top = dst - s;
    switch (mode) {
      case _kBDcPred:
        int dc = 4;
        for (int i = 0; i < 4; ++i) {
          dc += b[top + i] + b[dst - 1 + i * s];
        }
        _fill(b, dst, 4, dc >> 3);
      case _kBTmPred:
        _trueMotion(b, dst, 4);
      case _kBVePred:
        final int v0 = _avg3(b[top - 1], b[top], b[top + 1]);
        final int v1 = _avg3(b[top], b[top + 1], b[top + 2]);
        final int v2 = _avg3(b[top + 1], b[top + 2], b[top + 3]);
        final int v3 = _avg3(b[top + 2], b[top + 3], b[top + 4]);
        for (int j = 0; j < 4; ++j) {
          final int r = dst + j * s;
          b[r] = v0;
          b[r + 1] = v1;
          b[r + 2] = v2;
          b[r + 3] = v3;
        }
      case _kBHePred:
        final int a = b[dst - 1 - s];
        final int bb = b[dst - 1];
        final int c = b[dst - 1 + s];
        final int d = b[dst - 1 + 2 * s];
        final int e = b[dst - 1 + 3 * s];
        b.fillRange(dst, dst + 4, _avg3(a, bb, c));
        b.fillRange(dst + s, dst + s + 4, _avg3(bb, c, d));
        b.fillRange(dst + 2 * s, dst + 2 * s + 4, _avg3(c, d, e));
        b.fillRange(dst + 3 * s, dst + 3 * s + 4, _avg3(d, e, e));
      case _kBRdPred:
        final int i = b[dst - 1];
        final int j = b[dst - 1 + s];
        final int k = b[dst - 1 + 2 * s];
        final int l = b[dst - 1 + 3 * s];
        final int x = b[top - 1];
        final int a = b[top];
        final int bb = b[top + 1];
        final int c = b[top + 2];
        final int d = b[top + 3];
        b[dst + 3 * s] = _avg3(j, k, l);
        b[dst + 1 + 3 * s] = b[dst + 2 * s] = _avg3(i, j, k);
        b[dst + 2 + 3 * s] = b[dst + 1 + 2 * s] = b[dst + s] = _avg3(x, i, j);
        b[dst + 3 + 3 * s] =
            b[dst + 2 + 2 * s] = b[dst + 1 + s] = b[dst] = _avg3(a, x, i);
        b[dst + 3 + 2 * s] = b[dst + 2 + s] = b[dst + 1] = _avg3(bb, a, x);
        b[dst + 3 + s] = b[dst + 2] = _avg3(c, bb, a);
        b[dst + 3] = _avg3(d, c, bb);
      case _kBVrPred:
        final int i = b[dst - 1];
        final int j = b[dst - 1 + s];
        final int k = b[dst - 1 + 2 * s];
        final int x = b[top - 1];
        final int a = b[top];
        final int bb = b[top + 1];
        final int c = b[top + 2];
        final int d = b[top + 3];
        b[dst] = b[dst + 1 + 2 * s] = _avg2(x, a);
        b[dst + 1] = b[dst + 2 + 2 * s] = _avg2(a, bb);
        b[dst + 2] = b[dst + 3 + 2 * s] = _avg2(bb, c);
        b[dst + 3] = _avg2(c, d);
        b[dst + 3 * s] = _avg3(k, j, i);
        b[dst + 2 * s] = _avg3(j, i, x);
        b[dst + s] = b[dst + 1 + 3 * s] = _avg3(i, x, a);
        b[dst + 1 + s] = b[dst + 2 + 3 * s] = _avg3(x, a, bb);
        b[dst + 2 + s] = b[dst + 3 + 3 * s] = _avg3(a, bb, c);
        b[dst + 3 + s] = _avg3(bb, c, d);
      case _kBLdPred:
        final int a = b[top];
        final int bb = b[top + 1];
        final int c = b[top + 2];
        final int d = b[top + 3];
        final int e = b[top + 4];
        final int f = b[top + 5];
        final int g = b[top + 6];
        final int h = b[top + 7];
        b[dst] = _avg3(a, bb, c);
        b[dst + 1] = b[dst + s] = _avg3(bb, c, d);
        b[dst + 2] = b[dst + 1 + s] = b[dst + 2 * s] = _avg3(c, d, e);
        b[dst + 3] = b[dst + 2 + s] =
            b[dst + 1 + 2 * s] = b[dst + 3 * s] = _avg3(d, e, f);
        b[dst + 3 + s] =
            b[dst + 2 + 2 * s] = b[dst + 1 + 3 * s] = _avg3(e, f, g);
        b[dst + 3 + 2 * s] = b[dst + 2 + 3 * s] = _avg3(f, g, h);
        b[dst + 3 + 3 * s] = _avg3(g, h, h);
      case _kBVlPred:
        final int a = b[top];
        final int bb = b[top + 1];
        final int c = b[top + 2];
        final int d = b[top + 3];
        final int e = b[top + 4];
        final int f = b[top + 5];
        final int g = b[top + 6];
        final int h = b[top + 7];
        b[dst] = _avg2(a, bb);
        b[dst + 1] = b[dst + 2 * s] = _avg2(bb, c);
        b[dst + 2] = b[dst + 1 + 2 * s] = _avg2(c, d);
        b[dst + 3] = b[dst + 2 + 2 * s] = _avg2(d, e);
        b[dst + s] = _avg3(a, bb, c);
        b[dst + 1 + s] = b[dst + 3 * s] = _avg3(bb, c, d);
        b[dst + 2 + s] = b[dst + 1 + 3 * s] = _avg3(c, d, e);
        b[dst + 3 + s] = b[dst + 2 + 3 * s] = _avg3(d, e, f);
        b[dst + 3 + 2 * s] = _avg3(e, f, g);
        b[dst + 3 + 3 * s] = _avg3(f, g, h);
      case _kBHdPred:
        final int i = b[dst - 1];
        final int j = b[dst - 1 + s];
        final int k = b[dst - 1 + 2 * s];
        final int l = b[dst - 1 + 3 * s];
        final int x = b[top - 1];
        final int a = b[top];
        final int bb = b[top + 1];
        final int c = b[top + 2];
        b[dst] = b[dst + 2 + s] = _avg2(i, x);
        b[dst + s] = b[dst + 2 + 2 * s] = _avg2(j, i);
        b[dst + 2 * s] = b[dst + 2 + 3 * s] = _avg2(k, j);
        b[dst + 3 * s] = _avg2(l, k);
        b[dst + 3] = _avg3(a, bb, c);
        b[dst + 2] = _avg3(x, a, bb);
        b[dst + 1] = b[dst + 3 + s] = _avg3(i, x, a);
        b[dst + 1 + s] = b[dst + 3 + 2 * s] = _avg3(j, i, x);
        b[dst + 1 + 2 * s] = b[dst + 3 + 3 * s] = _avg3(k, j, i);
        b[dst + 1 + 3 * s] = _avg3(l, k, j);
      default: // _kBHuPred
        final int i = b[dst - 1];
        final int j = b[dst - 1 + s];
        final int k = b[dst - 1 + 2 * s];
        final int l = b[dst - 1 + 3 * s];
        b[dst] = _avg2(i, j);
        b[dst + 2] = b[dst + s] = _avg2(j, k);
        b[dst + 2 + s] = b[dst + 2 * s] = _avg2(k, l);
        b[dst + 1] = _avg3(i, j, k);
        b[dst + 3] = b[dst + 1 + s] = _avg3(j, k, l);
        b[dst + 3 + s] = b[dst + 1 + 2 * s] = _avg3(k, l, l);
        b[dst + 3 + 2 * s] = b[dst + 2 + 2 * s] = b[dst + 3 * s] =
            b[dst + 1 + 3 * s] = b[dst + 2 + 3 * s] = b[dst + 3 + 3 * s] = l;
    }
  }

  // ---------------------------------------------------------------------------
  // Loop filter
  // ---------------------------------------------------------------------------

  void _doFilter(Int32List fInfo, int mbX, int mbY, Uint8List yp, Uint8List up,
      Uint8List vp, int yStride, int uvStride) {
    final int f = (mbY * _mbW + mbX) * 4;
    final int limit = fInfo[f];
    if (limit == 0) return;
    final int ilevel = fInfo[f + 1];
    final bool inner = fInfo[f + 2] != 0;
    final int hevThresh = fInfo[f + 3];
    final int yDst = mbY * 16 * yStride + mbX * 16;
    if (_filterType == 1) {
      if (mbX > 0) _simpleHFilter16(yp, yDst, yStride, limit + 4);
      if (inner) {
        for (int k = 1; k <= 3; ++k) {
          _simpleHFilter16(yp, yDst + 4 * k, yStride, limit);
        }
      }
      if (mbY > 0) _simpleVFilter16(yp, yDst, yStride, limit + 4);
      if (inner) {
        for (int k = 1; k <= 3; ++k) {
          _simpleVFilter16(yp, yDst + 4 * k * yStride, yStride, limit);
        }
      }
    } else {
      final int uvDst = mbY * 8 * uvStride + mbX * 8;
      if (mbX > 0) {
        _filterLoop26(yp, yDst, 1, yStride, 16, limit + 4, ilevel, hevThresh);
        _filterLoop26(up, uvDst, 1, uvStride, 8, limit + 4, ilevel, hevThresh);
        _filterLoop26(vp, uvDst, 1, uvStride, 8, limit + 4, ilevel, hevThresh);
      }
      if (inner) {
        for (int k = 1; k <= 3; ++k) {
          _filterLoop24(
              yp, yDst + 4 * k, 1, yStride, 16, limit, ilevel, hevThresh);
        }
        _filterLoop24(up, uvDst + 4, 1, uvStride, 8, limit, ilevel, hevThresh);
        _filterLoop24(vp, uvDst + 4, 1, uvStride, 8, limit, ilevel, hevThresh);
      }
      if (mbY > 0) {
        _filterLoop26(yp, yDst, yStride, 1, 16, limit + 4, ilevel, hevThresh);
        _filterLoop26(up, uvDst, uvStride, 1, 8, limit + 4, ilevel, hevThresh);
        _filterLoop26(vp, uvDst, uvStride, 1, 8, limit + 4, ilevel, hevThresh);
      }
      if (inner) {
        for (int k = 1; k <= 3; ++k) {
          _filterLoop24(yp, yDst + 4 * k * yStride, yStride, 1, 16, limit,
              ilevel, hevThresh);
        }
        _filterLoop24(
            up, uvDst + 4 * uvStride, uvStride, 1, 8, limit, ilevel, hevThresh);
        _filterLoop24(
            vp, uvDst + 4 * uvStride, uvStride, 1, 8, limit, ilevel, hevThresh);
      }
    }
  }

  static int _sclip1(int v) => v < -128 ? -128 : (v > 127 ? 127 : v);
  static int _sclip2(int v) => v < -16 ? -16 : (v > 15 ? 15 : v);

  static void _doFilter2(Uint8List b, int p, int step) {
    final int p1 = b[p - 2 * step];
    final int p0 = b[p - step];
    final int q0 = b[p];
    final int q1 = b[p + step];
    final int a = 3 * (q0 - p0) + _sclip1(p1 - q1);
    final int a1 = _sclip2(_asr(a + 4, 3));
    final int a2 = _sclip2(_asr(a + 3, 3));
    b[p - step] = _clip8(p0 + a2);
    b[p] = _clip8(q0 - a1);
  }

  static void _doFilter4(Uint8List b, int p, int step) {
    final int p1 = b[p - 2 * step];
    final int p0 = b[p - step];
    final int q0 = b[p];
    final int q1 = b[p + step];
    final int a = 3 * (q0 - p0);
    final int a1 = _sclip2(_asr(a + 4, 3));
    final int a2 = _sclip2(_asr(a + 3, 3));
    final int a3 = _asr(a1 + 1, 1);
    b[p - 2 * step] = _clip8(p1 + a3);
    b[p - step] = _clip8(p0 + a2);
    b[p] = _clip8(q0 - a1);
    b[p + step] = _clip8(q1 - a3);
  }

  static void _doFilter6(Uint8List b, int p, int step) {
    final int p2 = b[p - 3 * step];
    final int p1 = b[p - 2 * step];
    final int p0 = b[p - step];
    final int q0 = b[p];
    final int q1 = b[p + step];
    final int q2 = b[p + 2 * step];
    final int a = _sclip1(3 * (q0 - p0) + _sclip1(p1 - q1));
    final int a1 = _asr(27 * a + 63, 7);
    final int a2 = _asr(18 * a + 63, 7);
    final int a3 = _asr(9 * a + 63, 7);
    b[p - 3 * step] = _clip8(p2 + a3);
    b[p - 2 * step] = _clip8(p1 + a2);
    b[p - step] = _clip8(p0 + a1);
    b[p] = _clip8(q0 - a1);
    b[p + step] = _clip8(q1 - a2);
    b[p + 2 * step] = _clip8(q2 - a3);
  }

  static bool _hev(Uint8List b, int p, int step, int thresh) {
    final int p1 = b[p - 2 * step];
    final int p0 = b[p - step];
    final int q0 = b[p];
    final int q1 = b[p + step];
    return (p1 - p0).abs() > thresh || (q1 - q0).abs() > thresh;
  }

  static bool _needsFilter(Uint8List b, int p, int step, int t) {
    final int p1 = b[p - 2 * step];
    final int p0 = b[p - step];
    final int q0 = b[p];
    final int q1 = b[p + step];
    return 4 * (p0 - q0).abs() + (p1 - q1).abs() <= t;
  }

  static bool _needsFilter2(Uint8List b, int p, int step, int t, int it) {
    final int p3 = b[p - 4 * step];
    final int p2 = b[p - 3 * step];
    final int p1 = b[p - 2 * step];
    final int p0 = b[p - step];
    final int q0 = b[p];
    final int q1 = b[p + step];
    final int q2 = b[p + 2 * step];
    final int q3 = b[p + 3 * step];
    if (4 * (p0 - q0).abs() + (p1 - q1).abs() > t) return false;
    return (p3 - p2).abs() <= it &&
        (p2 - p1).abs() <= it &&
        (p1 - p0).abs() <= it &&
        (q3 - q2).abs() <= it &&
        (q2 - q1).abs() <= it &&
        (q1 - q0).abs() <= it;
  }

  static void _simpleVFilter16(Uint8List b, int p, int stride, int thresh) {
    final int thresh2 = 2 * thresh + 1;
    for (int i = 0; i < 16; ++i) {
      if (_needsFilter(b, p + i, stride, thresh2)) _doFilter2(b, p + i, stride);
    }
  }

  static void _simpleHFilter16(Uint8List b, int p, int stride, int thresh) {
    final int thresh2 = 2 * thresh + 1;
    for (int i = 0; i < 16; ++i) {
      if (_needsFilter(b, p + i * stride, 1, thresh2)) {
        _doFilter2(b, p + i * stride, 1);
      }
    }
  }

  /// Macroblock-edge filter: [hstride] crosses the edge, [vstride] walks it.
  static void _filterLoop26(Uint8List b, int p, int hstride, int vstride,
      int size, int thresh, int ithresh, int hevThresh) {
    final int thresh2 = 2 * thresh + 1;
    for (int i = 0; i < size; ++i) {
      if (_needsFilter2(b, p, hstride, thresh2, ithresh)) {
        if (_hev(b, p, hstride, hevThresh)) {
          _doFilter2(b, p, hstride);
        } else {
          _doFilter6(b, p, hstride);
        }
      }
      p += vstride;
    }
  }

  /// Inner-edge filter: [hstride] crosses the edge, [vstride] walks it.
  static void _filterLoop24(Uint8List b, int p, int hstride, int vstride,
      int size, int thresh, int ithresh, int hevThresh) {
    final int thresh2 = 2 * thresh + 1;
    for (int i = 0; i < size; ++i) {
      if (_needsFilter2(b, p, hstride, thresh2, ithresh)) {
        if (_hev(b, p, hstride, hevThresh)) {
          _doFilter2(b, p, hstride);
        } else {
          _doFilter4(b, p, hstride);
        }
      }
      p += vstride;
    }
  }
}

/// Arithmetic (sign-preserving) right shift, identical on the VM and the web.
///
/// dart2js treats the operand of `>>` as an unsigned 32-bit value, so a
/// negative number must never be shifted directly.
int _asr(int v, int n) => v >= 0 ? v >> n : -((-v - 1) >> n) - 1;

/// VP8 boolean entropy decoder (RFC 6386, section 7).
///
/// Uses a 16-bit window so values never exceed 2^16 on any platform.
class _Vp8BitReader {
  final Uint8List _buf;
  int _pos;
  final int _end;
  int _value = 0;
  int _range = 255;
  int _bitCount = 0;

  _Vp8BitReader(this._buf, this._pos, int end)
      : _end = end > _buf.length ? _buf.length : end {
    _value = (_next() << 8) | _next();
  }

  int _next() => _pos < _end ? _buf[_pos++] : 0;

  /// Decodes one bool whose probability of being zero is `prob / 256`.
  int getBit(int prob) {
    final int split = 1 + (((_range - 1) * prob) >> 8);
    final int bigSplit = split << 8;
    int bit;
    if (_value >= bigSplit) {
      _range -= split;
      _value -= bigSplit;
      bit = 1;
    } else {
      _range = split;
      bit = 0;
    }
    if (_range < 128) {
      final int shift = _kNorm[_range];
      _range <<= shift;
      _value = (_value << shift) & 0xffff;
      _bitCount += shift;
      if (_bitCount >= 8) {
        _bitCount -= 8;
        _value |= _next() << _bitCount;
      }
    }
    return bit;
  }

  /// Reads an unsigned [bits]-bit literal, MSB first.
  int getValue(int bits) {
    int v = 0;
    while (bits-- > 0) {
      v |= getBit(0x80) << bits;
    }
    return v;
  }

  /// Reads a [bits]-bit magnitude followed by a sign bit.
  int getSignedValue(int bits) {
    final int value = getValue(bits);
    return getBit(0x80) == 1 ? -value : value;
  }
}

/// Normalization shifts for ranges 0..127 (`7 - floor(log2(range))`).
final Uint8List _kNorm = () {
  final Uint8List t = Uint8List(128);
  for (int r = 1; r < 128; ++r) {
    int shift = 0;
    int v = r;
    while (v < 128) {
      v <<= 1;
      ++shift;
    }
    t[r] = shift;
  }
  return t;
}();

const int _kNumMbSegments = 4;
const int _kNumTypes = 4;
const int _kNumBands = 8;
const int _kNumBModes = 10;

const int _kBps = 32;
const int _kYuvSize = _kBps * 17 + _kBps * 9;
const int _kYOff = _kBps * 1 + 8;
const int _kUOff = _kYOff + _kBps * 16 + _kBps;
const int _kVOff = _kUOff + 16;

// Intra prediction modes.
const int _kBDcPred = 0;
const int _kBTmPred = 1;
const int _kBVePred = 2;
const int _kBHePred = 3;
const int _kBRdPred = 4;
const int _kBVrPred = 5;
const int _kBLdPred = 6;
const int _kBVlPred = 7;
const int _kBHdPred = 8;
const int _kDcPred = _kBDcPred;
const int _kVPred = _kBVePred;
const int _kHPred = _kBHePred;
const int _kTmPred = _kBTmPred;
const int _kDcPredNoTop = 4;
const int _kDcPredNoLeft = 5;
const int _kDcPredNoTopLeft = 6;

const List<int> _kYModesIntra4 = <int>[
  -_kBDcPred, 1, -_kBTmPred, 2, -_kBVePred, 3, 4, 6, -_kBHePred, 5, //
  -_kBRdPred, -_kBVrPred, -_kBLdPred, 7, -_kBVlPred, 8, -_kBHdPred, -9,
];

const List<int> _kZigzag = <int>[
  0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15, //
];

const List<int> _kBands = <int>[
  0, 1, 2, 3, 6, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 7, 0, //
];

const List<List<int>> _kCat3456 = <List<int>>[
  <int>[173, 148, 140],
  <int>[176, 155, 140, 135],
  <int>[180, 157, 141, 134, 130],
  <int>[254, 254, 243, 230, 196, 177, 153, 140, 133, 130, 129],
];

const List<int> _kScan = <int>[
  0 + 0 * _kBps, 4 + 0 * _kBps, 8 + 0 * _kBps, 12 + 0 * _kBps, //
  0 + 4 * _kBps, 4 + 4 * _kBps, 8 + 4 * _kBps, 12 + 4 * _kBps,
  0 + 8 * _kBps, 4 + 8 * _kBps, 8 + 8 * _kBps, 12 + 8 * _kBps,
  0 + 12 * _kBps, 4 + 12 * _kBps, 8 + 12 * _kBps, 12 + 12 * _kBps,
];
