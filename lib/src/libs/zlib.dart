import 'dart:typed_data';

import 'deflate.dart';

class ZLibCodec {
  final int level;
  final bool verifyChecksum;

  const ZLibCodec({this.level = 6, this.verifyChecksum = true});

  Uint8List encode(List<int> input) => zlibEncode(input, level: level);

  Uint8List decode(List<int> input) => zlibDecode(
        input is Uint8List ? input : Uint8List.fromList(input),
        verifyChecksum: verifyChecksum,
      );
}

Uint8List zlibDecode(Uint8List bytes, {bool verifyChecksum = true}) {
  if (bytes.length < 6) {
    throw const FormatException('ZLib stream is too short.');
  }
  final int cmf = bytes[0];
  final int flg = bytes[1];
  if ((cmf & 0x0f) != 8) {
    throw const FormatException('Unsupported ZLib compression method.');
  }
  if (((cmf << 8) + flg) % 31 != 0) {
    throw const FormatException('Invalid ZLib header check bits.');
  }
  if ((flg & 0x20) != 0) {
    throw const FormatException('Preset ZLib dictionaries are not supported.');
  }

  final Uint8List deflateBytes =
      Uint8List.sublistView(bytes, 2, bytes.length - 4);
  final Uint8List output = _inflateRaw(deflateBytes);

  if (verifyChecksum) {
    final int expected = _readUint32(bytes, bytes.length - 4);
    final int actual = adler32(output);
    if (expected != actual) {
      throw const FormatException('Invalid ZLib Adler-32 checksum.');
    }
  }

  return output;
}

/// Compresses [bytes] into a zlib stream (RFC 1950) using the pure Dart
/// DEFLATE encoder (LZ77 + Huffman), safe for the VM and the Web.
Uint8List zlibEncode(List<int> bytes, {int level = 6}) {
  final int effective = level < 0 ? 6 : level;
  final Uint8List body = deflateRaw(bytes, level: effective);
  final Uint8List out = Uint8List(body.length + 6);
  out[0] = 0x78;
  // FLEVEL hint + FCHECK so that (CMF << 8 | FLG) % 31 == 0.
  final int flevel =
      effective <= 1 ? 0 : (effective < 6 ? 1 : (effective == 6 ? 2 : 3));
  int flg = flevel << 6;
  flg += 31 - ((0x78 << 8 | flg) % 31);
  out[1] = flg;
  out.setRange(2, 2 + body.length, body);
  final int checksum = adler32(bytes);
  final int p = body.length + 2;
  out[p] = (checksum >> 24) & 0xff;
  out[p + 1] = (checksum >> 16) & 0xff;
  out[p + 2] = (checksum >> 8) & 0xff;
  out[p + 3] = checksum & 0xff;
  return out;
}

/// Encodes [bytes] as a zlib stream made only of stored (uncompressed)
/// DEFLATE blocks.
Uint8List zlibEncodeStored(List<int> bytes) {
  final BytesBuilder builder = BytesBuilder(copy: false);
  builder.addByte(0x78);
  builder.addByte(0x01);

  int offset = 0;
  while (offset < bytes.length || bytes.isEmpty && offset == 0) {
    final int remaining = bytes.length - offset;
    final int blockLength = remaining > 0xffff ? 0xffff : remaining;
    final bool isFinal = offset + blockLength >= bytes.length;
    builder.addByte(isFinal ? 0x01 : 0x00);
    builder.addByte(blockLength & 0xff);
    builder.addByte((blockLength >> 8) & 0xff);
    final int inverted = blockLength ^ 0xffff;
    builder.addByte(inverted & 0xff);
    builder.addByte((inverted >> 8) & 0xff);
    if (blockLength > 0) {
      builder.add(bytes.sublist(offset, offset + blockLength));
    }
    offset += blockLength;
    if (bytes.isEmpty) {
      break;
    }
  }

  final int checksum = adler32(bytes);
  builder.addByte((checksum >> 24) & 0xff);
  builder.addByte((checksum >> 16) & 0xff);
  builder.addByte((checksum >> 8) & 0xff);
  builder.addByte(checksum & 0xff);
  return builder.takeBytes();
}

int adler32(List<int> bytes) {
  final Uint8List data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  int a = 1;
  int b = 0;
  final int n = data.length;
  int i = 0;
  // zlib's NMAX: 5552 bytes can be summed before the modulo without
  // exceeding 2^32 (and stays far below 2^53 with dart2js).
  while (i < n) {
    final int end = i + 5552 < n ? i + 5552 : n;
    for (; i < end; i++) {
      a += data[i];
      b += a;
    }
    a %= 65521;
    b %= 65521;
  }
  return ((b << 16) | a) & 0xffffffff;
}

const FormatException _eofError =
    FormatException('Unexpected end of DEFLATE stream.');
const FormatException _badCodeError =
    FormatException('Invalid DEFLATE Huffman code.');

/// Table-driven inflate (RFC 1951), in the style of zlib/fflate: Huffman
/// codes are decoded with one lookup indexed by the next bits, the bit
/// buffer lives in locals (always below 2^31, safe with dart2js) and the
/// output is a growing [Uint8List].
Uint8List _inflateRaw(Uint8List bytes) => _Inflater(bytes).run();

class _Table {
  /// Entries `(codeLength << 16) | symbol`; 0 marks an unused code.
  final Int32List entries;
  final int bits;

  const _Table(this.entries, this.bits);
}

_Table _buildTable(List<int> codeLengths) {
  int maxBits = 0;
  for (final int length in codeLengths) {
    if (length > maxBits) maxBits = length;
  }
  if (maxBits == 0) {
    return _Table(Int32List(2), 1);
  }
  final List<int> blCount = List<int>.filled(maxBits + 1, 0);
  for (final int length in codeLengths) {
    if (length > 0) blCount[length]++;
  }
  final List<int> nextCode = List<int>.filled(maxBits + 1, 0);
  int code = 0;
  for (int bits = 1; bits <= maxBits; bits++) {
    code = (code + blCount[bits - 1]) << 1;
    nextCode[bits] = code;
  }
  final int size = 1 << maxBits;
  final Int32List entries = Int32List(size);
  for (int symbol = 0; symbol < codeLengths.length; symbol++) {
    final int length = codeLengths[symbol];
    if (length == 0) continue;
    final int reversed = _reverseBits(nextCode[length]++, length);
    final int entry = (length << 16) | symbol;
    for (int i = reversed; i < size; i += 1 << length) {
      entries[i] = entry;
    }
  }
  return _Table(entries, maxBits);
}

class _Inflater {
  final Uint8List _src;
  int _pos = 0;
  int _buf = 0;
  int _cnt = 0;

  /// Zero bytes appended past the end of the input (look-ahead only).
  int _virtual = 0;
  Uint8List _out;
  int _len = 0;

  _Inflater(this._src)
      : _out = Uint8List(_src.length < 1024 ? 4096 : _src.length * 4);

  Uint8List run() {
    bool isFinal = false;
    while (!isFinal) {
      isFinal = _bits(1) == 1;
      final int blockType = _bits(2);
      switch (blockType) {
        case 0:
          _stored();
          break;
        case 1:
          _codes(_fixedLiteralLengthTable, _fixedDistanceTable);
          break;
        case 2:
          _dynamic();
          break;
        default:
          throw const FormatException('Invalid DEFLATE block type.');
      }
    }
    return _len == _out.length ? _out : _out.sublist(0, _len);
  }

  int _bits(int count) {
    while (_cnt < count) {
      if (_pos < _src.length) {
        _buf |= _src[_pos++] << _cnt;
      } else {
        _virtual++;
      }
      _cnt += 8;
    }
    final int value = _buf & ((1 << count) - 1);
    _buf >>= count;
    _cnt -= count;
    if (_virtual != 0 && _cnt < _virtual * 8) throw _eofError;
    return value;
  }

  int _symbol(_Table table) {
    final int bits = table.bits;
    while (_cnt < bits) {
      if (_pos < _src.length) {
        _buf |= _src[_pos++] << _cnt;
      } else {
        _virtual++;
      }
      _cnt += 8;
    }
    final int entry = table.entries[_buf & ((1 << bits) - 1)];
    final int length = entry >> 16;
    if (length == 0) throw _badCodeError;
    _buf >>= length;
    _cnt -= length;
    if (_virtual != 0 && _cnt < _virtual * 8) throw _eofError;
    return entry & 0xffff;
  }

  void _ensure(int extra) {
    if (_len + extra <= _out.length) return;
    int size = _out.length * 2;
    if (size < _len + extra) size = _len + extra;
    final Uint8List grown = Uint8List(size);
    grown.setRange(0, _len, _out);
    _out = grown;
  }

  void _stored() {
    // Drop the bits up to the byte boundary and give back the whole bytes
    // already read into the bit buffer.
    final int drop = _cnt & 7;
    _buf >>= drop;
    _cnt -= drop;
    final int buffered = (_cnt >> 3) - _virtual;
    if (buffered < 0) throw _eofError;
    _pos -= buffered;
    _buf = 0;
    _cnt = 0;
    _virtual = 0;
    if (_pos + 4 > _src.length) throw _eofError;
    final int length = _src[_pos] | (_src[_pos + 1] << 8);
    final int invertedLength = _src[_pos + 2] | (_src[_pos + 3] << 8);
    _pos += 4;
    if ((length ^ 0xffff) != invertedLength) {
      throw const FormatException('Invalid DEFLATE stored block length.');
    }
    if (_pos + length > _src.length) throw _eofError;
    _ensure(length);
    _out.setRange(_len, _len + length, _src, _pos);
    _pos += length;
    _len += length;
  }

  void _dynamic() {
    final int literalLengthCount = _bits(5) + 257;
    final int distanceCount = _bits(5) + 1;
    final int codeLengthCount = _bits(4) + 4;
    const List<int> codeLengthOrder = <int>[
      16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15, //
    ];
    final List<int> codeLengthLengths = List<int>.filled(19, 0);
    for (int i = 0; i < codeLengthCount; i++) {
      codeLengthLengths[codeLengthOrder[i]] = _bits(3);
    }
    final _Table codeLengthTable = _buildTable(codeLengthLengths);
    final int total = literalLengthCount + distanceCount;
    final List<int> lengths = List<int>.filled(total, 0);
    int n = 0;
    while (n < total) {
      final int symbol = _symbol(codeLengthTable);
      if (symbol <= 15) {
        lengths[n++] = symbol;
      } else if (symbol == 16) {
        if (n == 0) {
          throw const FormatException('Invalid DEFLATE repeat code.');
        }
        final int repeat = _bits(2) + 3;
        final int previous = lengths[n - 1];
        for (int i = 0; i < repeat; i++) {
          if (n >= total) {
            throw const FormatException('Invalid DEFLATE repeat code.');
          }
          lengths[n++] = previous;
        }
      } else if (symbol == 17 || symbol == 18) {
        final int repeat = symbol == 17 ? _bits(3) + 3 : _bits(7) + 11;
        if (n + repeat > total) {
          throw const FormatException('Invalid DEFLATE repeat code.');
        }
        n += repeat; // already zero
      } else {
        throw const FormatException('Invalid DEFLATE code length symbol.');
      }
    }
    _codes(_buildTable(lengths.sublist(0, literalLengthCount)),
        _buildTable(lengths.sublist(literalLengthCount, total)));
  }

  /// Decodes one Huffman-coded block. The hot loop keeps the state in
  /// locals and writes it back at the end.
  void _codes(_Table literalLength, _Table distance) {
    final Uint8List src = _src;
    final int srcLength = src.length;
    int pos = _pos;
    int buf = _buf;
    int cnt = _cnt;
    int virtual = _virtual;
    Uint8List out = _out;
    int len = _len;
    final Int32List lt = literalLength.entries;
    final int lb = literalLength.bits;
    final int lm = (1 << lb) - 1;
    final Int32List dt = distance.entries;
    final int db = distance.bits;
    final int dm = (1 << db) - 1;
    while (true) {
      while (cnt < lb) {
        if (pos < srcLength) {
          buf |= src[pos++] << cnt;
        } else {
          virtual++;
        }
        cnt += 8;
      }
      int entry = lt[buf & lm];
      int codeLength = entry >> 16;
      if (codeLength == 0) throw _badCodeError;
      buf >>= codeLength;
      cnt -= codeLength;
      if (virtual != 0 && cnt < virtual * 8) throw _eofError;
      final int symbol = entry & 0xffff;
      if (symbol < 256) {
        if (len == out.length) {
          _len = len;
          _ensure(1);
          out = _out;
        }
        out[len++] = symbol;
        continue;
      }
      if (symbol == 256) break;
      if (symbol > 285) {
        throw const FormatException('Invalid DEFLATE length symbol.');
      }
      final int lengthIndex = symbol - 257;
      int length = _lengthBases[lengthIndex];
      int extra = _lengthExtraBits[lengthIndex];
      if (extra > 0) {
        while (cnt < extra) {
          if (pos < srcLength) {
            buf |= src[pos++] << cnt;
          } else {
            virtual++;
          }
          cnt += 8;
        }
        length += buf & ((1 << extra) - 1);
        buf >>= extra;
        cnt -= extra;
        if (virtual != 0 && cnt < virtual * 8) throw _eofError;
      }
      while (cnt < db) {
        if (pos < srcLength) {
          buf |= src[pos++] << cnt;
        } else {
          virtual++;
        }
        cnt += 8;
      }
      entry = dt[buf & dm];
      codeLength = entry >> 16;
      if (codeLength == 0) throw _badCodeError;
      buf >>= codeLength;
      cnt -= codeLength;
      if (virtual != 0 && cnt < virtual * 8) throw _eofError;
      final int distanceSymbol = entry & 0xffff;
      if (distanceSymbol >= 30) {
        throw const FormatException('Invalid DEFLATE distance symbol.');
      }
      int dist = _distanceBases[distanceSymbol];
      extra = _distanceExtraBits[distanceSymbol];
      if (extra > 0) {
        while (cnt < extra) {
          if (pos < srcLength) {
            buf |= src[pos++] << cnt;
          } else {
            virtual++;
          }
          cnt += 8;
        }
        dist += buf & ((1 << extra) - 1);
        buf >>= extra;
        cnt -= extra;
        if (virtual != 0 && cnt < virtual * 8) throw _eofError;
      }
      if (dist > len) {
        throw const FormatException('Invalid DEFLATE backward distance.');
      }
      if (len + length > out.length) {
        _len = len;
        _ensure(length);
        out = _out;
      }
      int from = len - dist;
      final int end = len + length;
      while (len < end) {
        out[len++] = out[from++];
      }
    }
    _pos = pos;
    _buf = buf;
    _cnt = cnt;
    _virtual = virtual;
    _out = out;
    _len = len;
  }
}

int _reverseBits(int value, int length) {
  int reversed = 0;
  for (int i = 0; i < length; i++) {
    reversed = (reversed << 1) | (value & 1);
    value >>= 1;
  }
  return reversed;
}

int _readUint32(Uint8List bytes, int offset) =>
    (bytes[offset] << 24) |
    (bytes[offset + 1] << 16) |
    (bytes[offset + 2] << 8) |
    bytes[offset + 3];

final _Table _fixedLiteralLengthTable = _buildTable(<int>[
  ...List<int>.filled(144, 8),
  ...List<int>.filled(112, 9),
  ...List<int>.filled(24, 7),
  ...List<int>.filled(8, 8),
]);

final _Table _fixedDistanceTable = _buildTable(List<int>.filled(32, 5));

const List<int> _lengthBases = <int>[
  3,
  4,
  5,
  6,
  7,
  8,
  9,
  10,
  11,
  13,
  15,
  17,
  19,
  23,
  27,
  31,
  35,
  43,
  51,
  59,
  67,
  83,
  99,
  115,
  131,
  163,
  195,
  227,
  258,
];

const List<int> _lengthExtraBits = <int>[
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  1,
  1,
  1,
  1,
  2,
  2,
  2,
  2,
  3,
  3,
  3,
  3,
  4,
  4,
  4,
  4,
  5,
  5,
  5,
  5,
  0,
];

const List<int> _distanceBases = <int>[
  1,
  2,
  3,
  4,
  5,
  7,
  9,
  13,
  17,
  25,
  33,
  49,
  65,
  97,
  129,
  193,
  257,
  385,
  513,
  769,
  1025,
  1537,
  2049,
  3073,
  4097,
  6145,
  8193,
  12289,
  16385,
  24577,
];

const List<int> _distanceExtraBits = <int>[
  0,
  0,
  0,
  0,
  1,
  1,
  2,
  2,
  3,
  3,
  4,
  4,
  5,
  5,
  6,
  6,
  7,
  7,
  8,
  8,
  9,
  9,
  10,
  10,
  11,
  11,
  12,
  12,
  13,
  13,
];
