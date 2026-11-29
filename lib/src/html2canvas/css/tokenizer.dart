/// CSS Syntax Level 3 tokenizer — port of html2canvas `css/syntax/tokenizer.ts`.
///
/// See https://www.w3.org/TR/css-syntax-3/#tokenization. Pure Dart.
library;

/// Token types produced by [Tokenizer] (plus [TokenType.function] used by the
/// parser for function blocks).
enum TokenType {
  stringToken,
  badStringToken,
  leftParenthesisToken,
  rightParenthesisToken,
  commaToken,
  hashToken,
  delimToken,
  atKeywordToken,
  prefixMatchToken,
  dashMatchToken,
  includeMatchToken,
  leftCurlyBracketToken,
  rightCurlyBracketToken,
  suffixMatchToken,
  substringMatchToken,
  dimensionToken,
  percentageToken,
  numberToken,
  function,
  functionToken,
  identToken,
  columnToken,
  urlToken,
  badUrlToken,
  cdcToken,
  cdoToken,
  colonToken,
  semicolonToken,
  leftSquareBracketToken,
  rightSquareBracketToken,
  unicodeRangeToken,
  whitespaceToken,
  eofToken,
}

/// Base class of every CSS component value (tokens, blocks and functions).
abstract class CssValue {
  /// Kind of this value.
  final TokenType type;

  /// Creates a value of [type].
  const CssValue(this.type);
}

/// A token without payload (punctuation, whitespace, EOF...).
class CssToken extends CssValue {
  /// Creates a payload-less token.
  const CssToken(super.type);

  @override
  String toString() => 'CssToken($type)';
}

/// A token carrying a string value (ident, string, url, delim, function...).
class StringValueToken extends CssToken {
  /// The token value.
  final String value;

  /// Creates a string token.
  const StringValueToken(super.type, this.value);

  @override
  String toString() => 'StringValueToken($type, "$value")';
}

/// A `#hash` token.
class HashToken extends CssToken {
  /// Hash value (without `#`).
  final String value;

  /// [flagId] or [flagUnrestricted].
  final int flags;

  /// Creates a hash token.
  const HashToken(this.value, this.flags) : super(TokenType.hashToken);

  @override
  String toString() => 'HashToken(#$value)';
}

/// A number or percentage token.
class NumberValueToken extends CssToken {
  /// Numeric value.
  final double number;

  /// [flagInteger] or [flagNumber].
  final int flags;

  /// Creates a number/percentage token.
  const NumberValueToken(super.type, this.number, this.flags);

  @override
  String toString() => 'NumberValueToken($type, $number)';
}

/// A dimension token (`12px`, `1.5em`...).
class DimensionToken extends NumberValueToken {
  /// Unit identifier.
  final String unit;

  /// Creates a dimension token.
  const DimensionToken(double number, int flags, this.unit)
      : super(TokenType.dimensionToken, number, flags);

  @override
  String toString() => 'DimensionToken($number$unit)';
}

/// A `U+0000-FFFF` unicode range token.
class UnicodeRangeToken extends CssToken {
  /// First code point.
  final int start;

  /// Last code point.
  final int end;

  /// Creates a unicode range token.
  const UnicodeRangeToken(this.start, this.end)
      : super(TokenType.unicodeRangeToken);
}

/// Flag: unrestricted hash.
const int flagUnrestricted = 1 << 0;

/// Flag: hash is a valid identifier.
const int flagId = 1 << 1;

/// Flag: integer number.
const int flagInteger = 1 << 2;

/// Flag: non-integer number.
const int flagNumber = 1 << 3;

const int _lineFeed = 0x000a;
const int _solidus = 0x002f;
const int _reverseSolidus = 0x005c;
const int _characterTabulation = 0x0009;
const int _space = 0x0020;
const int _quotationMark = 0x0022;
const int _equalsSign = 0x003d;
const int _numberSign = 0x0023;
const int _dollarSign = 0x0024;
const int _percentageSign = 0x0025;
const int _apostrophe = 0x0027;
const int _leftParenthesis = 0x0028;
const int _rightParenthesis = 0x0029;
const int _lowLine = 0x005f;
const int _hyphenMinus = 0x002d;
const int _exclamationMark = 0x0021;
const int _lessThanSign = 0x003c;
const int _greaterThanSign = 0x003e;
const int _commercialAt = 0x0040;
const int _leftSquareBracket = 0x005b;
const int _rightSquareBracket = 0x005d;
// html2canvas uses 0x003d here (a known upstream quirk); kept for fidelity.
const int _circumflexAccent = 0x003d;
const int _leftCurlyBracket = 0x007b;
const int _questionMark = 0x003f;
const int _rightCurlyBracket = 0x007d;
const int _verticalLine = 0x007c;
const int _tilde = 0x007e;
const int _control = 0x0080;
const int _replacementCharacter = 0xfffd;
const int _asterisk = 0x002a;
const int _plusSign = 0x002b;
const int _comma = 0x002c;
const int _colon = 0x003a;
const int _semicolon = 0x003b;
const int _fullStop = 0x002e;
const int _null = 0x0000;
const int _backspace = 0x0008;
const int _lineTabulation = 0x000b;
const int _shiftOut = 0x000e;
const int _informationSeparatorOne = 0x001f;
const int _delete = 0x007f;
const int _eof = -1;
const int _zero = 0x0030;
const int _a = 0x0061;
const int _e = 0x0065;
const int _f = 0x0066;
const int _u = 0x0075;
const int _z = 0x007a;
const int _upperA = 0x0041;
const int _upperE = 0x0045;
const int _upperF = 0x0046;
const int _upperU = 0x0055;
const int _upperZ = 0x005a;

bool _isDigit(int c) => c >= _zero && c <= 0x0039;
bool _isSurrogateCodePoint(int c) => c >= 0xd800 && c <= 0xdfff;
bool _isHex(int c) =>
    _isDigit(c) || (c >= _upperA && c <= _upperF) || (c >= _a && c <= _f);
bool _isLowerCaseLetter(int c) => c >= _a && c <= _z;
bool _isUpperCaseLetter(int c) => c >= _upperA && c <= _upperZ;
bool _isLetter(int c) => _isLowerCaseLetter(c) || _isUpperCaseLetter(c);
bool _isNonAsciiCodePoint(int c) => c >= _control;
bool _isWhiteSpace(int c) =>
    c == _lineFeed || c == _characterTabulation || c == _space;
bool _isNameStartCodePoint(int c) =>
    _isLetter(c) || _isNonAsciiCodePoint(c) || c == _lowLine;
bool _isNameCodePoint(int c) =>
    _isNameStartCodePoint(c) || _isDigit(c) || c == _hyphenMinus;
bool _isNonPrintableCodePoint(int c) =>
    (c >= _null && c <= _backspace) ||
    c == _lineTabulation ||
    (c >= _shiftOut && c <= _informationSeparatorOne) ||
    c == _delete;
bool _isValidEscape(int c1, int c2) => c1 == _reverseSolidus && c2 != _lineFeed;

bool _isIdentifierStart(int c1, int c2, int c3) {
  if (c1 == _hyphenMinus) {
    return _isNameStartCodePoint(c2) || _isValidEscape(c2, c3);
  } else if (_isNameStartCodePoint(c1)) {
    return true;
  } else if (c1 == _reverseSolidus && _isValidEscape(c1, c2)) {
    return true;
  }
  return false;
}

bool _isNumberStart(int c1, int c2, int c3) {
  if (c1 == _plusSign || c1 == _hyphenMinus) {
    if (_isDigit(c2)) return true;
    return c2 == _fullStop && _isDigit(c3);
  }
  if (c1 == _fullStop) return _isDigit(c2);
  return _isDigit(c1);
}

double _stringToNumber(List<int> codePoints) {
  int c = 0;
  int sign = 1;
  int at(int i) => i < codePoints.length ? codePoints[i] : _eof;
  if (at(c) == _plusSign || at(c) == _hyphenMinus) {
    if (at(c) == _hyphenMinus) sign = -1;
    c++;
  }
  final List<int> integers = <int>[];
  while (_isDigit(at(c))) {
    integers.add(codePoints[c++]);
  }
  final double intPart =
      integers.isEmpty ? 0 : double.parse(String.fromCharCodes(integers));
  if (at(c) == _fullStop) c++;
  final List<int> fraction = <int>[];
  while (_isDigit(at(c))) {
    fraction.add(codePoints[c++]);
  }
  final int fracd = fraction.length;
  final double frac =
      fracd > 0 ? double.parse(String.fromCharCodes(fraction)) : 0;
  if (at(c) == _upperE || at(c) == _e) c++;
  int expsign = 1;
  if (at(c) == _plusSign || at(c) == _hyphenMinus) {
    if (at(c) == _hyphenMinus) expsign = -1;
    c++;
  }
  final List<int> exponent = <int>[];
  while (_isDigit(at(c))) {
    exponent.add(codePoints[c++]);
  }
  final double exp =
      exponent.isEmpty ? 0 : double.parse(String.fromCharCodes(exponent));
  return sign *
      (intPart + frac * _pow10(-fracd.toDouble())) *
      _pow10(expsign * exp);
}

double _pow10(double exponent) {
  double result = 1;
  final int n = exponent.abs().round();
  for (int i = 0; i < n; i++) {
    result *= 10;
  }
  return exponent < 0 ? 1 / result : result;
}

const CssToken _leftParenthesisToken = CssToken(TokenType.leftParenthesisToken);
const CssToken _rightParenthesisToken =
    CssToken(TokenType.rightParenthesisToken);
const CssToken _commaToken = CssToken(TokenType.commaToken);
const CssToken _suffixMatchToken = CssToken(TokenType.suffixMatchToken);
const CssToken _prefixMatchToken = CssToken(TokenType.prefixMatchToken);
const CssToken _columnToken = CssToken(TokenType.columnToken);
const CssToken _dashMatchToken = CssToken(TokenType.dashMatchToken);
const CssToken _includeMatchToken = CssToken(TokenType.includeMatchToken);
const CssToken _leftCurlyBracketToken =
    CssToken(TokenType.leftCurlyBracketToken);
const CssToken _rightCurlyBracketToken =
    CssToken(TokenType.rightCurlyBracketToken);
const CssToken _substringMatchToken = CssToken(TokenType.substringMatchToken);
const CssToken _badUrlToken = CssToken(TokenType.badUrlToken);
const CssToken _badStringToken = CssToken(TokenType.badStringToken);
const CssToken _cdoToken = CssToken(TokenType.cdoToken);
const CssToken _cdcToken = CssToken(TokenType.cdcToken);
const CssToken _colonToken = CssToken(TokenType.colonToken);
const CssToken _semicolonToken = CssToken(TokenType.semicolonToken);
const CssToken _leftSquareBracketToken =
    CssToken(TokenType.leftSquareBracketToken);
const CssToken _rightSquareBracketToken =
    CssToken(TokenType.rightSquareBracketToken);
const CssToken _whitespaceToken = CssToken(TokenType.whitespaceToken);

/// The end-of-file token.
const CssToken eofToken = CssToken(TokenType.eofToken);

/// Streaming CSS tokenizer. Call [write] with input and [read] to obtain the
/// tokens.
class Tokenizer {
  final List<int> _value = <int>[];
  int _pos = 0;

  /// Appends [chunk] to the input buffer.
  void write(String chunk) {
    _value.addAll(chunk.runes);
  }

  /// Consumes the whole buffer and returns its tokens (without EOF).
  List<CssToken> read() {
    final List<CssToken> tokens = <CssToken>[];
    CssToken token = _consumeToken();
    while (!identical(token, eofToken)) {
      tokens.add(token);
      token = _consumeToken();
    }
    return tokens;
  }

  CssToken _consumeToken() {
    final int codePoint = _consumeCodePoint();

    switch (codePoint) {
      case _quotationMark:
        return _consumeStringToken(_quotationMark);
      case _numberSign:
        final int c1 = _peekCodePoint(0);
        final int c2 = _peekCodePoint(1);
        final int c3 = _peekCodePoint(2);
        if (_isNameCodePoint(c1) || _isValidEscape(c2, c3)) {
          final int flags =
              _isIdentifierStart(c1, c2, c3) ? flagId : flagUnrestricted;
          final String value = _consumeName();
          return HashToken(value, flags);
        }
        break;
      case _dollarSign:
        if (_peekCodePoint(0) == _equalsSign) {
          _consumeCodePoint();
          return _suffixMatchToken;
        }
        break;
      case _apostrophe:
        return _consumeStringToken(_apostrophe);
      case _leftParenthesis:
        return _leftParenthesisToken;
      case _rightParenthesis:
        return _rightParenthesisToken;
      case _asterisk:
        if (_peekCodePoint(0) == _equalsSign) {
          _consumeCodePoint();
          return _substringMatchToken;
        }
        break;
      case _plusSign:
        if (_isNumberStart(codePoint, _peekCodePoint(0), _peekCodePoint(1))) {
          _reconsumeCodePoint(codePoint);
          return _consumeNumericToken();
        }
        break;
      case _comma:
        return _commaToken;
      case _hyphenMinus:
        final int e1 = codePoint;
        final int e2 = _peekCodePoint(0);
        final int e3 = _peekCodePoint(1);
        if (_isNumberStart(e1, e2, e3)) {
          _reconsumeCodePoint(codePoint);
          return _consumeNumericToken();
        }
        if (_isIdentifierStart(e1, e2, e3)) {
          _reconsumeCodePoint(codePoint);
          return _consumeIdentLikeToken();
        }
        if (e2 == _hyphenMinus && e3 == _greaterThanSign) {
          _consumeCodePoint();
          _consumeCodePoint();
          return _cdcToken;
        }
        break;
      case _fullStop:
        if (_isNumberStart(codePoint, _peekCodePoint(0), _peekCodePoint(1))) {
          _reconsumeCodePoint(codePoint);
          return _consumeNumericToken();
        }
        break;
      case _solidus:
        if (_peekCodePoint(0) == _asterisk) {
          _consumeCodePoint();
          while (true) {
            int c = _consumeCodePoint();
            if (c == _asterisk) {
              c = _consumeCodePoint();
              if (c == _solidus) return _consumeToken();
            }
            if (c == _eof) return _consumeToken();
          }
        }
        break;
      case _colon:
        return _colonToken;
      case _semicolon:
        return _semicolonToken;
      case _lessThanSign:
        if (_peekCodePoint(0) == _exclamationMark &&
            _peekCodePoint(1) == _hyphenMinus &&
            _peekCodePoint(2) == _hyphenMinus) {
          _consumeCodePoint();
          _consumeCodePoint();
          return _cdoToken;
        }
        break;
      case _commercialAt:
        final int a1 = _peekCodePoint(0);
        final int a2 = _peekCodePoint(1);
        final int a3 = _peekCodePoint(2);
        if (_isIdentifierStart(a1, a2, a3)) {
          final String value = _consumeName();
          return StringValueToken(TokenType.atKeywordToken, value);
        }
        break;
      case _leftSquareBracket:
        return _leftSquareBracketToken;
      case _reverseSolidus:
        if (_isValidEscape(codePoint, _peekCodePoint(0))) {
          _reconsumeCodePoint(codePoint);
          return _consumeIdentLikeToken();
        }
        break;
      case _rightSquareBracket:
        return _rightSquareBracketToken;
      case _circumflexAccent:
        if (_peekCodePoint(0) == _equalsSign) {
          _consumeCodePoint();
          return _prefixMatchToken;
        }
        break;
      case _leftCurlyBracket:
        return _leftCurlyBracketToken;
      case _rightCurlyBracket:
        return _rightCurlyBracketToken;
      case _u:
      case _upperU:
        final int u1 = _peekCodePoint(0);
        final int u2 = _peekCodePoint(1);
        if (u1 == _plusSign && (_isHex(u2) || u2 == _questionMark)) {
          _consumeCodePoint();
          _consumeUnicodeRangeToken();
          // Upstream unshifts the `u` back in front of the remaining input.
          _pos--;
          _value[_pos] = codePoint;
          return _consumeIdentLikeToken();
        }
        _reconsumeCodePoint(codePoint);
        return _consumeIdentLikeToken();
      case _verticalLine:
        if (_peekCodePoint(0) == _equalsSign) {
          _consumeCodePoint();
          return _dashMatchToken;
        }
        if (_peekCodePoint(0) == _verticalLine) {
          _consumeCodePoint();
          return _columnToken;
        }
        break;
      case _tilde:
        if (_peekCodePoint(0) == _equalsSign) {
          _consumeCodePoint();
          return _includeMatchToken;
        }
        break;
      case _eof:
        return eofToken;
    }

    if (_isWhiteSpace(codePoint)) {
      _consumeWhiteSpace();
      return _whitespaceToken;
    }
    if (_isDigit(codePoint)) {
      _reconsumeCodePoint(codePoint);
      return _consumeNumericToken();
    }
    if (_isNameStartCodePoint(codePoint)) {
      _reconsumeCodePoint(codePoint);
      return _consumeIdentLikeToken();
    }
    return StringValueToken(
        TokenType.delimToken, String.fromCharCode(codePoint));
  }

  int _consumeCodePoint() => _pos < _value.length ? _value[_pos++] : _eof;

  void _reconsumeCodePoint(int codePoint) {
    if (codePoint == _eof) return;
    _pos--;
  }

  int _peekCodePoint(int delta) {
    final int index = _pos + delta;
    return index < _value.length ? _value[index] : _eof;
  }

  UnicodeRangeToken _consumeUnicodeRangeToken() {
    final List<int> digits = <int>[];
    int codePoint = _consumeCodePoint();
    while (_isHex(codePoint) && digits.length < 6) {
      digits.add(codePoint);
      codePoint = _consumeCodePoint();
    }
    bool questionMarks = false;
    while (codePoint == _questionMark && digits.length < 6) {
      digits.add(codePoint);
      codePoint = _consumeCodePoint();
      questionMarks = true;
    }
    if (questionMarks) {
      final int start = int.parse(
          String.fromCharCodes(
              digits.map((int d) => d == _questionMark ? _zero : d)),
          radix: 16);
      final int end = int.parse(
          String.fromCharCodes(
              digits.map((int d) => d == _questionMark ? _upperF : d)),
          radix: 16);
      return UnicodeRangeToken(start, end);
    }
    final int start =
        digits.isEmpty ? 0 : int.parse(String.fromCharCodes(digits), radix: 16);
    if (_peekCodePoint(0) == _hyphenMinus && _isHex(_peekCodePoint(1))) {
      _consumeCodePoint();
      codePoint = _consumeCodePoint();
      final List<int> endDigits = <int>[];
      while (_isHex(codePoint) && endDigits.length < 6) {
        endDigits.add(codePoint);
        codePoint = _consumeCodePoint();
      }
      final int end = int.parse(String.fromCharCodes(endDigits), radix: 16);
      return UnicodeRangeToken(start, end);
    }
    return UnicodeRangeToken(start, start);
  }

  CssToken _consumeIdentLikeToken() {
    final String value = _consumeName();
    if (value.toLowerCase() == 'url' && _peekCodePoint(0) == _leftParenthesis) {
      _consumeCodePoint();
      return _consumeUrlToken();
    } else if (_peekCodePoint(0) == _leftParenthesis) {
      _consumeCodePoint();
      return StringValueToken(TokenType.functionToken, value);
    }
    return StringValueToken(TokenType.identToken, value);
  }

  CssToken _consumeUrlToken() {
    final List<int> value = <int>[];
    _consumeWhiteSpace();
    if (_peekCodePoint(0) == _eof) {
      return const StringValueToken(TokenType.urlToken, '');
    }
    final int next = _peekCodePoint(0);
    if (next == _apostrophe || next == _quotationMark) {
      final CssToken stringToken = _consumeStringToken(_consumeCodePoint());
      if (stringToken is StringValueToken &&
          stringToken.type == TokenType.stringToken) {
        _consumeWhiteSpace();
        if (_peekCodePoint(0) == _eof ||
            _peekCodePoint(0) == _rightParenthesis) {
          _consumeCodePoint();
          return StringValueToken(TokenType.urlToken, stringToken.value);
        }
      }
      _consumeBadUrlRemnants();
      return _badUrlToken;
    }

    while (true) {
      final int codePoint = _consumeCodePoint();
      if (codePoint == _eof || codePoint == _rightParenthesis) {
        return StringValueToken(
            TokenType.urlToken, String.fromCharCodes(value));
      } else if (_isWhiteSpace(codePoint)) {
        _consumeWhiteSpace();
        if (_peekCodePoint(0) == _eof ||
            _peekCodePoint(0) == _rightParenthesis) {
          _consumeCodePoint();
          return StringValueToken(
              TokenType.urlToken, String.fromCharCodes(value));
        }
        _consumeBadUrlRemnants();
        return _badUrlToken;
      } else if (codePoint == _quotationMark ||
          codePoint == _apostrophe ||
          codePoint == _leftParenthesis ||
          _isNonPrintableCodePoint(codePoint)) {
        _consumeBadUrlRemnants();
        return _badUrlToken;
      } else if (codePoint == _reverseSolidus) {
        if (_isValidEscape(codePoint, _peekCodePoint(0))) {
          value.add(_consumeEscapedCodePoint());
        } else {
          _consumeBadUrlRemnants();
          return _badUrlToken;
        }
      } else {
        value.add(codePoint);
      }
    }
  }

  void _consumeWhiteSpace() {
    while (_isWhiteSpace(_peekCodePoint(0))) {
      _consumeCodePoint();
    }
  }

  void _consumeBadUrlRemnants() {
    while (true) {
      final int codePoint = _consumeCodePoint();
      if (codePoint == _rightParenthesis || codePoint == _eof) return;
      if (_isValidEscape(codePoint, _peekCodePoint(0))) {
        _consumeEscapedCodePoint();
      }
    }
  }

  CssToken _consumeStringToken(int endingCodePoint) {
    final StringBuffer value = StringBuffer();
    while (true) {
      final int codePoint = _consumeCodePoint();
      if (codePoint == _eof || codePoint == endingCodePoint) {
        return StringValueToken(TokenType.stringToken, value.toString());
      }
      if (codePoint == _lineFeed) {
        _reconsumeCodePoint(codePoint);
        return _badStringToken;
      }
      if (codePoint == _reverseSolidus) {
        final int next = _peekCodePoint(0);
        if (next == _eof) {
          value.writeCharCode(codePoint);
          continue;
        }
        if (next == _lineFeed) {
          _consumeCodePoint();
          continue;
        }
        if (_isValidEscape(codePoint, next)) {
          value.writeCharCode(_consumeEscapedCodePoint());
          continue;
        }
      }
      value.writeCharCode(codePoint);
    }
  }

  List<Object> _consumeNumber() {
    final List<int> repr = <int>[];
    int type = flagInteger;
    int c1 = _peekCodePoint(0);
    if (c1 == _plusSign || c1 == _hyphenMinus) {
      repr.add(_consumeCodePoint());
    }
    while (_isDigit(_peekCodePoint(0))) {
      repr.add(_consumeCodePoint());
    }
    c1 = _peekCodePoint(0);
    int c2 = _peekCodePoint(1);
    if (c1 == _fullStop && _isDigit(c2)) {
      repr
        ..add(_consumeCodePoint())
        ..add(_consumeCodePoint());
      type = flagNumber;
      while (_isDigit(_peekCodePoint(0))) {
        repr.add(_consumeCodePoint());
      }
    }
    c1 = _peekCodePoint(0);
    c2 = _peekCodePoint(1);
    final int c3 = _peekCodePoint(2);
    if ((c1 == _upperE || c1 == _e) &&
        (((c2 == _plusSign || c2 == _hyphenMinus) && _isDigit(c3)) ||
            _isDigit(c2))) {
      repr
        ..add(_consumeCodePoint())
        ..add(_consumeCodePoint());
      type = flagNumber;
      while (_isDigit(_peekCodePoint(0))) {
        repr.add(_consumeCodePoint());
      }
    }
    return <Object>[_stringToNumber(repr), type];
  }

  NumberValueToken _consumeNumericToken() {
    final List<Object> parsed = _consumeNumber();
    final double number = parsed[0] as double;
    final int flags = parsed[1] as int;
    final int c1 = _peekCodePoint(0);
    final int c2 = _peekCodePoint(1);
    final int c3 = _peekCodePoint(2);
    if (_isIdentifierStart(c1, c2, c3)) {
      final String unit = _consumeName();
      return DimensionToken(number, flags, unit);
    }
    if (c1 == _percentageSign) {
      _consumeCodePoint();
      return NumberValueToken(TokenType.percentageToken, number, flags);
    }
    return NumberValueToken(TokenType.numberToken, number, flags);
  }

  int _consumeEscapedCodePoint() {
    final int codePoint = _consumeCodePoint();
    if (_isHex(codePoint)) {
      final StringBuffer hex = StringBuffer(String.fromCharCode(codePoint));
      while (_isHex(_peekCodePoint(0)) && hex.length < 6) {
        hex.writeCharCode(_consumeCodePoint());
      }
      if (_isWhiteSpace(_peekCodePoint(0))) _consumeCodePoint();
      final int hexCodePoint = int.parse(hex.toString(), radix: 16);
      if (hexCodePoint == 0 ||
          _isSurrogateCodePoint(hexCodePoint) ||
          hexCodePoint > 0x10ffff) {
        return _replacementCharacter;
      }
      return hexCodePoint;
    }
    if (codePoint == _eof) return _replacementCharacter;
    return codePoint;
  }

  String _consumeName() {
    final StringBuffer result = StringBuffer();
    while (true) {
      final int codePoint = _consumeCodePoint();
      if (_isNameCodePoint(codePoint)) {
        result.writeCharCode(codePoint);
      } else if (_isValidEscape(codePoint, _peekCodePoint(0))) {
        result.writeCharCode(_consumeEscapedCodePoint());
      } else {
        _reconsumeCodePoint(codePoint);
        return result.toString();
      }
    }
  }
}
