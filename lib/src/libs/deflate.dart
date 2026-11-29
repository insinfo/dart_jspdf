import 'dart:typed_data';

/// Pure Dart DEFLATE (RFC 1951) encoder, safe for the Dart VM and dart2js.
///
/// Uses LZ77 with hash chains and lazy matching, and emits each block with
/// the cheapest of stored, fixed-Huffman or dynamic-Huffman coding. All
/// bit operations stay within 31 bits so results are identical on the VM
/// (64-bit ints) and on the Web (32-bit JS bit operations).
///
/// This replaces the role of `fflate`/`pako` in the original jsPDF.

/// Compresses [input] into a raw DEFLATE stream.
///
/// [level] ranges from 0 (stored blocks only) to 9 (best compression).
Uint8List deflateRaw(List<int> input, {int level = 6}) {
  final Uint8List data = input is Uint8List ? input : Uint8List.fromList(input);
  final _BitWriter writer = _BitWriter(data.length ~/ 2 + 64);
  if (level <= 0 || data.isEmpty) {
    _writeStoredBlocks(writer, data, 0, data.length, isLast: true);
    return writer.takeBytes();
  }
  final _Lz77 lz = _Lz77(data, _levelConfigs[level > 9 ? 9 : level]);
  int blockStart = 0;
  while (true) {
    final bool more = lz.fill(_maxSymbolsPerBlock);
    final int blockEnd = lz.position;
    _writeBestBlock(writer, lz, data, blockStart, blockEnd, isLast: !more);
    blockStart = blockEnd;
    lz.resetBlock();
    if (!more) break;
  }
  return writer.takeBytes();
}

// ---------------------------------------------------------------------------
// Tables (RFC 1951 §3.2.5)
// ---------------------------------------------------------------------------

const List<int> _lengthBase = <int>[
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, //
  35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
];
const List<int> _lengthExtra = <int>[
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, //
  3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
];
const List<int> _distBase = <int>[
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, //
  257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289,
  16385, 24577,
];
const List<int> _distExtra = <int>[
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, //
  7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
];
const List<int> _codeLengthOrder = <int>[
  16,
  17,
  18,
  0,
  8,
  7,
  9,
  6,
  10,
  5,
  11,
  4,
  12,
  3,
  13,
  2,
  14,
  1,
  15,
];

/// Length (3..258) → length symbol index (0..28).
final Uint8List _lengthToCode = () {
  final Uint8List table = Uint8List(259);
  for (int code = 0; code < 29; code++) {
    final int end = code == 28 ? 259 : _lengthBase[code + 1];
    for (int len = _lengthBase[code]; len < end && len < 259; len++) {
      table[len] = code;
    }
  }
  table[258] = 28;
  return table;
}();

int _distanceCode(int dist) {
  // Binary search over _distBase.
  int lo = 0;
  int hi = 29;
  while (lo < hi) {
    final int mid = (lo + hi + 1) >> 1;
    if (_distBase[mid] <= dist) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return lo;
}

final Uint8List _fixedLiteralLengths = () {
  final Uint8List l = Uint8List(288);
  for (int i = 0; i < 288; i++) {
    l[i] = i < 144 ? 8 : (i < 256 ? 9 : (i < 280 ? 7 : 8));
  }
  return l;
}();
final Uint8List _fixedDistanceLengths = Uint8List(30)..fillRange(0, 30, 5);

// ---------------------------------------------------------------------------
// LZ77
// ---------------------------------------------------------------------------

const int _windowSize = 32768;
const int _windowMask = _windowSize - 1;
const int _hashBits = 15;
const int _hashSize = 1 << _hashBits;
const int _hashMask = _hashSize - 1;
const int _minMatch = 3;
const int _maxMatch = 258;
const int _maxSymbolsPerBlock = 16384;

class _LevelConfig {
  final int maxChain;
  final int niceLength;
  final bool lazy;
  const _LevelConfig(this.maxChain, this.niceLength, {this.lazy = true});
}

const List<_LevelConfig> _levelConfigs = <_LevelConfig>[
  _LevelConfig(0, 0, lazy: false),
  _LevelConfig(4, 8, lazy: false),
  _LevelConfig(8, 16, lazy: false),
  _LevelConfig(16, 32, lazy: false),
  _LevelConfig(16, 32),
  _LevelConfig(32, 64),
  _LevelConfig(128, 128),
  _LevelConfig(256, 192),
  _LevelConfig(1024, 258),
  _LevelConfig(4096, 258),
];

/// Scratch tables shared by all calls (deflate is synchronous). [_head]
/// stores positions plus a per-call [_Lz77._base], so entries left by
/// earlier calls are negative after subtracting the base and read as
/// "empty", exactly like a freshly cleared table (no per-call allocation or
/// clearing). [_prev] is only read for positions inserted in the same call.
final Int32List _head = Int32List(_hashSize);
final Int32List _prev = Int32List(_windowSize);
final Uint16List _lits = Uint16List(_maxSymbolsPerBlock);
final Uint16List _dists = Uint16List(_maxSymbolsPerBlock);
int _nextBase = 0;

class _Lz77 {
  final Uint8List data;
  final _LevelConfig config;
  final Int32List head = _head;
  final Int32List prev = _prev;

  /// Symbols of the current block: literal (0..255) or length (>=3 stored as
  /// length + 256 marker) with matching distance in [dists].
  final Uint16List lits = _lits;
  final Uint16List dists = _dists;
  int count = 0;
  int position = 0;

  /// Offset added to the positions stored in [head] by this call.
  final int _base;

  _Lz77(this.data, this.config) : _base = _reserveBase(data.length);

  static int _reserveBase(int length) {
    // Stored values must stay below 2^31 (Int32List).
    if (_nextBase + length + _windowSize + 1 > 0x7fffffff) {
      _head.fillRange(0, _hashSize, 0);
      _nextBase = 0;
    }
    final int base = _nextBase + _windowSize + 1;
    _nextBase = base + length;
    return base;
  }

  void resetBlock() => count = 0;

  int _hashAt(int i) =>
      (((data[i] << 10) ^ (data[i + 1] << 5) ^ data[i + 2]) & _hashMask);

  void _insert(int i) {
    if (i + _minMatch > data.length) return;
    final int h = _hashAt(i);
    final int previous = head[h] - _base; // < 0: empty (earlier call)
    prev[i & _windowMask] = previous < 0 ? -1 : previous;
    head[h] = i + _base;
  }

  /// Longest match at [i] (returns length; distance in [_matchDist]).
  int _matchDist = 0;
  int _longestMatch(int i, int prevLength) {
    final int end = data.length;
    if (i + _minMatch > end) return 0;
    final int maxLen = end - i < _maxMatch ? end - i : _maxMatch;
    if (prevLength >= maxLen) return 0;
    int best = prevLength;
    int chain = config.maxChain;
    if (prevLength >= config.niceLength) chain >>= 2;
    int candidate = head[_hashAt(i)] - _base;
    if (candidate < 0) candidate = -1;
    final int limit = i - _windowSize;
    while (candidate >= 0 && candidate > limit && chain-- > 0) {
      if (data[candidate + best] == data[i + best] &&
          data[candidate] == data[i] &&
          data[candidate + 1] == data[i + 1]) {
        int len = 2;
        while (len < maxLen && data[candidate + len] == data[i + len]) {
          len++;
        }
        if (len > best) {
          best = len;
          _matchDist = i - candidate;
          if (len >= maxLen || len >= config.niceLength) break;
        }
      }
      final int next = prev[candidate & _windowMask];
      if (next >= candidate) break;
      candidate = next;
    }
    return best > prevLength ? best : 0;
  }

  void _emitLiteral(int value) {
    lits[count] = value;
    dists[count] = 0;
    count++;
  }

  void _emitMatch(int length, int distance) {
    lits[count] = length + 256;
    dists[count] = distance;
    count++;
  }

  /// Produces up to [maxSymbols] symbols; returns true if input remains.
  bool fill(int maxSymbols) {
    final int end = data.length;
    // Leave room for one pending lazy literal.
    final int budget = maxSymbols - 1;
    while (position < end && count < budget) {
      int length = _longestMatch(position, _minMatch - 1);
      if (length >= _minMatch) {
        int distance = _matchDist;
        if (config.lazy && length < config.niceLength && position + 1 < end) {
          _insert(position);
          final int nextLength = _longestMatch(position + 1, length);
          if (nextLength > length) {
            // Lazy match: a longer match starts at the next byte.
            _emitLiteral(data[position]);
            position++;
            length = nextLength;
            distance = _matchDist;
            _insert(position);
          }
          _emitMatch(length, distance);
          for (int k = 1; k < length; k++) {
            _insert(position + k);
          }
          position += length;
          continue;
        }
        _emitMatch(length, distance);
        for (int k = 0; k < length; k++) {
          _insert(position + k);
        }
        position += length;
      } else {
        _insert(position);
        _emitLiteral(data[position]);
        position++;
      }
    }
    return position < end;
  }
}

// ---------------------------------------------------------------------------
// Huffman
// ---------------------------------------------------------------------------

/// Builds length-limited Huffman code lengths for [freqs].
Uint8List _buildLengths(List<int> freqs, int maxBits, {int minSymbols = 2}) {
  final int n = freqs.length;
  final Int32List f = Int32List.fromList(freqs);
  int used = 0;
  for (final int v in f) {
    if (v > 0) used++;
  }
  // Ensure a complete, decodable code with at least [minSymbols] symbols.
  for (int i = 0; used < minSymbols && i < n; i++) {
    if (f[i] == 0) {
      f[i] = 1;
      used++;
    }
  }
  while (true) {
    final Uint8List lengths = _huffmanLengths(f);
    int maxLen = 0;
    for (final int l in lengths) {
      if (l > maxLen) maxLen = l;
    }
    if (maxLen <= maxBits) return lengths;
    // Flatten the distribution and retry (keeps non-zero entries non-zero).
    for (int i = 0; i < n; i++) {
      if (f[i] > 0) f[i] = (f[i] >> 1) | 1;
    }
  }
}

Uint8List _huffmanLengths(List<int> freqs) {
  final int n = freqs.length;
  final Uint8List lengths = Uint8List(n);
  // Nodes: leaves first, internal nodes appended (at most 2n - 1 nodes).
  final Int32List weight = Int32List(2 * n);
  final Int32List parent = Int32List(2 * n);
  final Int32List heap = Int32List(2 * n);
  final Int32List leafNode = Int32List(n);
  int nodes = 0;
  int size = 0;
  for (int i = 0; i < n; i++) {
    leafNode[i] = -1;
    if (freqs[i] > 0) {
      leafNode[i] = nodes;
      weight[nodes] = freqs[i];
      parent[nodes] = -1;
      heap[size++] = nodes;
      nodes++;
    }
  }
  if (size == 1) {
    for (int i = 0; i < n; i++) {
      if (leafNode[i] >= 0) {
        lengths[i] = 1;
        break;
      }
    }
    return lengths;
  }
  void siftDown(int i) {
    while (true) {
      final int l = 2 * i + 1;
      if (l >= size) return;
      int m = l;
      final int r = l + 1;
      if (r < size && weight[heap[r]] < weight[heap[l]]) m = r;
      if (weight[heap[m]] >= weight[heap[i]]) return;
      final int t = heap[i];
      heap[i] = heap[m];
      heap[m] = t;
      i = m;
    }
  }

  void siftUp(int i) {
    while (i > 0) {
      final int p = (i - 1) >> 1;
      if (weight[heap[p]] <= weight[heap[i]]) return;
      final int t = heap[i];
      heap[i] = heap[p];
      heap[p] = t;
      i = p;
    }
  }

  int pop() {
    final int top = heap[0];
    size--;
    if (size > 0) {
      heap[0] = heap[size];
      siftDown(0);
    }
    return top;
  }

  for (int i = (size >> 1) - 1; i >= 0; i--) {
    siftDown(i);
  }
  while (size > 1) {
    final int a = pop();
    final int b = pop();
    final int node = nodes++;
    weight[node] = weight[a] + weight[b];
    parent[node] = -1;
    parent[a] = node;
    parent[b] = node;
    heap[size++] = node;
    siftUp(size - 1);
  }
  final Int32List depth = Int32List(nodes);
  for (int node = nodes - 2; node >= 0; node--) {
    depth[node] = depth[parent[node]] + 1;
  }
  for (int i = 0; i < n; i++) {
    if (leafNode[i] >= 0) lengths[i] = depth[leafNode[i]];
  }
  return lengths;
}

/// Canonical codes (bit-reversed for LSB-first output) from [lengths].
Uint16List _canonicalCodes(Uint8List lengths) {
  final List<int> blCount = List<int>.filled(16, 0);
  for (final int l in lengths) {
    if (l > 0) blCount[l]++;
  }
  final List<int> nextCode = List<int>.filled(16, 0);
  int code = 0;
  for (int bits = 1; bits < 16; bits++) {
    code = (code + blCount[bits - 1]) << 1;
    nextCode[bits] = code;
  }
  final Uint16List codes = Uint16List(lengths.length);
  for (int i = 0; i < lengths.length; i++) {
    final int len = lengths[i];
    if (len == 0) continue;
    int c = nextCode[len]++;
    int reversed = 0;
    for (int b = 0; b < len; b++) {
      reversed = (reversed << 1) | (c & 1);
      c >>= 1;
    }
    codes[i] = reversed;
  }
  return codes;
}

// ---------------------------------------------------------------------------
// Block writing
// ---------------------------------------------------------------------------

class _BitWriter {
  Uint8List _buffer;
  int _length = 0;
  int _bitBuf = 0;
  int _bitCount = 0;

  _BitWriter(int capacity) : _buffer = Uint8List(capacity < 64 ? 64 : capacity);

  void _ensure(int extra) {
    if (_length + extra <= _buffer.length) return;
    int size = _buffer.length * 2;
    while (size < _length + extra) {
      size *= 2;
    }
    final Uint8List grown = Uint8List(size)..setRange(0, _length, _buffer);
    _buffer = grown;
  }

  /// Writes [count] (<= 16) low bits of [value], LSB first.
  void writeBits(int value, int count) {
    _bitBuf |= (value & ((1 << count) - 1)) << _bitCount;
    _bitCount += count;
    if (_bitCount >= 8) {
      _ensure(3);
      while (_bitCount >= 8) {
        _buffer[_length++] = _bitBuf & 0xff;
        _bitBuf >>= 8;
        _bitCount -= 8;
      }
    }
  }

  void alignToByte() {
    if (_bitCount > 0) writeBits(0, 8 - _bitCount);
  }

  void writeBytes(Uint8List bytes, int start, int end) {
    _ensure(end - start);
    _buffer.setRange(_length, _length + end - start, bytes, start);
    _length += end - start;
  }

  Uint8List takeBytes() {
    alignToByte();
    return Uint8List.sublistView(_buffer, 0, _length);
  }
}

void _writeStoredBlocks(
  _BitWriter w,
  Uint8List data,
  int start,
  int end, {
  required bool isLast,
}) {
  int offset = start;
  do {
    final int len = end - offset > 0xffff ? 0xffff : end - offset;
    final bool last = isLast && offset + len >= end;
    w.writeBits(last ? 1 : 0, 1);
    w.writeBits(0, 2);
    w.alignToByte();
    w.writeBits(len & 0xffff, 16);
    w.writeBits((len ^ 0xffff) & 0xffff, 16);
    w.writeBytes(data, offset, offset + len);
    offset += len;
  } while (offset < end);
}

void _writeBestBlock(
  _BitWriter w,
  _Lz77 lz,
  Uint8List data,
  int start,
  int end, {
  required bool isLast,
}) {
  final Int32List litFreq = Int32List(286);
  final Int32List distFreq = Int32List(30);
  int extraBits = 0;
  for (int i = 0; i < lz.count; i++) {
    final int sym = lz.lits[i];
    if (sym < 256) {
      litFreq[sym]++;
    } else {
      final int lc = _lengthToCode[sym - 256];
      litFreq[257 + lc]++;
      extraBits += _lengthExtra[lc];
      final int dc = _distanceCode(lz.dists[i]);
      distFreq[dc]++;
      extraBits += _distExtra[dc];
    }
  }
  litFreq[256]++;

  final Uint8List litLengths = _buildLengths(litFreq, 15);
  final Uint8List distLengths = _buildLengths(distFreq, 15);

  // Header for the dynamic block.
  int hlit = 286;
  while (hlit > 257 && litLengths[hlit - 1] == 0) {
    hlit--;
  }
  int hdist = 30;
  while (hdist > 1 && distLengths[hdist - 1] == 0) {
    hdist--;
  }
  final Uint8List allLengths = Uint8List(hlit + hdist)
    ..setRange(0, hlit, litLengths)
    ..setRange(hlit, hlit + hdist, distLengths);
  final List<int> rle = _runLengthEncode(allLengths);
  final Int32List clFreq = Int32List(19);
  for (int i = 0; i < rle.length; i += 2) {
    clFreq[rle[i]]++;
  }
  final Uint8List clLengths = _buildLengths(clFreq, 7);
  int hclen = 19;
  while (hclen > 4 && clLengths[_codeLengthOrder[hclen - 1]] == 0) {
    hclen--;
  }

  int dynamicBits = 3 + 5 + 5 + 4 + hclen * 3 + extraBits;
  for (int i = 0; i < rle.length; i += 2) {
    dynamicBits += clLengths[rle[i]] +
        (rle[i] == 16 ? 2 : (rle[i] == 17 ? 3 : (rle[i] == 18 ? 7 : 0)));
  }
  int fixedBits = 3 + extraBits;
  for (int s = 0; s < 286; s++) {
    dynamicBits += litFreq[s] * litLengths[s];
    fixedBits += litFreq[s] * _fixedLiteralLengths[s];
  }
  for (int s = 0; s < 30; s++) {
    dynamicBits += distFreq[s] * distLengths[s];
    fixedBits += distFreq[s] * 5;
  }
  final int storedBits =
      ((end - start) + 5 * ((end - start) ~/ 0xffff + 1)) * 8;

  if (storedBits <= dynamicBits && storedBits <= fixedBits) {
    _writeStoredBlocks(w, data, start, end, isLast: isLast);
    return;
  }

  w.writeBits(isLast ? 1 : 0, 1);
  Uint8List useLit;
  Uint8List useDist;
  if (fixedBits <= dynamicBits) {
    w.writeBits(1, 2);
    useLit = _fixedLiteralLengths;
    useDist = _fixedDistanceLengths;
  } else {
    w.writeBits(2, 2);
    w.writeBits(hlit - 257, 5);
    w.writeBits(hdist - 1, 5);
    w.writeBits(hclen - 4, 4);
    for (int i = 0; i < hclen; i++) {
      w.writeBits(clLengths[_codeLengthOrder[i]], 3);
    }
    final Uint16List clCodes = _canonicalCodes(clLengths);
    for (int i = 0; i < rle.length; i += 2) {
      final int sym = rle[i];
      w.writeBits(clCodes[sym], clLengths[sym]);
      if (sym == 16) {
        w.writeBits(rle[i + 1], 2);
      } else if (sym == 17) {
        w.writeBits(rle[i + 1], 3);
      } else if (sym == 18) {
        w.writeBits(rle[i + 1], 7);
      }
    }
    useLit = litLengths;
    useDist = distLengths;
  }

  final Uint16List litCodes = _canonicalCodes(useLit);
  final Uint16List distCodes = _canonicalCodes(useDist);
  for (int i = 0; i < lz.count; i++) {
    final int sym = lz.lits[i];
    if (sym < 256) {
      w.writeBits(litCodes[sym], useLit[sym]);
    } else {
      final int length = sym - 256;
      final int lc = _lengthToCode[length];
      w.writeBits(litCodes[257 + lc], useLit[257 + lc]);
      if (_lengthExtra[lc] > 0) {
        w.writeBits(length - _lengthBase[lc], _lengthExtra[lc]);
      }
      final int dist = lz.dists[i];
      final int dc = _distanceCode(dist);
      w.writeBits(distCodes[dc], useDist[dc]);
      if (_distExtra[dc] > 0) {
        w.writeBits(dist - _distBase[dc], _distExtra[dc]);
      }
    }
  }
  w.writeBits(litCodes[256], useLit[256]);
}

/// Run-length encodes code lengths into (symbol, extra) pairs (RFC 1951).
List<int> _runLengthEncode(List<int> lengths) {
  final List<int> out = <int>[];
  int i = 0;
  while (i < lengths.length) {
    final int value = lengths[i];
    int run = 1;
    while (i + run < lengths.length && lengths[i + run] == value) {
      run++;
    }
    int remaining = run;
    if (value == 0) {
      while (remaining >= 11) {
        final int n = remaining > 138 ? 138 : remaining;
        out
          ..add(18)
          ..add(n - 11);
        remaining -= n;
      }
      if (remaining >= 3) {
        out
          ..add(17)
          ..add(remaining - 3);
        remaining = 0;
      }
    } else {
      out
        ..add(value)
        ..add(0);
      remaining--;
      while (remaining >= 3) {
        final int n = remaining > 6 ? 6 : remaining;
        out
          ..add(16)
          ..add(n - 3);
        remaining -= n;
      }
    }
    while (remaining > 0) {
      out
        ..add(value)
        ..add(0);
      remaining--;
    }
    i += run;
  }
  return out;
}
