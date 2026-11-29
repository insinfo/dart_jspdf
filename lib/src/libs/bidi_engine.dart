/// jsPDF Unicode BiDi engine - Dart port.
///
/// Implements the reordering part of the Unicode Bidirectional Algorithm
/// (http://unicode.org/reports/tr9/) used by jsPDF to render right-to-left
/// scripts (Hebrew, Arabic) and mixed-direction text.
///
/// Ported from libs/bidiEngine.js of jsPDF (Unicode Bidi Engine based on the
/// work of Alex Shensis, MIT License). The port is intentionally faithful,
/// including the quirks of the original implementation, so that the output
/// is byte-for-byte identical to jsPDF.
library;

import '../jspdf.dart';
import '../pubsub.dart';

/// Names of the Unicode bidi character types used by [bidiUnicodeTypes].
///
/// The index of each name is the code stored in [_bidiUnicodeTypesPacked]
/// (`'a'` is index 0, `'b'` is index 1, ...).
const List<String> bidiTypeNames = <String>[
  'BN',
  'S',
  'B',
  'WS',
  'N',
  'ET',
  'ES',
  'CS',
  'EN',
  'L',
  'NSM',
  'R',
  'AN',
  'AL',
  'LRE',
  'RLE',
  'PDF',
  'LRO',
  'RLO',
  'LRI',
  'RLI',
  'FSI',
  'PDI',
];

/// Packed table of Unicode bidi types (2048 entries, one char per entry).
///
/// Covers the blocks U+00xx, U+05xx, U+06xx, U+07xx, U+20xx, U+FBxx, U+FExx
/// and U+FFxx (256 code points each, in this order). Each character encodes
/// the index into [bidiTypeNames] as `codeUnit - 0x61`. Undefined and `ON`
/// types were collapsed to `N` by the original generator.
const String _bidiUnicodeTypesPacked =
    // Block 0: U+0000..U+00FF
    'aaaaaaaaabcbdcaaaaaaaaaaaaaacccbdeefffeeeeeghghhiiiiiiiiiiheeeee'
    'ejjjjjjjjjjjjjjjjjjjjjjjjjjeeeeeejjjjjjjjjjjjjjjjjjjjjjjjjjeeeea'
    'aaaaacaaaaaaaaaaaaaaaaaaaaaaaaaaheffffeeeejeeaeeffiiejeeeijeeeee'
    'jjjjjjjjjjjjjjjjjjjjjjjejjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjejjjjjjjj'
    // Block 1: U+0500..U+05FF
    'jjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjejjjjjjjjjjjjjjj'
    'jjjjjjjjjjjjjjjjjjjjjjjeejjjjjjjejjjjjjjjjjjjjjjjjjjjjjjjjjjjjjj'
    'jjjjjjjjejeeeeefekkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkklk'
    'lkklkklkeeeeeeeellllllllllllllllllllllllllleeeeellllleeeeeeeeeee'
    // Block 2: U+0600..U+06FF
    'mmmmmmeenffnhneekkkkkkkkkkknnennnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn'
    'nnnnnnnnnnnkkkkkkkkkkkkkkkkkkkkkmmmmmmmmmmfmmnnnknnnnnnnnnnnnnnn'
    'nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn'
    'nnnnnnnnnnnnnnnnnnnnnnkkkkkkkmekkkkkknnkkekkkknniiiiiiiiiinnnnnn'
    // Block 3: U+0700..U+07FF
    'nnnnnnnnnnnnnnennknnnnnnnnnnnnnnnnnnnnnnnnnnnnnnkkkkkkkkkkkkkkkk'
    'kkkkkkkkkkkeennnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn'
    'nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnkkkkkkkkkkkneeeeeeeeeeeeee'
    'lllllllllllllllllllllllllllllllllllllllllllkkkkkkkkklleeeeleeeee'
    // Block 4: U+2000..U+20FF
    'dddddddddddaaajleeeeeeeeeeeeeeeeeeeeeeeedcopqrshfffffeeeeeeeeeee'
    'eeeeheeeeeeeeeeeeeeeeeeeeeeeeeedaaaaaetuvwaaaaaaijeeiiiiiiggeeej'
    'iiiiiiiiiiggeeeejjjjjjjjjjjjjeeefffffffffffffffffffffffffffffffe'
    'eeeeeeeeeeeeeeeekkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkeeeeeeeeeeeeeee'
    // Block 5: U+FB00..U+FBFF
    'jjjjjjjeeeeeeeeeeeejjjjjeeeeelkllllllllllglllllllllllllelllllele'
    'llellellllllllllnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn'
    'nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn'
    'nneeeeeeeeeeeeeeeeennnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn'
    // Block 6: U+FE00..U+FEFF
    'kkkkkkkkkkkkkkkkeeeeeeeeeeeeeeeekkkkkkkkkkkkkkkkeeeeeeeeeeeeeeee'
    'eeeeeeeeeeeeeeeeheheeheeeeeeeeefeeggeeeeeffeeeeennnnnennnnnnnnnn'
    'nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn'
    'nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnneea'
    // Block 7: U+FF00..U+FFFF
    'eeefffeeeeeghghhiiiiiiiiiiheeeeeejjjjjjjjjjjjjjjjjjjjjjjjjjeeeee'
    'ejjjjjjjjjjjjjjjjjjjjjjjjjjeeeeeeeeeeejjjjjjjjjjjjjjjjjjjjjjjjjj'
    'jjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjje'
    'eejjjjjjeejjjjjjeejjjjjjeejjjeeeffeeeffeeeeeeeeeeeeeeeeeeeeeeeee';

/// Unicode bidi types for the 2048 code points covered by the original
/// jsPDF table (see [_bidiUnicodeTypesPacked] for the block layout).
final List<String> bidiUnicodeTypes = List<String>.unmodifiable(
  _bidiUnicodeTypesPacked.codeUnits
      .map((int code) => bidiTypeNames[code - 0x61]),
);

/// Text direction constant: left-to-right.
const int bidiDirLtr = 0;

/// Text direction constant: right-to-left.
const int bidiDirRtl = 1;

/// State table for left-to-right paragraphs (see 3.3 in UAX #9).
const List<List<int>> _stateTableLtr = <List<int>>[
  <int>[0, 3, 0, 1, 0, 0, 0],
  <int>[0, 3, 0, 1, 2, 2, 0],
  <int>[0, 3, 0, 0x11, 2, 0, 1],
  <int>[0, 3, 5, 5, 4, 1, 0],
  <int>[0, 3, 0x15, 0x15, 4, 0, 1],
  <int>[0, 3, 5, 5, 4, 2, 0],
];

/// State table for right-to-left paragraphs (see 3.3 in UAX #9).
const List<List<int>> _stateTableRtl = <List<int>>[
  <int>[2, 0, 1, 1, 0, 1, 0],
  <int>[2, 0, 1, 1, 0, 2, 0],
  <int>[2, 0, 2, 1, 3, 2, 0],
  <int>[2, 0, 2, 0x21, 3, 1, 1],
];

/// Column of each resolved type in the state tables.
const Map<String, int> _typeNamesMap = <String, int>{
  'L': 0,
  'R': 1,
  'EN': 2,
  'AN': 3,
  'N': 4,
  'B': 5,
  'S': 6,
};

/// Maps the high byte of a code point to its block in [bidiUnicodeTypes].
const Map<int, int> _unicodeRangesMap = <int, int>{
  0: 0,
  5: 1,
  6: 2,
  7: 3,
  0x20: 4,
  0xfb: 5,
  0xfe: 6,
  0xff: 7,
};

/// Symmetric swapping table (see 7 & BD16 in UAX #9).
///
/// Each mirrored character is replaced by the entry that follows its first
/// occurrence in this list.
const List<String> bidiSwapTable = <String>[
  '(', ')', '(', //
  '<', '>', '<', //
  '[', ']', '[', //
  '{', '}', '{', //
  '\u00AB', '\u00BB', '\u00AB', //
  '\u2039', '\u203A', '\u2039', //
  '\u2045', '\u2046', '\u2045', //
  '\u207D', '\u207E', '\u207D', //
  '\u208D', '\u208E', '\u208D', //
  '\u2264', '\u2265', '\u2264', //
  '\u2329', '\u232A', '\u2329', //
  '\uFE59', '\uFE5A', '\uFE59', //
  '\uFE5B', '\uFE5C', '\uFE5B', //
  '\uFE5D', '\uFE5E', '\uFE5D', //
  '\uFE64', '\uFE65', '\uFE64', //
];

/// High bytes of code point ranges treated as strong left-to-right.
///
/// Equivalent to the original `_LTR_RANGES_REG_EXPR`
/// (`/^([1-4|9]|1[0-9]|2[0-9]|3[0168]|4[04589]|5[012]|7[78]|159|16[0-9]|
/// 17[0-2]|21[569]|22[03489]|250)$/`) applied to the decimal high byte.
const Set<int> _ltrRanges = <int>{
  1, 2, 3, 4, 9, //
  10, 11, 12, 13, 14, 15, 16, 17, 18, 19, //
  20, 21, 22, 23, 24, 25, 26, 27, 28, 29, //
  30, 31, 36, 38, //
  40, 44, 45, 48, 49, //
  50, 51, 52, //
  77, 78, //
  159, //
  160, 161, 162, 163, 164, 165, 166, 167, 168, 169, //
  170, 171, 172, //
  215, 216, 219, //
  220, 223, 224, 228, 229, //
  250, //
};

/// Returns the bidi type of the UTF-16 code unit [charCode].
///
/// Port of `_getCharType`: code points outside of the tabulated blocks are
/// classified by range (`AL` for U+FCxx/U+FDxx, `L` for known LTR blocks,
/// `R` for U+08xx) or default to neutral (`N`).
String bidiCharType(int charCode) {
  final int range = charCode >> 8;
  final int? rangeIdx = _unicodeRangesMap[range];
  if (rangeIdx != null) {
    return bidiUnicodeTypes[rangeIdx * 256 + (charCode & 0xff)];
  } else if (range == 0xfc || range == 0xfd) {
    return 'AL';
  } else if (_ltrRanges.contains(range)) {
    // unlikely case
    return 'L';
  } else if (range == 8) {
    // even less likely
    return 'R';
  }
  return 'N'; // undefined type, mark as neutral
}

/// Mutable holder for the highest level found while computing levels.
class _LevelParams {
  int hiLevel;

  _LevelParams(this.hiLevel);
}

/// Unicode Bidi algorithm compliant Bidi engine (port of
/// `jsPDF.__bidiEngine__`).
///
/// Options are cached between invocations of [doBidiReorder]. Note that, as
/// in the original, a contextual direction (`isInputRtl` / `isOutputRtl`
/// left `null`) is resolved on the first call and then kept until
/// [setOptions] is called again.
///
/// ```dart
/// final BidiEngine engine = BidiEngine(<String, Object?>{
///   'isInputVisual': true,
///   'isInputRtl': false,
///   'isOutputVisual': false,
///   'isOutputRtl': false,
///   'isSymmetricSwapping': true,
/// });
/// final List<int> sourceToTarget = <int>[];
/// final List<int> levels = <int>[];
/// final String ret = engine.doBidiReorder(src, sourceToTarget, levels);
/// ```
class BidiEngine {
  bool _lastArabic = false;
  bool _hasUbatAl = false;
  bool _hasUbatB = false;
  bool _hasUbatS = false;
  bool? _isInVisual;
  bool? _isInRtl;
  bool? _isOutVisual;
  bool? _isOutRtl;
  bool? _isSymmetricSwapping;
  int _dir = bidiDirLtr;

  /// Creates an engine configured with [options] (see [setOptions]).
  BidiEngine([Map<dynamic, dynamic>? options]) {
    setOptions(options);
  }

  /// Creates an engine from explicit flags (see [setOptions]).
  BidiEngine.fromFlags({
    bool? isInputVisual,
    bool? isInputRtl,
    bool? isOutputVisual,
    bool? isOutputRtl,
    bool? isSymmetricSwapping,
  })  : _isInVisual = isInputVisual,
        _isInRtl = isInputRtl,
        _isOutVisual = isOutputVisual,
        _isOutRtl = isOutputRtl,
        _isSymmetricSwapping = isSymmetricSwapping;

  /// Whether the input is in visual order (`null` behaves as `false`).
  bool? get isInputVisual => _isInVisual;

  /// Input direction; `null` means contextual (first strong character).
  bool? get isInputRtl => _isInRtl;

  /// Whether the output is in visual order (`null` behaves as `false`).
  bool? get isOutputVisual => _isOutVisual;

  /// Output direction; `null` means contextual (first strong character).
  bool? get isOutputRtl => _isOutRtl;

  /// Whether mirrored characters (brackets, ...) are swapped in RTL runs.
  bool? get isSymmetricSwapping => _isSymmetricSwapping;

  /// Whether the last processed text contained Arabic letters (`AL`).
  bool get hasArabicLetters => _hasUbatAl;

  /// Whether the last processed text contained paragraph separators (`B`).
  bool get hasParagraphSeparators => _hasUbatB;

  /// Whether the last processed text contained segment separators (`S`).
  bool get hasSegmentSeparators => _hasUbatS;

  /// Sets options for Bidi conversion.
  ///
  /// Recognised keys (all optional; a missing key resets the option to
  /// `null`, exactly like the original):
  /// - `isInputVisual` (defaults to false): true (visual mode), false
  ///   (logical mode).
  /// - `isInputRtl`: true (right-to-left), false (left-to-right), `null`
  ///   (contextual direction, i.e. defined by the first strong character of
  ///   the input string).
  /// - `isOutputVisual` (defaults to false): true (visual mode), false
  ///   (logical mode).
  /// - `isOutputRtl`: true (right-to-left), false (left-to-right), `null`
  ///   (contextual direction).
  /// - `isSymmetricSwapping` (defaults to false): whether symmetric
  ///   swapping is needed.
  ///
  /// Non-boolean values are converted using JavaScript truthiness. Passing
  /// `null` leaves the current options untouched.
  void setOptions(Map<dynamic, dynamic>? options) {
    if (options != null) {
      _isInVisual = _jsBool(options['isInputVisual']);
      _isOutVisual = _jsBool(options['isOutputVisual']);
      _isInRtl = _jsBool(options['isInputRtl']);
      _isOutRtl = _jsBool(options['isOutputRtl']);
      _isSymmetricSwapping = _jsBool(options['isSymmetricSwapping']);
    }
  }

  /// Performs Bidi reordering by implementing the Unicode Bidi algorithm.
  ///
  /// Returns the reordered string.
  /// - [text]: input string to be reordered.
  /// - [sourceToTargetMap] (optional output): resultant mapping between
  ///   input and output strings.
  /// - [levels] (optional output): calculated Bidi levels.
  String doBidiReorder(
    String text, [
    List<int>? sourceToTargetMap,
    List<int>? levels,
  ]) {
    if (sourceToTargetMap == null &&
        levels == null &&
        _isInRtl != true &&
        _isOutRtl != true &&
        isLeftToRightOnly(text)) {
      // Fast path: without right-to-left characters or direction marks the
      // contextual direction is LTR and every left-to-right conversion is
      // the identity (all levels are 0).
      _isInRtl ??= false;
      _isOutRtl ??= false;
      return text;
    }
    _init(text, sourceToTargetMap);
    final bool inVisual = _isInVisual == true;
    final bool outVisual = _isOutVisual == true;
    final bool inRtl = _isInRtl == true;
    final bool outRtl = _isOutRtl == true;
    String result = text;
    if (!inVisual && outVisual && !outRtl) {
      // LLTR->VLTR, LRTL->VLTR
      _dir = inRtl ? bidiDirRtl : bidiDirLtr;
      result = _reorder(result, sourceToTargetMap, levels);
    } else if (inVisual && outVisual && (inRtl != outRtl)) {
      // VRTL->VLTR, VLTR->VRTL
      _dir = inRtl ? bidiDirRtl : bidiDirLtr;
      result = _invertString(result, sourceToTargetMap, levels);
    } else if (!inVisual && outVisual && outRtl) {
      // LLTR->VRTL, LRTL->VRTL
      _dir = inRtl ? bidiDirRtl : bidiDirLtr;
      result = _reorder(result, sourceToTargetMap, levels);
      result = _invertString(result, sourceToTargetMap);
    } else if (inVisual && !inRtl && !outVisual && !outRtl) {
      // VLTR->LLTR
      _dir = bidiDirLtr;
      result = _reorder(result, sourceToTargetMap, levels);
    } else if (inVisual && !outVisual && (inRtl != outRtl)) {
      // VLTR->LRTL, VRTL->LLTR
      result = _invertString(result, sourceToTargetMap);
      if (inRtl) {
        // LLTR -> VLTR
        _dir = bidiDirLtr;
        result = _reorder(result, sourceToTargetMap, levels);
      } else {
        // LRTL -> VRTL
        _dir = bidiDirRtl;
        result = _reorder(result, sourceToTargetMap, levels);
        result = _invertString(result, sourceToTargetMap);
      }
    } else if (inVisual && inRtl && !outVisual && outRtl) {
      // VRTL->LRTL
      _dir = bidiDirRtl;
      result = _reorder(result, sourceToTargetMap, levels);
      result = _invertString(result, sourceToTargetMap);
    } else if (!inVisual && !outVisual && (inRtl != outRtl)) {
      // LRTL->LLTR, LLTR->LRTL
      final bool? isSymmetricSwappingOrig = _isSymmetricSwapping;
      if (inRtl) {
        // LRTL->LLTR
        _dir = bidiDirRtl;
        result = _reorder(result, sourceToTargetMap, levels);
        _dir = bidiDirLtr;
        _isSymmetricSwapping = false;
        result = _reorder(result, sourceToTargetMap, levels);
        _isSymmetricSwapping = isSymmetricSwappingOrig;
      } else {
        // LLTR->LRTL
        _dir = bidiDirLtr;
        result = _reorder(result, sourceToTargetMap, levels);
        result = _invertString(result, sourceToTargetMap);
        _dir = bidiDirRtl;
        _isSymmetricSwapping = false;
        result = _reorder(result, sourceToTargetMap, levels);
        _isSymmetricSwapping = isSymmetricSwappingOrig;
        result = _invertString(result, sourceToTargetMap);
      }
    }
    return result;
  }

  void _init(String text, List<int>? sourceToTargetMap) {
    if (sourceToTargetMap != null) {
      for (int i = 0; i < text.length; i++) {
        _setAt(sourceToTargetMap, i, i);
      }
    }
    _isInRtl ??= _isContextualDirRtl(text);
    _isOutRtl ??= _isContextualDirRtl(text);
  }

  /// First strong character decides: `L` -> false, `R` -> true.
  ///
  /// As in the original, `AL` (Arabic letters) is not considered strong
  /// here, so Arabic-only text resolves to left-to-right.
  bool _isContextualDirRtl(String text) {
    for (int i = 0; i < text.length; i++) {
      final String charType = bidiCharType(text.codeUnitAt(i));
      if (charType == 'L') {
        return false;
      } else if (charType == 'R') {
        return true;
      }
    }
    return false;
  }

  /// For reference see 3.3.4 & 3.3.5 in UAX #9.
  ///
  /// A `null` result mirrors the `undefined` (or numeric, for `B`) values
  /// produced by the original implementation; such types do not match any
  /// column of the state tables and reset the state machine to state 0.
  String? _resolveCharType(
    List<String> types,
    List<String?> resolvedTypes,
    int index,
  ) {
    String? cType = types[index];
    String? wType;
    String? nType;
    switch (cType) {
      case 'L':
      case 'R':
        _lastArabic = false;
        break;
      case 'N':
      case 'AN':
        break;

      case 'EN':
        if (_lastArabic) {
          cType = 'AN';
        }
        break;

      case 'AL':
        _lastArabic = true;
        _hasUbatAl = true;
        cType = 'R';
        break;

      case 'WS':
        cType = 'N';
        break;

      case 'CS':
        if (index < 1 ||
            index + 1 >= types.length ||
            ((wType = resolvedTypes[index - 1]) != 'EN' && wType != 'AN') ||
            ((nType = types[index + 1]) != 'EN' && nType != 'AN')) {
          cType = 'N';
        } else if (_lastArabic) {
          nType = 'AN';
        }
        // Faithful to the original: when both neighbours are unknown (CS at
        // either end of the string) this yields `undefined` (null).
        cType = nType == wType ? nType : 'N';
        break;

      case 'ES':
        wType = index > 0 ? resolvedTypes[index - 1] : 'B';
        cType = wType == 'EN' &&
                index + 1 < types.length &&
                types[index + 1] == 'EN'
            ? 'EN'
            : 'N';
        break;

      case 'ET':
        if (index > 0 && resolvedTypes[index - 1] == 'EN') {
          cType = 'EN';
          break;
        } else if (_lastArabic) {
          cType = 'N';
          break;
        }
        int i = index + 1;
        final int len = types.length;
        while (i < len && types[i] == 'ET') {
          i++;
        }
        if (i < len && types[i] == 'EN') {
          cType = 'EN';
        } else {
          cType = 'N';
        }
        break;

      case 'NSM':
        // The original also contains a "V->L" special case for visual LTR
        // input that compares the character *string* with numeric code
        // points (`c >= 0x0591`), which is always false in JavaScript. That
        // branch therefore never applies and is omitted here to keep the
        // output identical to jsPDF.
        if (index < 1 || types[index - 1] == 'B') {
          cType = 'N';
        } else {
          cType = resolvedTypes[index - 1];
        }
        break;

      case 'B':
        _lastArabic = false;
        _hasUbatB = true;
        // The original assigns the numeric direction here, which never
        // matches a type name.
        cType = null;
        break;

      case 'S':
        _hasUbatS = true;
        cType = 'N';
        break;

      case 'LRE':
      case 'RLE':
      case 'LRO':
      case 'RLO':
      case 'PDF':
        _lastArabic = false;
        break;
      case 'BN':
        cType = 'N';
        break;
    }
    return cType;
  }

  void _handleUbatS(List<String> types, List<int> levels, int length) {
    for (int i = 0; i < length; i++) {
      if (types[i] == 'S') {
        levels[i] = _dir;
        for (int j = i - 1; j >= 0; j--) {
          if (types[j] == 'WS') {
            levels[j] = _dir;
          } else {
            break;
          }
        }
      }
    }
  }

  String _invertString(
    String text,
    List<int>? sourceToTargetMap, [
    List<int>? levels,
  ]) {
    final List<String> charArray = text.split('');
    if (levels != null) {
      _computeLevels(charArray, levels, _LevelParams(_dir));
    }
    _reverseInPlace(charArray);
    if (sourceToTargetMap != null) {
      _reverseInPlace(sourceToTargetMap);
    }
    return charArray.join();
  }

  /// For reference see 3.3 in UAX #9.
  void _computeLevels(
    List<String> chars,
    List<int> levels,
    _LevelParams params,
  ) {
    int condPos = -1;
    final int len = chars.length;
    int newState = 0;
    final List<String?> resolvedTypes = List<String?>.filled(len, null);
    final List<List<int>> stateTable =
        _dir != 0 ? _stateTableRtl : _stateTableLtr;
    final List<String> types = List<String>.generate(
      len,
      (int i) => bidiCharType(chars[i].codeUnitAt(0)),
    );

    _lastArabic = false;
    _hasUbatAl = false;
    _hasUbatB = false;
    _hasUbatS = false;
    for (int index = 0; index < len; index++) {
      final int prevState = newState;
      resolvedTypes[index] = _resolveCharType(types, resolvedTypes, index);
      final int? column = _typeNamesMap[resolvedTypes[index]];
      // `undefined & mask` is 0 in JavaScript: unknown types reset state.
      final int transition = column == null ? 0 : stateTable[prevState][column];
      final int action = transition & 0xf0;
      newState = transition & 0x0f;
      final int newLevel = stateTable[newState][5];
      _setAt(levels, index, newLevel);
      if (action > 0) {
        if (action == 0x10) {
          for (int i = condPos; i < index; i++) {
            _setAt(levels, i, 1);
          }
          condPos = -1;
        } else {
          condPos = -1;
        }
      }
      final int condition = stateTable[newState][6];
      if (condition != 0) {
        if (condPos == -1) {
          condPos = index;
        }
      } else {
        if (condPos > -1) {
          for (int i = condPos; i < index; i++) {
            _setAt(levels, i, newLevel);
          }
          condPos = -1;
        }
      }
      if (types[index] == 'B') {
        levels[index] = 0;
      }
      params.hiLevel |= newLevel;
    }
    if (_hasUbatS) {
      _handleUbatS(types, levels, len);
    }
  }

  /// For reference see 3.4 in UAX #9.
  void _invertByLevel(
    int level,
    List<String> charArray,
    List<int>? sourceToTargetMap,
    List<int> levels,
    _LevelParams params,
  ) {
    if (params.hiLevel < level) {
      return;
    }
    if (level == 1 && _dir == bidiDirRtl && !_hasUbatB) {
      _reverseInPlace(charArray);
      if (sourceToTargetMap != null) {
        _reverseInPlace(sourceToTargetMap);
      }
      return;
    }
    final int len = charArray.length;
    int start = 0;

    while (start < len) {
      if (_levelAt(levels, start) >= level) {
        int end = start + 1;
        while (end < len && _levelAt(levels, end) >= level) {
          end++;
        }
        for (int low = start, high = end - 1; low < high; low++, high--) {
          final String ch = charArray[low];
          charArray[low] = charArray[high];
          charArray[high] = ch;
          if (sourceToTargetMap != null) {
            final int tmp = sourceToTargetMap[low];
            sourceToTargetMap[low] = sourceToTargetMap[high];
            sourceToTargetMap[high] = tmp;
          }
        }
        start = end;
      }
      start++;
    }
  }

  /// For reference see 7 & BD16 in UAX #9.
  void _symmetricSwap(
    List<String> charArray,
    List<int> levels,
    _LevelParams params,
  ) {
    if (params.hiLevel != 0 && _isSymmetricSwapping == true) {
      for (int i = 0; i < charArray.length; i++) {
        if (levels[i] == 1) {
          final int index = bidiSwapTable.indexOf(charArray[i]);
          if (index >= 0) {
            charArray[i] = bidiSwapTable[index + 1];
          }
        }
      }
    }
  }

  String _reorder(
    String text,
    List<int>? sourceToTargetMap,
    List<int>? levels,
  ) {
    final List<String> charArray = text.split('');
    final _LevelParams params = _LevelParams(_dir);
    final List<int> effectiveLevels = levels ?? <int>[];
    _computeLevels(charArray, effectiveLevels, params);
    _symmetricSwap(charArray, effectiveLevels, params);
    _invertByLevel(
      bidiDirRtl + 1,
      charArray,
      sourceToTargetMap,
      effectiveLevels,
      params,
    );
    _invertByLevel(
      bidiDirRtl,
      charArray,
      sourceToTargetMap,
      effectiveLevels,
      params,
    );
    return charArray.join();
  }
}

/// Converts a JavaScript-like option value to a nullable boolean.
bool? _jsBool(Object? value) {
  if (value == null) {
    return null;
  }
  if (value is bool) {
    return value;
  }
  if (value is num) {
    return value != 0 && !value.isNaN;
  }
  if (value is String) {
    return value.isNotEmpty;
  }
  return true;
}

/// Sets `list[index] = value`, growing [list] like a JavaScript array.
void _setAt(List<int> list, int index, int value) {
  if (index < list.length) {
    list[index] = value;
    return;
  }
  while (list.length < index) {
    list.add(0);
  }
  list.add(value);
}

/// Whether [text] has no right-to-left character and no directional
/// formatting character, so the BiDi algorithm leaves it unchanged in a
/// left-to-right paragraph. Conservative: Hebrew/Arabic and related blocks,
/// their presentation forms, RLM, embeddings/overrides/isolates and
/// surrogates (supplementary RTL scripts) all take the full algorithm.
bool isLeftToRightOnly(String text) {
  for (int i = 0; i < text.length; i++) {
    final int c = text.codeUnitAt(i);
    if (c < 0x0590) continue;
    if (c <= 0x08ff ||
        c == 0x200f ||
        (c >= 0x202a && c <= 0x202e) ||
        (c >= 0x2066 && c <= 0x2069) ||
        (c >= 0xd800 && c <= 0xdfff) ||
        (c >= 0xfb1d && c <= 0xfdff) ||
        (c >= 0xfe70 && c <= 0xfeff)) {
      return false;
    }
  }
  return true;
}

/// Reads `list[index]`, returning -1 (never >= a level) when out of range.
int _levelAt(List<int> list, int index) =>
    index < list.length ? list[index] : -1;

/// Reverses [list] in place.
void _reverseInPlace<T>(List<T> list) {
  for (int low = 0, high = list.length - 1; low < high; low++, high--) {
    final T tmp = list[low];
    list[low] = list[high];
    list[high] = tmp;
  }
}

// ============================================================================
// jsPDF plugin ('postProcessText' hook)
// ============================================================================

/// Applies the jsPDF BiDi text hook to a text event [payload].
///
/// Port of `bidiEngineFunction` registered by bidiEngine.js on the
/// `postProcessText` event. The payload follows jsPDF's shape:
/// `{'text': String | List, 'x': ..., 'y': ..., 'options': Map, 'mutex': ...}`.
///
/// Behaviour, as in the original:
/// - `options['isInputVisual']` defaults to `true` and the default is
///   written back into the options map (when it is modifiable);
/// - the engine is configured from the options (`isInputVisual`,
///   `isInputRtl`, `isOutputVisual`, `isOutputRtl`, `isSymmetricSwapping`)
///   and reset to `{'isInputVisual': true}` afterwards;
/// - a contextual direction resolved on the first line is reused for the
///   following lines of the same call.
///
/// Difference from the original: list elements keep their shape (a `String`
/// stays a `String`, a `[text, x, y]` list keeps its extra entries) instead
/// of every string being wrapped into a one-element list, so the hook is
/// transparent to a `List<String>` text pipeline.
void applyBidiToTextPayload(
  Map<dynamic, dynamic> payload, {
  BidiEngine? engine,
}) {
  final BidiEngine bidi = engine ?? _sharedBidiEngine;
  final Object? rawOptions = payload['options'];
  final Map<dynamic, dynamic> options =
      rawOptions is Map ? rawOptions : <String, dynamic>{};
  final Object? rawInputVisual = options['isInputVisual'];
  final bool isInputVisual = rawInputVisual is bool ? rawInputVisual : true;
  try {
    options['isInputVisual'] = isInputVisual;
  } on UnsupportedError {
    // Unmodifiable options map: use the default without writing it back.
  }
  if (_jsBool(options['isInputRtl']) != true &&
      _jsBool(options['isOutputRtl']) != true &&
      _isLeftToRightPayload(payload['text'])) {
    // Fast path: every line is left-to-right only, so doBidiReorder would
    // return each line unchanged (see BidiEngine.doBidiReorder).
    return;
  }
  final Map<dynamic, dynamic> effectiveOptions =
      Map<dynamic, dynamic>.of(options)..['isInputVisual'] = isInputVisual;
  bidi.setOptions(effectiveOptions);

  payload['text'] = _mapTextPayload(
    payload['text'],
    (String line) => bidi.doBidiReorder(line),
  );
  bidi.setOptions(<String, Object?>{'isInputVisual': true});
}

bool _isLeftToRightPayload(Object? text) {
  if (text is String) return isLeftToRightOnly(text);
  if (text is! List) return true;
  for (final Object? item in text) {
    if (item is String) {
      if (!isLeftToRightOnly(item)) return false;
    } else if (item is List && item.isNotEmpty && item[0] is String) {
      if (!isLeftToRightOnly(item[0] as String)) return false;
    }
  }
  return true;
}

/// Engine shared by all hooks, like the module-level engine of bidiEngine.js.
final BidiEngine _sharedBidiEngine =
    BidiEngine(<String, Object?>{'isInputVisual': true});

/// Subscribes the BiDi hook to [events] on [topic].
///
/// jsPDF registers this hook on `postProcessText` (published by `text()`
/// after alignment and `R2L` processing). Returns the subscription token.
String subscribeBidiPlugin(
  PubSub events, {
  String topic = 'postProcessText',
}) {
  final BidiEngine engine =
      BidiEngine(<String, Object?>{'isInputVisual': true});
  return events.subscribe(topic, (List<dynamic> args) {
    if (args.isNotEmpty && args[0] is Map) {
      applyBidiToTextPayload(args[0] as Map<dynamic, dynamic>, engine: engine);
    }
  });
}

/// Attaches the BiDi plugin to [doc] (see [subscribeBidiPlugin]).
///
/// Returns the subscription token, usable with `doc.events.unsubscribe`.
/// Calling it again on the same document returns the existing token.
String installBidiPlugin(JsPdf doc, {String topic = 'postProcessText'}) {
  // Idempotent per document and topic: JsPdf installs it by default.
  final String key = 'bidiPluginToken:$topic';
  final Object? existing = doc.pluginData[key];
  if (existing is String &&
      (doc.events.topics[topic]?.containsKey(existing) ?? false)) {
    return existing;
  }
  final String token = subscribeBidiPlugin(doc.events, topic: topic);
  doc.pluginData[key] = token;
  return token;
}

/// Maps every line of a jsPDF text payload with [transform].
///
/// Accepts a `String`, a list of strings and/or `[text, x, y]` lists.
/// Values of other types are returned untouched.
Object? _mapTextPayload(Object? text, String Function(String) transform) {
  if (text is String) {
    return transform(text);
  }
  if (text is! List) {
    return text;
  }
  final List<Object?> mapped = <Object?>[];
  bool allStrings = true;
  for (final Object? item in text) {
    if (item is String) {
      mapped.add(transform(item));
    } else if (item is List && item.isNotEmpty && item[0] is String) {
      allStrings = false;
      mapped.add(<dynamic>[transform(item[0] as String), ...item.skip(1)]);
    } else {
      allStrings = false;
      mapped.add(item);
    }
  }
  return allStrings ? List<String>.from(mapped) : mapped;
}
