/// CSS component value parser — port of html2canvas `css/syntax/parser.ts`.
library;

import 'tokenizer.dart';

/// A simple block (`(...)`, `[...]`, `{...}`).
class CssBlock extends CssValue {
  /// Component values inside the block.
  final List<CssValue> values;

  /// Creates a block whose [type] is the opening token type.
  CssBlock(super.type, this.values);
}

/// A CSS function (`rgb(...)`, `linear-gradient(...)`...).
class CssFunction extends CssValue {
  /// Function name.
  final String name;

  /// Arguments (raw component values, including commas/whitespace).
  final List<CssValue> values;

  /// Creates a function value.
  CssFunction(this.name, this.values) : super(TokenType.function);

  @override
  String toString() => 'CssFunction($name, $values)';
}

/// Thrown on CSS syntax errors.
class CssSyntaxError extends FormatException {
  /// Creates a syntax error.
  const CssSyntaxError(super.message);
}

/// Parser of CSS component values from a list of tokens.
class Parser {
  final List<CssToken> _tokens;
  int _pos = 0;

  /// Creates a parser over [tokens].
  Parser(List<CssToken> tokens) : _tokens = tokens;

  /// Tokenizes [value] and returns a parser for it.
  static Parser create(String value) {
    final Tokenizer tokenizer = Tokenizer()..write(value);
    return Parser(tokenizer.read());
  }

  /// Parses a single component value from [value].
  static CssValue parseValue(String value) =>
      Parser.create(value).parseComponentValue();

  /// Parses a list of component values from [value].
  static List<CssValue> parseValues(String value) =>
      Parser.create(value).parseComponentValues();

  /// Parses exactly one component value (surrounding whitespace allowed).
  CssValue parseComponentValue() {
    CssToken token = _consumeToken();
    while (token.type == TokenType.whitespaceToken) {
      token = _consumeToken();
    }
    if (token.type == TokenType.eofToken) {
      throw const CssSyntaxError(
          'Error parsing CSS component value, unexpected EOF');
    }
    _reconsumeToken(token);
    final CssValue value = _consumeComponentValue();
    do {
      token = _consumeToken();
    } while (token.type == TokenType.whitespaceToken);
    if (token.type == TokenType.eofToken) return value;
    throw const CssSyntaxError('Error parsing CSS component value, '
        'multiple values found when expecting only one');
  }

  /// Parses all component values until EOF.
  List<CssValue> parseComponentValues() {
    final List<CssValue> values = <CssValue>[];
    while (true) {
      final CssValue value = _consumeComponentValue();
      if (value.type == TokenType.eofToken) return values;
      values.add(value);
    }
  }

  CssValue _consumeComponentValue() {
    final CssToken token = _consumeToken();
    switch (token.type) {
      case TokenType.leftCurlyBracketToken:
      case TokenType.leftSquareBracketToken:
      case TokenType.leftParenthesisToken:
        return _consumeSimpleBlock(token.type);
      case TokenType.functionToken:
        return _consumeFunction(token as StringValueToken);
      default:
        return token;
    }
  }

  CssBlock _consumeSimpleBlock(TokenType type) {
    final CssBlock block = CssBlock(type, <CssValue>[]);
    CssToken token = _consumeToken();
    while (true) {
      if (token.type == TokenType.eofToken || _isEndingTokenFor(token, type)) {
        return block;
      }
      _reconsumeToken(token);
      block.values.add(_consumeComponentValue());
      token = _consumeToken();
    }
  }

  CssFunction _consumeFunction(StringValueToken functionToken) {
    final CssFunction cssFunction =
        CssFunction(functionToken.value, <CssValue>[]);
    while (true) {
      final CssToken token = _consumeToken();
      if (token.type == TokenType.eofToken ||
          token.type == TokenType.rightParenthesisToken) {
        return cssFunction;
      }
      _reconsumeToken(token);
      cssFunction.values.add(_consumeComponentValue());
    }
  }

  CssToken _consumeToken() =>
      _pos < _tokens.length ? _tokens[_pos++] : eofToken;

  void _reconsumeToken(CssToken token) {
    if (identical(token, eofToken) && _pos >= _tokens.length) return;
    _pos--;
  }
}

/// Whether [token] is a dimension token.
bool isDimensionToken(CssValue token) => token is DimensionToken;

/// Whether [token] is a plain number token.
bool isNumberToken(CssValue token) =>
    token is NumberValueToken && token.type == TokenType.numberToken;

/// Whether [token] is an identifier token.
bool isIdentToken(CssValue token) =>
    token is StringValueToken && token.type == TokenType.identToken;

/// Whether [token] is a string token.
bool isStringToken(CssValue token) =>
    token is StringValueToken && token.type == TokenType.stringToken;

/// Whether [token] is the identifier [value].
bool isIdentWithValue(CssValue token, String value) =>
    isIdentToken(token) && (token as StringValueToken).value == value;

/// Filters out whitespace tokens.
bool nonWhiteSpace(CssValue token) => token.type != TokenType.whitespaceToken;

/// Filters out whitespace and comma tokens.
bool nonFunctionArgSeparator(CssValue token) =>
    token.type != TokenType.whitespaceToken &&
    token.type != TokenType.commaToken;

/// Splits function arguments at commas, dropping whitespace.
List<List<CssValue>> parseFunctionArgs(List<CssValue> tokens) {
  final List<List<CssValue>> args = <List<CssValue>>[];
  List<CssValue> arg = <CssValue>[];
  for (final CssValue token in tokens) {
    if (token.type == TokenType.commaToken) {
      if (arg.isEmpty) {
        throw const CssSyntaxError(
            'Error parsing function args, zero tokens for arg');
      }
      args.add(arg);
      arg = <CssValue>[];
      continue;
    }
    if (token.type != TokenType.whitespaceToken) arg.add(token);
  }
  if (arg.isNotEmpty) args.add(arg);
  return args;
}

bool _isEndingTokenFor(CssToken token, TokenType type) {
  if (type == TokenType.leftCurlyBracketToken &&
      token.type == TokenType.rightCurlyBracketToken) {
    return true;
  }
  if (type == TokenType.leftSquareBracketToken &&
      token.type == TokenType.rightSquareBracketToken) {
    return true;
  }
  return type == TokenType.leftParenthesisToken &&
      token.type == TokenType.rightParenthesisToken;
}
