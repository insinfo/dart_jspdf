/// Parsed computed style — port of html2canvas `css/index.ts` and
/// `css/property-descriptors/*`.
///
/// [CssParsedDeclaration] is built from a property getter
/// (`getComputedStyle(el).getPropertyValue`) so it can be created on the
/// VM from a plain map (see [CssParsedDeclaration.fromMap]).
library;

import '../core.dart';
import 'counter.dart';
import 'parser.dart';
import 'tokenizer.dart';
import 'types.dart';

/// Reads a CSS property (kebab-case name) from a style declaration; returns
/// `null`/empty when unset.
typedef CssStyleGetter = String? Function(String property);

// ===========================================================================
// Enumerations (property-descriptors)
// ===========================================================================

/// `background-clip` / `background-origin` boxes.
enum BackgroundBox {
  /// `border-box`.
  borderBox,

  /// `padding-box`.
  paddingBox,

  /// `content-box`.
  contentBox,
}

/// `background-repeat`.
enum BackgroundRepeat {
  /// `repeat`.
  repeat,

  /// `no-repeat`.
  noRepeat,

  /// `repeat-x`.
  repeatX,

  /// `repeat-y`.
  repeatY,
}

/// `border-*-style`.
enum BorderStyle {
  /// `none`/`hidden`.
  none,

  /// `solid` and unsupported styles.
  solid,

  /// `dashed`.
  dashed,

  /// `dotted`.
  dotted,

  /// `double`.
  double,
}

/// `display` bit flags.
abstract final class Display {
  /// `none`.
  static const int none = 0;

  /// `block`.
  static const int block = 1 << 1;

  /// `inline`.
  static const int inline = 1 << 2;

  /// `run-in`.
  static const int runIn = 1 << 3;

  /// `flow`.
  static const int flow = 1 << 4;

  /// `flow-root`.
  static const int flowRoot = 1 << 5;

  /// `table`.
  static const int table = 1 << 6;

  /// `flex`.
  static const int flex = 1 << 7;

  /// `grid`.
  static const int grid = 1 << 8;

  /// `ruby`.
  static const int ruby = 1 << 9;

  /// `subgrid`.
  static const int subgrid = 1 << 10;

  /// `list-item`.
  static const int listItem = 1 << 11;

  /// `table-row-group`.
  static const int tableRowGroup = 1 << 12;

  /// `table-header-group`.
  static const int tableHeaderGroup = 1 << 13;

  /// `table-footer-group`.
  static const int tableFooterGroup = 1 << 14;

  /// `table-row`.
  static const int tableRow = 1 << 15;

  /// `table-cell`.
  static const int tableCell = 1 << 16;

  /// `table-column-group`.
  static const int tableColumnGroup = 1 << 17;

  /// `table-column`.
  static const int tableColumn = 1 << 18;

  /// `table-caption`.
  static const int tableCaption = 1 << 19;

  /// `ruby-base`.
  static const int rubyBase = 1 << 20;

  /// `ruby-text`.
  static const int rubyText = 1 << 21;

  /// `ruby-base-container`.
  static const int rubyBaseContainer = 1 << 22;

  /// `ruby-text-container`.
  static const int rubyTextContainer = 1 << 23;

  /// `contents`.
  static const int contents = 1 << 24;

  /// `inline-block`.
  static const int inlineBlock = 1 << 25;

  /// `inline-list-item`.
  static const int inlineListItem = 1 << 26;

  /// `inline-table`.
  static const int inlineTable = 1 << 27;

  /// `inline-flex`.
  static const int inlineFlex = 1 << 28;

  /// `inline-grid`.
  static const int inlineGrid = 1 << 29;
}

/// `float`.
enum CssFloat {
  /// `none`.
  none,

  /// `left`.
  left,

  /// `right`.
  right,

  /// `inline-start`.
  inlineStart,

  /// `inline-end`.
  inlineEnd,
}

/// `font-style`.
enum FontStyle {
  /// `normal`.
  normal('normal'),

  /// `italic`.
  italic('italic'),

  /// `oblique`.
  oblique('oblique');

  /// CSS keyword.
  final String cssName;

  const FontStyle(this.cssName);
}

/// `list-style-position`.
enum ListStylePosition {
  /// `inside`.
  inside,

  /// `outside`.
  outside,
}

/// `overflow`.
enum Overflow {
  /// `visible`.
  visible,

  /// `hidden`.
  hidden,

  /// `scroll`.
  scroll,

  /// `clip`.
  clip,

  /// `auto`.
  auto,
}

/// `overflow-wrap`.
enum OverflowWrap {
  /// `normal`.
  normal,

  /// `break-word` / `anywhere`.
  breakWord,
}

/// `paint-order` layers.
enum PaintOrderLayer {
  /// Fill.
  fill,

  /// Stroke.
  stroke,

  /// Markers.
  markers,
}

/// `position`.
enum CssPosition {
  /// `static`.
  static,

  /// `relative`.
  relative,

  /// `absolute`.
  absolute,

  /// `fixed`.
  fixed,

  /// `sticky`.
  sticky,
}

/// `text-align` (justify is rendered as center, like upstream).
enum TextAlign {
  /// `left`/`start`.
  left,

  /// `center`/`justify`.
  center,

  /// `right`/`end`.
  right,
}

/// `text-decoration-line`.
enum TextDecorationLine {
  /// `underline`.
  underline,

  /// `overline`.
  overline,

  /// `line-through`.
  lineThrough,

  /// `blink` (upstream maps `none` here).
  blink,
}

/// `text-transform`.
enum TextTransform {
  /// `none`.
  none,

  /// `lowercase`.
  lowercase,

  /// `uppercase`.
  uppercase,

  /// `capitalize`.
  capitalize,
}

/// `visibility`.
enum Visibility {
  /// `visible`.
  visible,

  /// `hidden`.
  hidden,

  /// `collapse`.
  collapse,
}

/// `word-break`.
enum WordBreak {
  /// `normal`.
  normal,

  /// `break-all`.
  breakAll,

  /// `keep-all`.
  keepAll,
}

/// `direction`.
enum Direction {
  /// `ltr`.
  ltr,

  /// `rtl`.
  rtl,
}

/// `z-index` value.
class ZIndex {
  /// Stack order.
  final double order;

  /// Whether `z-index: auto`.
  final bool auto;

  /// Creates a z-index.
  const ZIndex({required this.order, required this.auto});
}

/// A `box-shadow` entry.
class BoxShadowItem {
  /// `inset`.
  bool inset = false;

  /// Shadow color.
  Color color = 0x000000ff;

  /// X offset.
  NumberValueToken offsetX = zeroLength;

  /// Y offset.
  NumberValueToken offsetY = zeroLength;

  /// Blur radius.
  NumberValueToken blur = zeroLength;

  /// Spread radius.
  NumberValueToken spread = zeroLength;
}

/// A `text-shadow` entry.
class TextShadowItem {
  /// Shadow color.
  Color color = transparentColor;

  /// X offset.
  NumberValueToken offsetX = zeroLength;

  /// Y offset.
  NumberValueToken offsetY = zeroLength;

  /// Blur radius.
  NumberValueToken blur = zeroLength;
}

/// A 2D affine matrix `[a, b, c, d, e, f]`.
typedef CssMatrix = List<double>;

/// A `quotes` pair.
class CssQuote {
  /// Opening quote.
  final String open;

  /// Closing quote.
  final String close;

  /// Creates a quote pair.
  const CssQuote(this.open, this.close);
}

// ===========================================================================
// Descriptor parse functions
// ===========================================================================

List<CssValue> _values(String? value, String initial) {
  final String source = value == null || value.trim().isEmpty ? initial : value;
  return Parser.create(source).parseComponentValues();
}

CssValue _value(String? value, String initial) {
  final String source = value == null || value.trim().isEmpty ? initial : value;
  return Parser.create(source).parseComponentValue();
}

String _ident(String? value, String initial) {
  try {
    final CssValue token = _value(value, initial);
    return isIdentToken(token) ? (token as StringValueToken).value : initial;
  } catch (_) {
    return initial;
  }
}

/// Parses a `background-clip`/`background-origin` list.
List<BackgroundBox> parseBackgroundBox(List<CssValue> tokens) => tokens
        .where(nonWhiteSpace)
        .where((CssValue t) => t.type != TokenType.commaToken)
        .map((CssValue token) {
      if (isIdentToken(token)) {
        switch ((token as StringValueToken).value) {
          case 'padding-box':
            return BackgroundBox.paddingBox;
          case 'content-box':
            return BackgroundBox.contentBox;
        }
      }
      return BackgroundBox.borderBox;
    }).toList();

/// Parses `background-image`.
List<CssImage> parseBackgroundImage(List<CssValue> tokens,
    [Html2CanvasContext? context]) {
  if (tokens.isEmpty) return <CssImage>[];
  if (isIdentWithValue(tokens.first, 'none')) return <CssImage>[];
  return tokens
      .where((CssValue v) => nonFunctionArgSeparator(v) && isSupportedImage(v))
      .map((CssValue v) => parseImage(v, context))
      .toList();
}

/// Parses `background-position`.
List<LengthPercentageTuple> parseBackgroundPosition(List<CssValue> tokens) =>
    parseFunctionArgs(tokens)
        .map((List<CssValue> values) =>
            values.where(isLengthPercentage).cast<LengthPercentage>().toList())
        .map(parseLengthPercentageTuple)
        .toList();

/// Parses `background-repeat`.
List<BackgroundRepeat> parseBackgroundRepeat(List<CssValue> tokens) =>
    parseFunctionArgs(tokens)
        .map((List<CssValue> values) => values
            .where(isIdentToken)
            .map((CssValue t) => (t as StringValueToken).value)
            .join(' '))
        .map((String value) {
      switch (value) {
        case 'no-repeat':
          return BackgroundRepeat.noRepeat;
        case 'repeat-x':
        case 'repeat no-repeat':
          return BackgroundRepeat.repeatX;
        case 'repeat-y':
        case 'no-repeat repeat':
          return BackgroundRepeat.repeatY;
        case 'repeat':
        default:
          return BackgroundRepeat.repeat;
      }
    }).toList();

/// Parses `background-size` (each entry: idents and/or length-percentages).
List<List<CssValue>> parseBackgroundSize(List<CssValue> tokens) =>
    parseFunctionArgs(tokens)
        .map((List<CssValue> values) => values
            .where((CssValue v) => isIdentToken(v) || isLengthPercentage(v))
            .toList())
        .toList();

/// Parses a border radius (`<lp> <lp>?`).
LengthPercentageTuple parseBorderRadius(List<CssValue> tokens) =>
    parseLengthPercentageTuple(
        tokens.where(isLengthPercentage).cast<LengthPercentage>().toList());

/// Parses a border style keyword.
BorderStyle parseBorderStyle(String style) {
  switch (style) {
    case 'none':
    case 'hidden':
      return BorderStyle.none;
    case 'dashed':
      return BorderStyle.dashed;
    case 'dotted':
      return BorderStyle.dotted;
    case 'double':
      return BorderStyle.double;
  }
  return BorderStyle.solid;
}

/// Parses a border width (dimension → px, otherwise 0).
double parseBorderWidth(CssValue token) =>
    token is DimensionToken ? token.number : 0;

/// Parses `box-shadow`.
List<BoxShadowItem> parseBoxShadow(List<CssValue> tokens) {
  if (tokens.length == 1 && isIdentWithValue(tokens[0], 'none')) {
    return <BoxShadowItem>[];
  }
  return parseFunctionArgs(tokens).map((List<CssValue> values) {
    final BoxShadowItem shadow = BoxShadowItem();
    int c = 0;
    for (final CssValue token in values) {
      if (isIdentWithValue(token, 'inset')) {
        shadow.inset = true;
      } else if (isLength(token)) {
        final NumberValueToken length = token as NumberValueToken;
        if (c == 0) {
          shadow.offsetX = length;
        } else if (c == 1) {
          shadow.offsetY = length;
        } else if (c == 2) {
          shadow.blur = length;
        } else {
          shadow.spread = length;
        }
        c++;
      } else {
        shadow.color = parseColorValue(token);
      }
    }
    return shadow;
  }).toList();
}

int _parseDisplayValue(String display) {
  switch (display) {
    case 'block':
    case '-webkit-box':
      return Display.block;
    case 'inline':
      return Display.inline;
    case 'run-in':
      return Display.runIn;
    case 'flow':
      return Display.flow;
    case 'flow-root':
      return Display.flowRoot;
    case 'table':
      return Display.table;
    case 'flex':
    case '-webkit-flex':
      return Display.flex;
    case 'grid':
    case '-ms-grid':
      return Display.grid;
    case 'ruby':
      return Display.ruby;
    case 'subgrid':
      return Display.subgrid;
    case 'list-item':
      return Display.listItem;
    case 'table-row-group':
      return Display.tableRowGroup;
    case 'table-header-group':
      return Display.tableHeaderGroup;
    case 'table-footer-group':
      return Display.tableFooterGroup;
    case 'table-row':
      return Display.tableRow;
    case 'table-cell':
      return Display.tableCell;
    case 'table-column-group':
      return Display.tableColumnGroup;
    case 'table-column':
      return Display.tableColumn;
    case 'table-caption':
      return Display.tableCaption;
    case 'ruby-base':
      return Display.rubyBase;
    case 'ruby-text':
      return Display.rubyText;
    case 'ruby-base-container':
      return Display.rubyBaseContainer;
    case 'ruby-text-container':
      return Display.rubyTextContainer;
    case 'contents':
      return Display.contents;
    case 'inline-block':
      return Display.inlineBlock;
    case 'inline-list-item':
      return Display.inlineListItem;
    case 'inline-table':
      return Display.inlineTable;
    case 'inline-flex':
      return Display.inlineFlex;
    case 'inline-grid':
      return Display.inlineGrid;
  }
  return Display.none;
}

/// Parses `display` into [Display] bit flags.
int parseDisplay(List<CssValue> tokens) => tokens.where(isIdentToken).fold(
    Display.none,
    (int bit, CssValue t) =>
        bit | _parseDisplayValue((t as StringValueToken).value));

/// Parses `float`.
CssFloat parseFloat(String value) {
  switch (value) {
    case 'left':
      return CssFloat.left;
    case 'right':
      return CssFloat.right;
    case 'inline-start':
      return CssFloat.inlineStart;
    case 'inline-end':
      return CssFloat.inlineEnd;
  }
  return CssFloat.none;
}

/// Parses `font-family` into a list of families (multi-word names quoted).
List<String> parseFontFamilyValue(List<CssValue> tokens) {
  final List<String> accumulator = <String>[];
  final List<String> results = <String>[];
  for (final CssValue token in tokens) {
    switch (token.type) {
      case TokenType.identToken:
      case TokenType.stringToken:
        accumulator.add((token as StringValueToken).value);
        break;
      case TokenType.numberToken:
        accumulator.add(_formatNumber((token as NumberValueToken).number));
        break;
      case TokenType.commaToken:
        results.add(accumulator.join(' '));
        accumulator.clear();
        break;
      default:
        break;
    }
  }
  if (accumulator.isNotEmpty) results.add(accumulator.join(' '));
  return results.map((String r) => r.contains(' ') ? "'$r'" : r).toList();
}

String _formatNumber(double value) =>
    value == value.roundToDouble() ? value.toInt().toString() : '$value';

/// Parses `font-style`.
FontStyle parseFontStyle(String value) {
  switch (value) {
    case 'oblique':
      return FontStyle.oblique;
    case 'italic':
      return FontStyle.italic;
    case 'normal':
    default:
      return FontStyle.normal;
  }
}

/// Parses `font-weight` to a number.
double parseFontWeight(CssValue token) {
  if (isNumberToken(token)) return (token as NumberValueToken).number;
  if (isIdentToken(token)) {
    switch ((token as StringValueToken).value) {
      case 'bold':
        return 700;
      case 'normal':
      default:
        return 400;
    }
  }
  return 400;
}

/// Parses `letter-spacing` to px.
double parseLetterSpacing(CssValue token) {
  if (isIdentWithValue(token, 'normal')) return 0;
  if (token is NumberValueToken &&
      (token.type == TokenType.numberToken ||
          token.type == TokenType.dimensionToken)) {
    return token.number;
  }
  return 0;
}

/// Computes the used line height for [token] and [fontSize].
double computeLineHeight(CssValue token, double fontSize) {
  if (isIdentWithValue(token, 'normal')) return 1.2 * fontSize;
  if (token is NumberValueToken && token.type == TokenType.numberToken) {
    return fontSize * token.number;
  }
  if (isLengthPercentage(token)) {
    return getAbsoluteValue(token as LengthPercentage, fontSize);
  }
  return fontSize;
}

/// Parses `overflow` (one or two keywords).
List<Overflow> parseOverflow(List<CssValue> tokens) =>
    tokens.where(isIdentToken).map((CssValue t) {
      switch ((t as StringValueToken).value) {
        case 'hidden':
          return Overflow.hidden;
        case 'scroll':
          return Overflow.scroll;
        case 'clip':
          return Overflow.clip;
        case 'auto':
          return Overflow.auto;
        case 'visible':
        default:
          return Overflow.visible;
      }
    }).toList();

/// Parses `paint-order`.
List<PaintOrderLayer> parsePaintOrder(List<CssValue> tokens) {
  final List<PaintOrderLayer> layers = <PaintOrderLayer>[];
  for (final CssValue token in tokens.where(isIdentToken)) {
    switch ((token as StringValueToken).value) {
      case 'stroke':
        layers.add(PaintOrderLayer.stroke);
        break;
      case 'fill':
        layers.add(PaintOrderLayer.fill);
        break;
      case 'markers':
        layers.add(PaintOrderLayer.markers);
        break;
    }
  }
  for (final PaintOrderLayer value in PaintOrderLayer.values) {
    if (!layers.contains(value)) layers.add(value);
  }
  return layers;
}

/// Parses `position`.
CssPosition parsePosition(String value) {
  switch (value) {
    case 'relative':
      return CssPosition.relative;
    case 'absolute':
      return CssPosition.absolute;
    case 'fixed':
      return CssPosition.fixed;
    case 'sticky':
      return CssPosition.sticky;
  }
  return CssPosition.static;
}

/// Parses `text-align`.
TextAlign parseTextAlign(String value) {
  switch (value) {
    case 'right':
    case 'end':
      return TextAlign.right;
    case 'center':
    case 'justify':
      return TextAlign.center;
    case 'left':
    default:
      return TextAlign.left;
  }
}

/// Parses `text-decoration-line` (or the `text-decoration` shorthand).
List<TextDecorationLine> parseTextDecorationLine(List<CssValue> tokens) {
  final List<TextDecorationLine> lines = <TextDecorationLine>[];
  for (final CssValue token in tokens.where(isIdentToken)) {
    switch ((token as StringValueToken).value) {
      case 'underline':
        lines.add(TextDecorationLine.underline);
        break;
      case 'overline':
        lines.add(TextDecorationLine.overline);
        break;
      case 'line-through':
        lines.add(TextDecorationLine.lineThrough);
        break;
      case 'none':
        lines.add(TextDecorationLine.blink);
        break;
    }
  }
  return lines;
}

/// Parses `text-shadow`.
List<TextShadowItem> parseTextShadow(List<CssValue> tokens) {
  if (tokens.length == 1 && isIdentWithValue(tokens[0], 'none')) {
    return <TextShadowItem>[];
  }
  return parseFunctionArgs(tokens).map((List<CssValue> values) {
    final TextShadowItem shadow = TextShadowItem();
    int c = 0;
    for (final CssValue token in values) {
      if (isLength(token)) {
        final NumberValueToken length = token as NumberValueToken;
        if (c == 0) {
          shadow.offsetX = length;
        } else if (c == 1) {
          shadow.offsetY = length;
        } else {
          shadow.blur = length;
        }
        c++;
      } else {
        shadow.color = parseColorValue(token);
      }
    }
    return shadow;
  }).toList();
}

/// Parses `text-transform`.
TextTransform parseTextTransform(String value) {
  switch (value) {
    case 'uppercase':
      return TextTransform.uppercase;
    case 'lowercase':
      return TextTransform.lowercase;
    case 'capitalize':
      return TextTransform.capitalize;
  }
  return TextTransform.none;
}

/// Parses `transform` (`matrix()`/`matrix3d()` as returned by computed
/// styles); `null` for `none`.
CssMatrix? parseTransform(CssValue token) {
  if (isIdentWithValue(token, 'none')) return null;
  if (token is CssFunction) {
    final List<double> values = token.values
        .where((CssValue a) => a.type == TokenType.numberToken)
        .map((CssValue a) => (a as NumberValueToken).number)
        .toList();
    switch (token.name) {
      case 'matrix':
        return values.length == 6 ? values : null;
      case 'matrix3d':
        // 3D transforms are flattened to their 2D part (like upstream).
        return values.length == 16
            ? <double>[
                values[0],
                values[1],
                values[4],
                values[5],
                values[12],
                values[13],
              ]
            : null;
    }
    throw FormatException(
        'Attempting to parse an unsupported transform function "${token.name}"');
  }
  return null;
}

/// Parses `transform-origin` (two length-percentages, default 50% 50%).
List<LengthPercentage> parseTransformOrigin(List<CssValue> tokens) {
  final List<LengthPercentage> origins =
      tokens.where(isLengthPercentage).cast<LengthPercentage>().toList();
  if (origins.length < 2) {
    return const <LengthPercentage>[fiftyPercent, fiftyPercent];
  }
  return <LengthPercentage>[origins[0], origins[1]];
}

/// Parses `visibility`.
Visibility parseVisibility(String value) {
  switch (value) {
    case 'hidden':
      return Visibility.hidden;
    case 'collapse':
      return Visibility.collapse;
    case 'visible':
    default:
      return Visibility.visible;
  }
}

/// Parses `word-break`.
WordBreak parseWordBreak(String value) {
  switch (value) {
    case 'break-all':
      return WordBreak.breakAll;
    case 'keep-all':
      return WordBreak.keepAll;
    case 'normal':
    default:
      return WordBreak.normal;
  }
}

/// Parses `z-index`.
ZIndex parseZIndex(CssValue token) {
  if (isIdentToken(token)) return const ZIndex(order: 0, auto: true);
  if (isNumberToken(token)) {
    return ZIndex(order: (token as NumberValueToken).number, auto: false);
  }
  throw const FormatException('Invalid z-index number parsed');
}

/// Parses `counter-increment` (`null` for `none`).
List<MapEntry<String, int>>? parseCounterIncrement(List<CssValue> tokens) {
  if (tokens.isEmpty || isIdentWithValue(tokens.first, 'none')) return null;
  final List<CssValue> filtered = tokens.where(nonWhiteSpace).toList();
  final List<MapEntry<String, int>> increments = <MapEntry<String, int>>[];
  for (int i = 0; i < filtered.length; i++) {
    final CssValue counter = filtered[i];
    final CssValue? next = i + 1 < filtered.length ? filtered[i + 1] : null;
    if (counter.type == TokenType.identToken) {
      final int increment = next != null && isNumberToken(next)
          ? (next as NumberValueToken).number.toInt()
          : 1;
      increments.add(MapEntry<String, int>(
          (counter as StringValueToken).value, increment));
    }
  }
  return increments;
}

/// Parses `counter-reset`.
List<MapEntry<String, int>> parseCounterReset(List<CssValue> tokens) {
  if (tokens.isEmpty) return <MapEntry<String, int>>[];
  final List<CssValue> filtered = tokens.where(nonWhiteSpace).toList();
  final List<MapEntry<String, int>> resets = <MapEntry<String, int>>[];
  for (int i = 0; i < filtered.length; i++) {
    final CssValue counter = filtered[i];
    final CssValue? next = i + 1 < filtered.length ? filtered[i + 1] : null;
    if (isIdentToken(counter) &&
        (counter as StringValueToken).value != 'none') {
      final int reset = next != null && isNumberToken(next)
          ? (next as NumberValueToken).number.toInt()
          : 0;
      resets.add(MapEntry<String, int>(counter.value, reset));
    }
  }
  return resets;
}

/// Parses `quotes` (`null` for `none`/invalid).
List<CssQuote>? parseQuotes(List<CssValue> tokens) {
  if (tokens.isEmpty || isIdentWithValue(tokens.first, 'none')) return null;
  final List<StringValueToken> filtered =
      tokens.where(isStringToken).cast<StringValueToken>().toList();
  if (filtered.length.isOdd) return null;
  return <CssQuote>[
    for (int i = 0; i < filtered.length; i += 2)
      CssQuote(filtered[i].value, filtered[i + 1].value),
  ];
}

/// Returns the open/close quote for nesting [depth].
String getQuote(List<CssQuote>? quotes, int depth, bool open) {
  if (quotes == null || quotes.isEmpty) return '';
  final int index =
      depth < 0 ? 0 : (depth < quotes.length ? depth : quotes.length - 1);
  final CssQuote quote = quotes[index];
  return open ? quote.open : quote.close;
}

// ===========================================================================
// CSSParsedDeclaration
// ===========================================================================

T _safe<T>(Html2CanvasContext? context, String property, T Function() parse,
    T Function() fallback) {
  try {
    return parse();
  } catch (e) {
    context?.logger.debug('Unable to parse "$property": $e');
    return fallback();
  }
}

/// Parsed subset of a computed style needed for painting.
class CssParsedDeclaration {
  /// `animation-duration` (ms).
  List<double> animationDuration;

  /// `background-clip`.
  List<BackgroundBox> backgroundClip;

  /// `background-color`.
  Color backgroundColor;

  /// `background-image`.
  List<CssImage> backgroundImage;

  /// `background-origin`.
  List<BackgroundBox> backgroundOrigin;

  /// `background-position`.
  List<LengthPercentageTuple> backgroundPosition;

  /// `background-repeat`.
  List<BackgroundRepeat> backgroundRepeat;

  /// `background-size`.
  List<List<CssValue>> backgroundSize;

  /// `border-top-color`.
  Color borderTopColor;

  /// `border-right-color`.
  Color borderRightColor;

  /// `border-bottom-color`.
  Color borderBottomColor;

  /// `border-left-color`.
  Color borderLeftColor;

  /// `border-top-left-radius`.
  LengthPercentageTuple borderTopLeftRadius;

  /// `border-top-right-radius`.
  LengthPercentageTuple borderTopRightRadius;

  /// `border-bottom-right-radius`.
  LengthPercentageTuple borderBottomRightRadius;

  /// `border-bottom-left-radius`.
  LengthPercentageTuple borderBottomLeftRadius;

  /// `border-top-style`.
  BorderStyle borderTopStyle;

  /// `border-right-style`.
  BorderStyle borderRightStyle;

  /// `border-bottom-style`.
  BorderStyle borderBottomStyle;

  /// `border-left-style`.
  BorderStyle borderLeftStyle;

  /// `border-top-width` (px).
  double borderTopWidth;

  /// `border-right-width` (px).
  double borderRightWidth;

  /// `border-bottom-width` (px).
  double borderBottomWidth;

  /// `border-left-width` (px).
  double borderLeftWidth;

  /// `box-shadow`.
  List<BoxShadowItem> boxShadow;

  /// `color`.
  Color color;

  /// `direction`.
  Direction direction;

  /// `display` bit flags.
  int display;

  /// `float`.
  CssFloat float;

  /// `font-family` list.
  List<String> fontFamily;

  /// `font-size`.
  NumberValueToken fontSize;

  /// `font-style`.
  FontStyle fontStyle;

  /// `font-variant`.
  List<String> fontVariant;

  /// `font-weight`.
  double fontWeight;

  /// `letter-spacing` (px).
  double letterSpacing;

  /// `line-break`.
  String lineBreak;

  /// `line-height` (raw token).
  CssValue lineHeight;

  /// `list-style-image`.
  CssImage? listStyleImage;

  /// `list-style-position`.
  ListStylePosition listStylePosition;

  /// `list-style-type`.
  ListStyleType listStyleType;

  /// `margin-top` (raw token).
  CssValue marginTop;

  /// `margin-right` (raw token).
  CssValue marginRight;

  /// `margin-bottom` (raw token).
  CssValue marginBottom;

  /// `margin-left` (raw token).
  CssValue marginLeft;

  /// `opacity`.
  double opacity;

  /// Horizontal overflow.
  Overflow overflowX;

  /// Vertical overflow.
  Overflow overflowY;

  /// `overflow-wrap`.
  OverflowWrap overflowWrap;

  /// `padding-top`.
  LengthPercentage paddingTop;

  /// `padding-right`.
  LengthPercentage paddingRight;

  /// `padding-bottom`.
  LengthPercentage paddingBottom;

  /// `padding-left`.
  LengthPercentage paddingLeft;

  /// `paint-order`.
  List<PaintOrderLayer> paintOrder;

  /// `position`.
  CssPosition position;

  /// `text-align`.
  TextAlign textAlign;

  /// `text-decoration-color`.
  Color textDecorationColor;

  /// `text-decoration-line`.
  List<TextDecorationLine> textDecorationLine;

  /// `text-shadow`.
  List<TextShadowItem> textShadow;

  /// `text-transform`.
  TextTransform textTransform;

  /// `transform` matrix or `null`.
  CssMatrix? transform;

  /// `transform-origin`.
  List<LengthPercentage> transformOrigin;

  /// `visibility`.
  Visibility visibility;

  /// `-webkit-text-stroke-color`.
  Color webkitTextStrokeColor;

  /// `-webkit-text-stroke-width` (px).
  double webkitTextStrokeWidth;

  /// `word-break`.
  WordBreak wordBreak;

  /// `z-index`.
  ZIndex zIndex;

  /// Parses the declaration read through [style].
  factory CssParsedDeclaration(CssStyleGetter style,
      [Html2CanvasContext? context]) {
    Color colorOf(String property, {String? fallbackProperty}) {
      String? value = style(property);
      if ((value == null || value.isEmpty) && fallbackProperty != null) {
        value = style(fallbackProperty);
      }
      return _safe(
          context,
          property,
          () => parseColorValue(_value(value, 'transparent')),
          () => transparentColor);
    }

    LengthPercentageTuple radius(String property) => _safe(
        context,
        property,
        () => parseBorderRadius(_values(style(property), '0 0')),
        () => <LengthPercentage>[zeroLength]);

    double width(String property) => _safe(context, property,
        () => parseBorderWidth(_value(style(property), '0')), () => 0);

    LengthPercentage padding(String property) => _safe(context, property, () {
          final CssValue value = _value(style(property), '0');
          return isLengthPercentage(value)
              ? value as LengthPercentage
              : zeroLength;
        }, () => zeroLength);

    CssValue token(String property, String initial) => _safe(context, property,
        () => _value(style(property), initial), () => _value(null, initial));

    final List<Overflow> overflowTuple = _safe(
        context,
        'overflow',
        () => parseOverflow(_values(style('overflow'), 'visible')),
        () => <Overflow>[Overflow.visible]);
    final List<Overflow> overflow =
        overflowTuple.isEmpty ? <Overflow>[Overflow.visible] : overflowTuple;

    String? textDecorationLineValue = style('text-decoration-line');
    if (textDecorationLineValue == null || textDecorationLineValue.isEmpty) {
      textDecorationLineValue = style('text-decoration');
    }

    final String overflowWrapValue =
        _ident(style('overflow-wrap') ?? style('word-wrap'), 'normal');

    return CssParsedDeclaration._(
      animationDuration: _safe(context, 'animation-duration', () {
        return _values(style('animation-duration'), '0s')
            .whereType<DimensionToken>()
            .map(parseTime)
            .toList();
      }, () => <double>[0]),
      backgroundClip: _safe(
          context,
          'background-clip',
          () => parseBackgroundBox(
              _values(style('background-clip'), 'border-box')),
          () => <BackgroundBox>[BackgroundBox.borderBox]),
      backgroundColor: colorOf('background-color'),
      backgroundImage: _safe(
          context,
          'background-image',
          () => parseBackgroundImage(
              _values(style('background-image'), 'none'), context),
          () => <CssImage>[]),
      backgroundOrigin: _safe(
          context,
          'background-origin',
          () => parseBackgroundBox(
              _values(style('background-origin'), 'border-box')),
          () => <BackgroundBox>[BackgroundBox.borderBox]),
      backgroundPosition: _safe(
          context,
          'background-position',
          () => parseBackgroundPosition(
              _values(style('background-position'), '0% 0%')),
          () => <LengthPercentageTuple>[
                <LengthPercentage>[zeroLength, zeroLength]
              ]),
      backgroundRepeat: _safe(
          context,
          'background-repeat',
          () => parseBackgroundRepeat(
              _values(style('background-repeat'), 'repeat')),
          () => <BackgroundRepeat>[BackgroundRepeat.repeat]),
      backgroundSize: _safe(
          context,
          'background-size',
          () => parseBackgroundSize(_values(style('background-size'), '0')),
          () => <List<CssValue>>[]),
      borderTopColor: colorOf('border-top-color'),
      borderRightColor: colorOf('border-right-color'),
      borderBottomColor: colorOf('border-bottom-color'),
      borderLeftColor: colorOf('border-left-color'),
      borderTopLeftRadius: radius('border-top-left-radius'),
      borderTopRightRadius: radius('border-top-right-radius'),
      borderBottomRightRadius: radius('border-bottom-right-radius'),
      borderBottomLeftRadius: radius('border-bottom-left-radius'),
      borderTopStyle:
          parseBorderStyle(_ident(style('border-top-style'), 'solid')),
      borderRightStyle:
          parseBorderStyle(_ident(style('border-right-style'), 'solid')),
      borderBottomStyle:
          parseBorderStyle(_ident(style('border-bottom-style'), 'solid')),
      borderLeftStyle:
          parseBorderStyle(_ident(style('border-left-style'), 'solid')),
      borderTopWidth: width('border-top-width'),
      borderRightWidth: width('border-right-width'),
      borderBottomWidth: width('border-bottom-width'),
      borderLeftWidth: width('border-left-width'),
      boxShadow: _safe(
          context,
          'box-shadow',
          () => parseBoxShadow(_values(style('box-shadow'), 'none')),
          () => <BoxShadowItem>[]),
      color: colorOf('color'),
      direction: _ident(style('direction'), 'ltr') == 'rtl'
          ? Direction.rtl
          : Direction.ltr,
      display: _safe(
          context,
          'display',
          () => parseDisplay(_values(style('display'), 'inline-block')),
          () => Display.inlineBlock),
      float: parseFloat(_ident(style('float'), 'none')),
      fontFamily: _safe(
          context,
          'font-family',
          () => parseFontFamilyValue(_values(style('font-family'), '')),
          () => <String>[]),
      fontSize: _safe(context, 'font-size', () {
        final CssValue value = _value(style('font-size'), '0');
        return isLength(value) ? value as NumberValueToken : zeroLength;
      }, () => zeroLength),
      fontStyle: parseFontStyle(_ident(style('font-style'), 'normal')),
      fontVariant: _safe(
          context,
          'font-variant',
          () => _values(style('font-variant'), 'none')
              .where(isIdentToken)
              .map((CssValue t) => (t as StringValueToken).value)
              .toList(),
          () => <String>[]),
      fontWeight: _safe(
          context,
          'font-weight',
          () => parseFontWeight(_value(style('font-weight'), 'normal')),
          () => 400),
      letterSpacing: _safe(
          context,
          'letter-spacing',
          () => parseLetterSpacing(_value(style('letter-spacing'), '0')),
          () => 0),
      lineBreak: _ident(style('line-break'), 'normal'),
      lineHeight: token('line-height', 'normal'),
      listStyleImage: _safe(context, 'list-style-image', () {
        final CssValue value = _value(style('list-style-image'), 'none');
        return isIdentWithValue(value, 'none')
            ? null
            : parseImage(value, context);
      }, () => null),
      listStylePosition:
          _ident(style('list-style-position'), 'outside') == 'inside'
              ? ListStylePosition.inside
              : ListStylePosition.outside,
      listStyleType:
          ListStyleType.parse(_ident(style('list-style-type'), 'none')),
      marginTop: token('margin-top', '0'),
      marginRight: token('margin-right', '0'),
      marginBottom: token('margin-bottom', '0'),
      marginLeft: token('margin-left', '0'),
      opacity: _safe(context, 'opacity', () {
        final CssValue value = _value(style('opacity'), '1');
        return isNumberToken(value) ? (value as NumberValueToken).number : 1;
      }, () => 1),
      overflowX: overflow[0],
      overflowY: overflow[overflow.length > 1 ? 1 : 0],
      overflowWrap:
          overflowWrapValue == 'break-word' || overflowWrapValue == 'anywhere'
              ? OverflowWrap.breakWord
              : OverflowWrap.normal,
      paddingTop: padding('padding-top'),
      paddingRight: padding('padding-right'),
      paddingBottom: padding('padding-bottom'),
      paddingLeft: padding('padding-left'),
      paintOrder: _safe(
          context,
          'paint-order',
          () => parsePaintOrder(_values(style('paint-order'), 'normal')),
          () => List<PaintOrderLayer>.of(PaintOrderLayer.values)),
      position: parsePosition(_ident(style('position'), 'static')),
      textAlign: parseTextAlign(_ident(style('text-align'), 'left')),
      textDecorationColor:
          colorOf('text-decoration-color', fallbackProperty: 'color'),
      textDecorationLine: _safe(
          context,
          'text-decoration-line',
          () =>
              parseTextDecorationLine(_values(textDecorationLineValue, 'none')),
          () => <TextDecorationLine>[]),
      textShadow: _safe(
          context,
          'text-shadow',
          () => parseTextShadow(_values(style('text-shadow'), 'none')),
          () => <TextShadowItem>[]),
      textTransform:
          parseTextTransform(_ident(style('text-transform'), 'none')),
      transform: _safe(context, 'transform',
          () => parseTransform(_value(style('transform'), 'none')), () => null),
      transformOrigin: _safe(
          context,
          'transform-origin',
          () => parseTransformOrigin(
              _values(style('transform-origin'), '50% 50%')),
          () => const <LengthPercentage>[fiftyPercent, fiftyPercent]),
      visibility: parseVisibility(_ident(style('visibility'), 'visible')),
      webkitTextStrokeColor: colorOf('-webkit-text-stroke-color'),
      webkitTextStrokeWidth: width('-webkit-text-stroke-width'),
      wordBreak: parseWordBreak(_ident(style('word-break'), 'normal')),
      zIndex: _safe(
          context,
          'z-index',
          () => parseZIndex(_value(style('z-index'), 'auto')),
          () => const ZIndex(order: 0, auto: true)),
    );
  }

  /// Parses a declaration from a map of kebab-case properties (VM/tests).
  factory CssParsedDeclaration.fromMap(Map<String, String> properties,
          [Html2CanvasContext? context]) =>
      CssParsedDeclaration((String p) => properties[p], context);

  CssParsedDeclaration._({
    required this.animationDuration,
    required this.backgroundClip,
    required this.backgroundColor,
    required this.backgroundImage,
    required this.backgroundOrigin,
    required this.backgroundPosition,
    required this.backgroundRepeat,
    required this.backgroundSize,
    required this.borderTopColor,
    required this.borderRightColor,
    required this.borderBottomColor,
    required this.borderLeftColor,
    required this.borderTopLeftRadius,
    required this.borderTopRightRadius,
    required this.borderBottomRightRadius,
    required this.borderBottomLeftRadius,
    required this.borderTopStyle,
    required this.borderRightStyle,
    required this.borderBottomStyle,
    required this.borderLeftStyle,
    required this.borderTopWidth,
    required this.borderRightWidth,
    required this.borderBottomWidth,
    required this.borderLeftWidth,
    required this.boxShadow,
    required this.color,
    required this.direction,
    required this.display,
    required this.float,
    required this.fontFamily,
    required this.fontSize,
    required this.fontStyle,
    required this.fontVariant,
    required this.fontWeight,
    required this.letterSpacing,
    required this.lineBreak,
    required this.lineHeight,
    required this.listStyleImage,
    required this.listStylePosition,
    required this.listStyleType,
    required this.marginTop,
    required this.marginRight,
    required this.marginBottom,
    required this.marginLeft,
    required this.opacity,
    required this.overflowX,
    required this.overflowY,
    required this.overflowWrap,
    required this.paddingTop,
    required this.paddingRight,
    required this.paddingBottom,
    required this.paddingLeft,
    required this.paintOrder,
    required this.position,
    required this.textAlign,
    required this.textDecorationColor,
    required this.textDecorationLine,
    required this.textShadow,
    required this.textTransform,
    required this.transform,
    required this.transformOrigin,
    required this.visibility,
    required this.webkitTextStrokeColor,
    required this.webkitTextStrokeWidth,
    required this.wordBreak,
    required this.zIndex,
  });

  /// Whether the element paints at all.
  bool isVisible() =>
      display > 0 && opacity > 0 && visibility == Visibility.visible;

  /// Whether the background color is transparent.
  bool isTransparent() => colorAlpha(backgroundColor) == 0;

  /// Whether a transform is applied.
  bool isTransformed() => transform != null;

  /// Whether the element is positioned (not `static`).
  bool isPositioned() => position != CssPosition.static;

  /// Positioned with a non-auto z-index.
  bool isPositionedWithZIndex() => isPositioned() && !zIndex.auto;

  /// Whether the element floats.
  bool isFloating() => float != CssFloat.none;

  /// Whether the element is inline-level.
  bool isInlineLevel() =>
      containsFlag(display, Display.inline) ||
      containsFlag(display, Display.inlineBlock) ||
      containsFlag(display, Display.inlineFlex) ||
      containsFlag(display, Display.inlineGrid) ||
      containsFlag(display, Display.inlineListItem) ||
      containsFlag(display, Display.inlineTable);
}

/// Parsed `content`/`quotes` of a pseudo element.
class CssParsedPseudoDeclaration {
  /// `content` tokens (empty for `none`).
  final List<CssValue> content;

  /// `quotes`.
  final List<CssQuote>? quotes;

  /// Parses from [style].
  CssParsedPseudoDeclaration(CssStyleGetter style)
      : content = _parseContent(style('content')),
        quotes = _safeQuotes(style('quotes'));

  static List<CssValue> _parseContent(String? value) {
    try {
      final List<CssValue> tokens = _values(value, 'none');
      if (tokens.isEmpty || isIdentWithValue(tokens.first, 'none')) {
        return <CssValue>[];
      }
      return tokens;
    } catch (_) {
      return <CssValue>[];
    }
  }

  static List<CssQuote>? _safeQuotes(String? value) {
    try {
      return parseQuotes(_values(value, 'none'));
    } catch (_) {
      return null;
    }
  }
}

/// Parsed `counter-increment`/`counter-reset`.
class CssParsedCounterDeclaration {
  /// `counter-increment` (`null` for `none`).
  final List<MapEntry<String, int>>? counterIncrement;

  /// `counter-reset`.
  final List<MapEntry<String, int>> counterReset;

  /// Parses from [style].
  CssParsedCounterDeclaration(CssStyleGetter style)
      : counterIncrement = _tryOrNull<List<MapEntry<String, int>>?>(() =>
            parseCounterIncrement(_values(style('counter-increment'), 'none'))),
        counterReset = _tryOrNull(() =>
                parseCounterReset(_values(style('counter-reset'), 'none'))) ??
            <MapEntry<String, int>>[];

  static T? _tryOrNull<T>(T Function() fn) {
    try {
      return fn();
    } catch (_) {
      return null;
    }
  }
}
