/// CSS value types — port of html2canvas `css/types/*` (color, length,
/// length-percentage, angle, time, image and the gradient functions).
///
/// Colors are packed as unsigned 32-bit `0xRRGGBBAA` integers like upstream;
/// packing/unpacking uses arithmetic (not bit shifts) so results are
/// identical on the VM and with dart2js.
library;

import 'dart:math' as math;

import '../core.dart';
import 'parser.dart';
import 'tokenizer.dart';

// ===========================================================================
// Length / length-percentage
// ===========================================================================

/// A length or percentage token ([DimensionToken] or [NumberValueToken]).
typedef LengthPercentage = NumberValueToken;

/// One or two length-percentages (`[x]` or `[x, y]`).
typedef LengthPercentageTuple = List<LengthPercentage>;

/// Whether [token] is a number or dimension token.
bool isLength(CssValue token) =>
    token.type == TokenType.numberToken ||
    token.type == TokenType.dimensionToken;

/// Whether [token] is a length or a percentage.
bool isLengthPercentage(CssValue token) =>
    token.type == TokenType.percentageToken || isLength(token);

/// Builds a tuple from the first one or two tokens.
LengthPercentageTuple parseLengthPercentageTuple(
        List<LengthPercentage> tokens) =>
    tokens.length > 1
        ? <LengthPercentage>[tokens[0], tokens[1]]
        : <LengthPercentage>[
            tokens.isEmpty ? zeroLength : tokens[0],
          ];

/// `0`.
const NumberValueToken zeroLength =
    NumberValueToken(TokenType.numberToken, 0, flagInteger);

/// `50%`.
const NumberValueToken fiftyPercent =
    NumberValueToken(TokenType.percentageToken, 50, flagInteger);

/// `100%`.
const NumberValueToken hundredPercent =
    NumberValueToken(TokenType.percentageToken, 100, flagInteger);

/// Resolves a tuple against [width]/[height].
List<double> getAbsoluteValueForTuple(
    LengthPercentageTuple tuple, double width, double height) {
  final LengthPercentage x = tuple[0];
  final LengthPercentage y = tuple.length > 1 ? tuple[1] : tuple[0];
  return <double>[getAbsoluteValue(x, width), getAbsoluteValue(y, height)];
}

/// Resolves [token] to pixels; percentages are relative to [parent]. `em`
/// and `rem` use a fixed 16px font size (like upstream).
double getAbsoluteValue(LengthPercentage token, double parent) {
  if (token.type == TokenType.percentageToken) {
    return (token.number / 100) * parent;
  }
  if (token is DimensionToken) {
    switch (token.unit) {
      case 'rem':
      case 'em':
        return 16 * token.number;
      case 'px':
      default:
        return token.number;
    }
  }
  return token.number;
}

// ===========================================================================
// Angle / time
// ===========================================================================

/// Degrees to radians.
double deg(double degrees) => (math.pi * degrees) / 180;

/// Whether [value] is an angle dimension (`deg`, `grad`, `rad`, `turn`).
bool isAngle(CssValue value) =>
    value is DimensionToken &&
    (value.unit == 'deg' ||
        value.unit == 'grad' ||
        value.unit == 'rad' ||
        value.unit == 'turn');

/// Parses an angle to radians.
double parseAngle(CssValue value) {
  if (value is DimensionToken) {
    switch (value.unit) {
      case 'deg':
        return (math.pi * value.number) / 180;
      case 'grad':
        return (math.pi / 200) * value.number;
      case 'rad':
        return value.number;
      case 'turn':
        return math.pi * 2 * value.number;
    }
  }
  throw const FormatException('Unsupported angle type');
}

/// Parses a time value to milliseconds.
double parseTime(CssValue value) {
  if (value is DimensionToken) {
    switch (value.unit.toLowerCase()) {
      case 's':
        return 1000 * value.number;
      case 'ms':
        return value.number;
    }
  }
  throw const FormatException('Unsupported time type');
}

/// A gradient corner (`[x, y]` length-percentages).
typedef GradientCorner = List<LengthPercentage>;

/// Parses a named side/corner (`to bottom right`, `left`...) into either an
/// angle (double, radians) or a [GradientCorner].
Object parseNamedSide(List<CssValue> tokens) {
  final String sideOrCorner = tokens
      .where(isIdentToken)
      .map((CssValue t) => (t as StringValueToken).value)
      .join(' ');
  switch (sideOrCorner) {
    case 'to bottom right':
    case 'to right bottom':
    case 'left top':
    case 'top left':
      return <LengthPercentage>[zeroLength, zeroLength];
    case 'to top':
    case 'bottom':
      return deg(0);
    case 'to bottom left':
    case 'to left bottom':
    case 'right top':
    case 'top right':
      return <LengthPercentage>[zeroLength, hundredPercent];
    case 'to right':
    case 'left':
      return deg(90);
    case 'to top left':
    case 'to left top':
    case 'right bottom':
    case 'bottom right':
      return <LengthPercentage>[hundredPercent, hundredPercent];
    case 'to bottom':
    case 'top':
      return deg(180);
    case 'to top right':
    case 'to right top':
    case 'left bottom':
    case 'bottom left':
      return <LengthPercentage>[hundredPercent, zeroLength];
    case 'to left':
    case 'right':
      return deg(270);
  }
  return 0.0;
}

// ===========================================================================
// Color
// ===========================================================================

/// Packed `0xRRGGBBAA` color.
typedef Color = int;

int _channel(num value) {
  final int v = value.isNaN ? 0 : value.toInt();
  return v & 0xff;
}

/// Packs RGBA components (r/g/b 0..255, [a] 0..1).
Color pack(num r, num g, num b, num a) =>
    _channel(r) * 0x1000000 +
    _channel(g) * 0x10000 +
    _channel(b) * 0x100 +
    _channel((a * 255).round());

/// Red component.
int colorRed(Color color) => (color ~/ 0x1000000) % 256;

/// Green component.
int colorGreen(Color color) => (color ~/ 0x10000) % 256;

/// Blue component.
int colorBlue(Color color) => (color ~/ 0x100) % 256;

/// Alpha component (0..255).
int colorAlpha(Color color) => color % 256;

/// Whether the color is fully transparent.
bool isTransparent(Color color) => colorAlpha(color) == 0;

/// CSS string (`rgb(r,g,b)` or `rgba(r,g,b,a)`).
String asString(Color color) {
  final int alpha = colorAlpha(color);
  final int blue = colorBlue(color);
  final int green = colorGreen(color);
  final int red = colorRed(color);
  return alpha < 255
      ? 'rgba($red,$green,$blue,${_formatAlpha(alpha / 255)})'
      : 'rgb($red,$green,$blue)';
}

String _formatAlpha(double value) {
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value.toString();
}

double _getTokenColorValue(CssValue token, int i) {
  if (token is NumberValueToken && token.type == TokenType.numberToken) {
    return token.number;
  }
  if (token is NumberValueToken && token.type == TokenType.percentageToken) {
    final double max = i == 3 ? 1 : 255;
    return i == 3
        ? (token.number / 100) * max
        : ((token.number / 100) * max).roundToDouble();
  }
  return 0;
}

Color _rgb(List<CssValue> args) {
  final List<CssValue> tokens = args
      .where(nonFunctionArgSeparator)
      .where((CssValue t) =>
          !(t is StringValueToken && t.type == TokenType.delimToken))
      .toList();
  final List<double> values = <double>[
    for (int i = 0; i < tokens.length; i++) _getTokenColorValue(tokens[i], i),
  ];
  if (values.length == 3) return pack(values[0], values[1], values[2], 1);
  if (values.length == 4) {
    return pack(values[0], values[1], values[2], values[3]);
  }
  return 0;
}

double _hue2rgb(double t1, double t2, double hue) {
  if (hue < 0) hue += 1;
  if (hue >= 1) hue -= 1;
  if (hue < 1 / 6) {
    return (t2 - t1) * hue * 6 + t1;
  } else if (hue < 1 / 2) {
    return t2;
  } else if (hue < 2 / 3) {
    return (t2 - t1) * 6 * (2 / 3 - hue) + t1;
  }
  return t1;
}

Color _hsl(List<CssValue> args) {
  final List<CssValue> tokens = args
      .where(nonFunctionArgSeparator)
      .where((CssValue t) =>
          !(t is StringValueToken && t.type == TokenType.delimToken))
      .toList();
  if (tokens.length < 3) return 0;
  final CssValue hue = tokens[0];
  final CssValue saturation = tokens[1];
  final CssValue lightness = tokens[2];
  final CssValue? alpha = tokens.length > 3 ? tokens[3] : null;

  final double h = (hue is NumberValueToken && hue.type == TokenType.numberToken
          ? deg(hue.number)
          : parseAngle(hue)) /
      (math.pi * 2);
  final double s = isLengthPercentage(saturation)
      ? (saturation as NumberValueToken).number / 100
      : 0;
  final double l = isLengthPercentage(lightness)
      ? (lightness as NumberValueToken).number / 100
      : 0;
  final double a = alpha != null && isLengthPercentage(alpha)
      ? getAbsoluteValue(alpha as NumberValueToken, 1)
      : 1;

  if (s == 0) return pack(l * 255, l * 255, l * 255, 1);

  final double t2 = l <= 0.5 ? l * (s + 1) : l + s - l * s;
  final double t1 = l * 2 - t2;
  final double r = _hue2rgb(t1, t2, h + 1 / 3);
  final double g = _hue2rgb(t1, t2, h);
  final double b = _hue2rgb(t1, t2, h - 1 / 3);
  return pack(r * 255, g * 255, b * 255, a);
}

int _hex(String value) => int.parse(value, radix: 16);

/// Parses a color component value (port of the `color` type descriptor).
Color parseColorValue(CssValue value) {
  if (value is CssFunction) {
    switch (value.name) {
      case 'hsl':
      case 'hsla':
        return _hsl(value.values);
      case 'rgb':
      case 'rgba':
        return _rgb(value.values);
    }
    throw FormatException(
        'Attempting to parse an unsupported color function "${value.name}"');
  }

  if (value is HashToken) {
    final String v = value.value;
    if (v.length == 3) {
      return pack(_hex(v[0] + v[0]), _hex(v[1] + v[1]), _hex(v[2] + v[2]), 1);
    }
    if (v.length == 4) {
      return pack(_hex(v[0] + v[0]), _hex(v[1] + v[1]), _hex(v[2] + v[2]),
          _hex(v[3] + v[3]) / 255);
    }
    if (v.length == 6) {
      return pack(_hex(v.substring(0, 2)), _hex(v.substring(2, 4)),
          _hex(v.substring(4, 6)), 1);
    }
    if (v.length == 8) {
      return pack(_hex(v.substring(0, 2)), _hex(v.substring(2, 4)),
          _hex(v.substring(4, 6)), _hex(v.substring(6, 8)) / 255);
    }
  }

  if (isIdentToken(value)) {
    final Color? named =
        colors[(value as StringValueToken).value.toUpperCase()];
    if (named != null) return named;
  }

  return colors['TRANSPARENT']!;
}

/// Parses a CSS color string (`#fff`, `rgb(...)`, `red`...).
Color parseColor(String value) =>
    parseColorValue(Parser.create(value).parseComponentValue());

/// Transparent black.
const Color transparentColor = 0x00000000;

/// Named CSS colors (upper-case keys).
const Map<String, Color> colors = <String, Color>{
  'ALICEBLUE': 0xf0f8ffff,
  'ANTIQUEWHITE': 0xfaebd7ff,
  'AQUA': 0x00ffffff,
  'AQUAMARINE': 0x7fffd4ff,
  'AZURE': 0xf0ffffff,
  'BEIGE': 0xf5f5dcff,
  'BISQUE': 0xffe4c4ff,
  'BLACK': 0x000000ff,
  'BLANCHEDALMOND': 0xffebcdff,
  'BLUE': 0x0000ffff,
  'BLUEVIOLET': 0x8a2be2ff,
  'BROWN': 0xa52a2aff,
  'BURLYWOOD': 0xdeb887ff,
  'CADETBLUE': 0x5f9ea0ff,
  'CHARTREUSE': 0x7fff00ff,
  'CHOCOLATE': 0xd2691eff,
  'CORAL': 0xff7f50ff,
  'CORNFLOWERBLUE': 0x6495edff,
  'CORNSILK': 0xfff8dcff,
  'CRIMSON': 0xdc143cff,
  'CYAN': 0x00ffffff,
  'DARKBLUE': 0x00008bff,
  'DARKCYAN': 0x008b8bff,
  'DARKGOLDENROD': 0xb8860bff,
  'DARKGRAY': 0xa9a9a9ff,
  'DARKGREEN': 0x006400ff,
  'DARKGREY': 0xa9a9a9ff,
  'DARKKHAKI': 0xbdb76bff,
  'DARKMAGENTA': 0x8b008bff,
  'DARKOLIVEGREEN': 0x556b2fff,
  'DARKORANGE': 0xff8c00ff,
  'DARKORCHID': 0x9932ccff,
  'DARKRED': 0x8b0000ff,
  'DARKSALMON': 0xe9967aff,
  'DARKSEAGREEN': 0x8fbc8fff,
  'DARKSLATEBLUE': 0x483d8bff,
  'DARKSLATEGRAY': 0x2f4f4fff,
  'DARKSLATEGREY': 0x2f4f4fff,
  'DARKTURQUOISE': 0x00ced1ff,
  'DARKVIOLET': 0x9400d3ff,
  'DEEPPINK': 0xff1493ff,
  'DEEPSKYBLUE': 0x00bfffff,
  'DIMGRAY': 0x696969ff,
  'DIMGREY': 0x696969ff,
  'DODGERBLUE': 0x1e90ffff,
  'FIREBRICK': 0xb22222ff,
  'FLORALWHITE': 0xfffaf0ff,
  'FORESTGREEN': 0x228b22ff,
  'FUCHSIA': 0xff00ffff,
  'GAINSBORO': 0xdcdcdcff,
  'GHOSTWHITE': 0xf8f8ffff,
  'GOLD': 0xffd700ff,
  'GOLDENROD': 0xdaa520ff,
  'GRAY': 0x808080ff,
  'GREEN': 0x008000ff,
  'GREENYELLOW': 0xadff2fff,
  'GREY': 0x808080ff,
  'HONEYDEW': 0xf0fff0ff,
  'HOTPINK': 0xff69b4ff,
  'INDIANRED': 0xcd5c5cff,
  'INDIGO': 0x4b0082ff,
  'IVORY': 0xfffff0ff,
  'KHAKI': 0xf0e68cff,
  'LAVENDER': 0xe6e6faff,
  'LAVENDERBLUSH': 0xfff0f5ff,
  'LAWNGREEN': 0x7cfc00ff,
  'LEMONCHIFFON': 0xfffacdff,
  'LIGHTBLUE': 0xadd8e6ff,
  'LIGHTCORAL': 0xf08080ff,
  'LIGHTCYAN': 0xe0ffffff,
  'LIGHTGOLDENRODYELLOW': 0xfafad2ff,
  'LIGHTGRAY': 0xd3d3d3ff,
  'LIGHTGREEN': 0x90ee90ff,
  'LIGHTGREY': 0xd3d3d3ff,
  'LIGHTPINK': 0xffb6c1ff,
  'LIGHTSALMON': 0xffa07aff,
  'LIGHTSEAGREEN': 0x20b2aaff,
  'LIGHTSKYBLUE': 0x87cefaff,
  'LIGHTSLATEGRAY': 0x778899ff,
  'LIGHTSLATEGREY': 0x778899ff,
  'LIGHTSTEELBLUE': 0xb0c4deff,
  'LIGHTYELLOW': 0xffffe0ff,
  'LIME': 0x00ff00ff,
  'LIMEGREEN': 0x32cd32ff,
  'LINEN': 0xfaf0e6ff,
  'MAGENTA': 0xff00ffff,
  'MAROON': 0x800000ff,
  'MEDIUMAQUAMARINE': 0x66cdaaff,
  'MEDIUMBLUE': 0x0000cdff,
  'MEDIUMORCHID': 0xba55d3ff,
  'MEDIUMPURPLE': 0x9370dbff,
  'MEDIUMSEAGREEN': 0x3cb371ff,
  'MEDIUMSLATEBLUE': 0x7b68eeff,
  'MEDIUMSPRINGGREEN': 0x00fa9aff,
  'MEDIUMTURQUOISE': 0x48d1ccff,
  'MEDIUMVIOLETRED': 0xc71585ff,
  'MIDNIGHTBLUE': 0x191970ff,
  'MINTCREAM': 0xf5fffaff,
  'MISTYROSE': 0xffe4e1ff,
  'MOCCASIN': 0xffe4b5ff,
  'NAVAJOWHITE': 0xffdeadff,
  'NAVY': 0x000080ff,
  'OLDLACE': 0xfdf5e6ff,
  'OLIVE': 0x808000ff,
  'OLIVEDRAB': 0x6b8e23ff,
  'ORANGE': 0xffa500ff,
  'ORANGERED': 0xff4500ff,
  'ORCHID': 0xda70d6ff,
  'PALEGOLDENROD': 0xeee8aaff,
  'PALEGREEN': 0x98fb98ff,
  'PALETURQUOISE': 0xafeeeeff,
  'PALEVIOLETRED': 0xdb7093ff,
  'PAPAYAWHIP': 0xffefd5ff,
  'PEACHPUFF': 0xffdab9ff,
  'PERU': 0xcd853fff,
  'PINK': 0xffc0cbff,
  'PLUM': 0xdda0ddff,
  'POWDERBLUE': 0xb0e0e6ff,
  'PURPLE': 0x800080ff,
  'REBECCAPURPLE': 0x663399ff,
  'RED': 0xff0000ff,
  'ROSYBROWN': 0xbc8f8fff,
  'ROYALBLUE': 0x4169e1ff,
  'SADDLEBROWN': 0x8b4513ff,
  'SALMON': 0xfa8072ff,
  'SANDYBROWN': 0xf4a460ff,
  'SEAGREEN': 0x2e8b57ff,
  'SEASHELL': 0xfff5eeff,
  'SIENNA': 0xa0522dff,
  'SILVER': 0xc0c0c0ff,
  'SKYBLUE': 0x87ceebff,
  'SLATEBLUE': 0x6a5acdff,
  'SLATEGRAY': 0x708090ff,
  'SLATEGREY': 0x708090ff,
  'SNOW': 0xfffafaff,
  'SPRINGGREEN': 0x00ff7fff,
  'STEELBLUE': 0x4682b4ff,
  'TAN': 0xd2b48cff,
  'TEAL': 0x008080ff,
  'THISTLE': 0xd8bfd8ff,
  'TOMATO': 0xff6347ff,
  'TRANSPARENT': 0x00000000,
  'TURQUOISE': 0x40e0d0ff,
  'VIOLET': 0xee82eeff,
  'WHEAT': 0xf5deb3ff,
  'WHITE': 0xffffffff,
  'WHITESMOKE': 0xf5f5f5ff,
  'YELLOW': 0xffff00ff,
  'YELLOWGREEN': 0x9acd32ff,
};

// ===========================================================================
// Images and gradients
// ===========================================================================

/// Kind of a CSS image.
enum CssImageType {
  /// `url(...)`.
  url,

  /// `linear-gradient(...)` (and prefixed variants).
  linearGradient,

  /// `radial-gradient(...)` (and prefixed variants).
  radialGradient,
}

/// Base class of CSS images.
abstract class CssImage {
  /// Image kind.
  final CssImageType type;

  /// Creates an image.
  const CssImage(this.type);
}

/// `url(...)` image.
class CssUrlImage extends CssImage {
  /// Image URL.
  final String url;

  /// Creates a URL image.
  const CssUrlImage(this.url) : super(CssImageType.url);
}

/// Gradient color stop before resolution.
class UnprocessedGradientColorStop {
  /// Stop color.
  final Color color;

  /// Stop position, or `null` when omitted.
  LengthPercentage? stop;

  /// Creates a stop.
  UnprocessedGradientColorStop(this.color, this.stop);
}

/// Resolved gradient color stop (0..1).
class GradientColorStop {
  /// Stop color.
  final Color color;

  /// Stop position (0..1).
  final double stop;

  /// Creates a resolved stop.
  const GradientColorStop(this.color, this.stop);
}

/// Base class of gradient images.
abstract class CssGradientImage extends CssImage {
  /// Color stops.
  final List<UnprocessedGradientColorStop> stops;

  /// Creates a gradient image.
  const CssGradientImage(super.type, this.stops);
}

/// Linear gradient. [angle] is either a `double` (radians) or a
/// [GradientCorner].
class CssLinearGradientImage extends CssGradientImage {
  /// Angle in radians or corner.
  final Object angle;

  /// Creates a linear gradient.
  const CssLinearGradientImage(
      this.angle, List<UnprocessedGradientColorStop> stops)
      : super(CssImageType.linearGradient, stops);
}

/// Radial gradient shapes.
enum CssRadialShape {
  /// `circle`.
  circle,

  /// `ellipse`.
  ellipse,
}

/// Radial gradient extent keywords.
enum CssRadialExtent {
  /// `closest-side`.
  closestSide,

  /// `farthest-side`.
  farthestSide,

  /// `closest-corner`.
  closestCorner,

  /// `farthest-corner`.
  farthestCorner,
}

/// Radial gradient.
class CssRadialGradientImage extends CssGradientImage {
  /// Shape.
  final CssRadialShape shape;

  /// Extent keyword, or `null` when [sizeLengths] is used.
  final CssRadialExtent? extent;

  /// Explicit size (`[rx]` or `[rx, ry]`) when not a keyword.
  final List<LengthPercentage>? sizeLengths;

  /// Center position.
  final List<LengthPercentage> position;

  /// Creates a radial gradient.
  const CssRadialGradientImage({
    required this.shape,
    required this.extent,
    required this.sizeLengths,
    required this.position,
    required List<UnprocessedGradientColorStop> stops,
  }) : super(CssImageType.radialGradient, stops);
}

/// Parses a gradient color stop.
UnprocessedGradientColorStop parseColorStop(List<CssValue> args) {
  final Color color = parseColorValue(args[0]);
  final CssValue? stop = args.length > 1 ? args[1] : null;
  return stop != null && isLengthPercentage(stop)
      ? UnprocessedGradientColorStop(color, stop as LengthPercentage)
      : UnprocessedGradientColorStop(color, null);
}

/// Resolves color stops along a gradient line of [lineLength] pixels.
List<GradientColorStop> processColorStops(
    List<UnprocessedGradientColorStop> stops, double lineLength) {
  if (stops.isEmpty) return const <GradientColorStop>[];
  final UnprocessedGradientColorStop first = stops.first;
  final UnprocessedGradientColorStop last = stops.last;
  first.stop ??= zeroLength;
  last.stop ??= hundredPercent;

  final List<double?> processStops = <double?>[];
  double previous = 0;
  for (final UnprocessedGradientColorStop entry in stops) {
    final LengthPercentage? stop = entry.stop;
    if (stop != null) {
      final double absoluteValue = getAbsoluteValue(stop, lineLength);
      processStops.add(absoluteValue > previous ? absoluteValue : previous);
      previous = absoluteValue;
    } else {
      processStops.add(null);
    }
  }

  int? gapBegin;
  for (int i = 0; i < processStops.length; i++) {
    final double? stop = processStops[i];
    if (stop == null) {
      gapBegin ??= i;
    } else if (gapBegin != null) {
      final int gapLength = i - gapBegin;
      final double beforeGap = processStops[gapBegin - 1]!;
      final double gapValue = (stop - beforeGap) / (gapLength + 1);
      for (int g = 1; g <= gapLength; g++) {
        processStops[gapBegin + g - 1] = gapValue * g;
      }
      gapBegin = null;
    }
  }

  return <GradientColorStop>[
    for (int i = 0; i < stops.length; i++)
      GradientColorStop(
        stops[i].color,
        lineLength == 0
            ? 0
            : math
                .max(math.min(1, processStops[i]! / lineLength), 0)
                .toDouble(),
      ),
  ];
}

double _getAngleFromCorner(GradientCorner corner, double width, double height) {
  final double centerX = width / 2;
  final double centerY = height / 2;
  final double x = getAbsoluteValue(corner[0], width) - centerX;
  final double y = centerY - getAbsoluteValue(corner[1], height);
  return (math.atan2(y, x) + math.pi * 2) % (math.pi * 2);
}

/// Computes `[lineLength, x0, x1, y0, y1]` of a linear gradient.
List<double> calculateGradientDirection(
    Object angle, double width, double height) {
  final double radian = angle is num
      ? angle.toDouble()
      : _getAngleFromCorner(angle as GradientCorner, width, height);
  final double lineLength =
      (width * math.sin(radian)).abs() + (height * math.cos(radian)).abs();
  final double halfWidth = width / 2;
  final double halfHeight = height / 2;
  final double halfLineLength = lineLength / 2;
  final double yDiff = math.sin(radian - math.pi / 2) * halfLineLength;
  final double xDiff = math.cos(radian - math.pi / 2) * halfLineLength;
  return <double>[
    lineLength,
    halfWidth - xDiff,
    halfWidth + xDiff,
    halfHeight - yDiff,
    halfHeight + yDiff,
  ];
}

double _distance(double a, double b) => math.sqrt(a * a + b * b);

List<double> _findCorner(
    double width, double height, double x, double y, bool closest) {
  final List<List<double>> corners = <List<double>>[
    <double>[0, 0],
    <double>[0, height],
    <double>[width, 0],
    <double>[width, height],
  ];
  double optimumDistance = closest ? double.infinity : double.negativeInfinity;
  List<double> optimumCorner = corners.first;
  for (final List<double> corner in corners) {
    final double d = _distance(x - corner[0], y - corner[1]);
    if (closest ? d < optimumDistance : d > optimumDistance) {
      optimumCorner = corner;
      optimumDistance = d;
    }
  }
  return optimumCorner;
}

/// Computes `[rx, ry]` of a radial gradient centered at ([x], [y]).
List<double> calculateRadius(CssRadialGradientImage gradient, double x,
    double y, double width, double height) {
  double rx = 0;
  double ry = 0;
  switch (gradient.extent) {
    case CssRadialExtent.closestSide:
      if (gradient.shape == CssRadialShape.circle) {
        rx = ry = <double>[
          x.abs(),
          (x - width).abs(),
          y.abs(),
          (y - height).abs()
        ].reduce(math.min);
      } else {
        rx = math.min(x.abs(), (x - width).abs());
        ry = math.min(y.abs(), (y - height).abs());
      }
      break;
    case CssRadialExtent.closestCorner:
      if (gradient.shape == CssRadialShape.circle) {
        rx = ry = <double>[
          _distance(x, y),
          _distance(x, y - height),
          _distance(x - width, y),
          _distance(x - width, y - height),
        ].reduce(math.min);
      } else {
        final double c = math.min(y.abs(), (y - height).abs()) /
            math.min(x.abs(), (x - width).abs());
        final List<double> corner = _findCorner(width, height, x, y, true);
        rx = _distance(corner[0] - x, (corner[1] - y) / c);
        ry = c * rx;
      }
      break;
    case CssRadialExtent.farthestSide:
      if (gradient.shape == CssRadialShape.circle) {
        rx = ry = <double>[
          x.abs(),
          (x - width).abs(),
          y.abs(),
          (y - height).abs()
        ].reduce(math.max);
      } else {
        rx = math.max(x.abs(), (x - width).abs());
        ry = math.max(y.abs(), (y - height).abs());
      }
      break;
    case CssRadialExtent.farthestCorner:
      if (gradient.shape == CssRadialShape.circle) {
        rx = ry = <double>[
          _distance(x, y),
          _distance(x, y - height),
          _distance(x - width, y),
          _distance(x - width, y - height),
        ].reduce(math.max);
      } else {
        final double c = math.max(y.abs(), (y - height).abs()) /
            math.max(x.abs(), (x - width).abs());
        final List<double> corner = _findCorner(width, height, x, y, false);
        rx = _distance(corner[0] - x, (corner[1] - y) / c);
        ry = c * rx;
      }
      break;
    case null:
      break;
  }

  final List<LengthPercentage>? size = gradient.sizeLengths;
  if (size != null && size.isNotEmpty) {
    rx = getAbsoluteValue(size[0], width);
    ry = size.length == 2 ? getAbsoluteValue(size[1], height) : rx;
  }
  return <double>[rx, ry];
}

CssLinearGradientImage _linearGradient(List<CssValue> tokens) {
  Object angle = deg(180);
  final List<UnprocessedGradientColorStop> stops =
      <UnprocessedGradientColorStop>[];
  final List<List<CssValue>> args = parseFunctionArgs(tokens);
  for (int i = 0; i < args.length; i++) {
    final List<CssValue> arg = args[i];
    if (i == 0) {
      final CssValue firstToken = arg[0];
      if (isIdentWithValue(firstToken, 'to')) {
        angle = parseNamedSide(arg);
        continue;
      } else if (isAngle(firstToken)) {
        angle = parseAngle(firstToken);
        continue;
      }
    }
    stops.add(parseColorStop(arg));
  }
  return CssLinearGradientImage(angle, stops);
}

CssLinearGradientImage _prefixLinearGradient(List<CssValue> tokens) {
  Object angle = deg(180);
  final List<UnprocessedGradientColorStop> stops =
      <UnprocessedGradientColorStop>[];
  final List<List<CssValue>> args = parseFunctionArgs(tokens);
  for (int i = 0; i < args.length; i++) {
    final List<CssValue> arg = args[i];
    if (i == 0) {
      final CssValue firstToken = arg[0];
      if (isIdentToken(firstToken) &&
          <String>['top', 'left', 'right', 'bottom']
              .contains((firstToken as StringValueToken).value)) {
        angle = parseNamedSide(arg);
        continue;
      } else if (isAngle(firstToken)) {
        angle = (parseAngle(firstToken) + deg(270)) % deg(360);
        continue;
      }
    }
    stops.add(parseColorStop(arg));
  }
  return CssLinearGradientImage(angle, stops);
}

CssRadialGradientImage _radialGradient(List<CssValue> tokens,
    {required bool prefixed}) {
  CssRadialShape shape = CssRadialShape.circle;
  CssRadialExtent? extent = CssRadialExtent.farthestCorner;
  List<LengthPercentage>? sizeLengths;
  final List<UnprocessedGradientColorStop> stops =
      <UnprocessedGradientColorStop>[];
  final List<LengthPercentage> position = <LengthPercentage>[];

  bool applyShapeOrSize(CssValue token) {
    if (isIdentToken(token)) {
      switch ((token as StringValueToken).value) {
        case 'circle':
          shape = CssRadialShape.circle;
          return true;
        case 'ellipse':
          shape = CssRadialShape.ellipse;
          return true;
        case 'closest-side':
          extent = CssRadialExtent.closestSide;
          return true;
        case 'farthest-side':
          extent = CssRadialExtent.farthestSide;
          return true;
        case 'closest-corner':
          extent = CssRadialExtent.closestCorner;
          return true;
        case 'farthest-corner':
          extent = CssRadialExtent.farthestCorner;
          return true;
        case 'cover':
          extent = prefixed
              ? CssRadialExtent.farthestCorner
              : CssRadialExtent.farthestSide;
          return true;
        case 'contain':
          extent = prefixed
              ? CssRadialExtent.closestSide
              : CssRadialExtent.closestCorner;
          return true;
      }
    } else if (isLength(token) || isLengthPercentage(token)) {
      sizeLengths ??= <LengthPercentage>[];
      extent = null;
      sizeLengths!.add(token as LengthPercentage);
      return true;
    }
    return false;
  }

  bool applyPosition(CssValue token) {
    if (isIdentToken(token)) {
      switch ((token as StringValueToken).value) {
        case 'center':
          position.add(fiftyPercent);
          return true;
        case 'top':
        case 'left':
          position.add(zeroLength);
          return true;
        case 'right':
        case 'bottom':
          position.add(hundredPercent);
          return true;
      }
    } else if (isLengthPercentage(token) || isLength(token)) {
      position.add(token as LengthPercentage);
      return true;
    }
    return false;
  }

  final List<List<CssValue>> args = parseFunctionArgs(tokens);
  for (int i = 0; i < args.length; i++) {
    final List<CssValue> arg = args[i];
    bool isColorStop = true;
    if (!prefixed && i == 0) {
      bool isAtPosition = false;
      for (final CssValue token in arg) {
        if (isAtPosition) {
          applyPosition(token);
        } else if (isIdentWithValue(token, 'at')) {
          isAtPosition = true;
          isColorStop = false;
        } else if (applyShapeOrSize(token)) {
          isColorStop = false;
        }
      }
    } else if (prefixed && i == 0) {
      for (final CssValue token in arg) {
        if (applyPosition(token)) isColorStop = false;
      }
    } else if (prefixed && i == 1) {
      for (final CssValue token in arg) {
        if (applyShapeOrSize(token)) isColorStop = false;
      }
    }
    if (isColorStop) stops.add(parseColorStop(arg));
  }

  return CssRadialGradientImage(
    shape: shape,
    extent: extent,
    sizeLengths: sizeLengths,
    position: position,
    stops: stops,
  );
}

CssImage _webkitGradient(List<CssValue> tokens) {
  final double angle = deg(180);
  final List<UnprocessedGradientColorStop> stops =
      <UnprocessedGradientColorStop>[];
  CssImageType type = CssImageType.linearGradient;
  final List<List<CssValue>> args = parseFunctionArgs(tokens);
  for (int i = 0; i < args.length; i++) {
    final CssValue firstToken = args[i][0];
    if (i == 0) {
      if (isIdentWithValue(firstToken, 'linear')) {
        type = CssImageType.linearGradient;
        continue;
      } else if (isIdentWithValue(firstToken, 'radial')) {
        type = CssImageType.radialGradient;
        continue;
      }
    }
    if (firstToken is CssFunction) {
      if (firstToken.name == 'from') {
        stops.add(UnprocessedGradientColorStop(
            parseColorValue(firstToken.values[0]), zeroLength));
      } else if (firstToken.name == 'to') {
        stops.add(UnprocessedGradientColorStop(
            parseColorValue(firstToken.values[0]), hundredPercent));
      } else if (firstToken.name == 'color-stop') {
        final List<CssValue> values =
            firstToken.values.where(nonFunctionArgSeparator).toList();
        if (values.length == 2) {
          final Color color = parseColorValue(values[1]);
          final CssValue stop = values[0];
          if (isNumberToken(stop)) {
            final NumberValueToken n = stop as NumberValueToken;
            stops.add(UnprocessedGradientColorStop(
                color,
                NumberValueToken(
                    TokenType.percentageToken, n.number * 100, n.flags)));
          }
        }
      }
    }
  }
  return type == CssImageType.linearGradient
      ? CssLinearGradientImage((angle + deg(180)) % deg(360), stops)
      : CssRadialGradientImage(
          shape: CssRadialShape.circle,
          extent: CssRadialExtent.farthestCorner,
          sizeLengths: null,
          position: const <LengthPercentage>[],
          stops: stops,
        );
}

const Set<String> _supportedImageFunctions = <String>{
  'linear-gradient',
  '-moz-linear-gradient',
  '-ms-linear-gradient',
  '-o-linear-gradient',
  '-webkit-linear-gradient',
  'radial-gradient',
  '-moz-radial-gradient',
  '-ms-radial-gradient',
  '-o-radial-gradient',
  '-webkit-radial-gradient',
  '-webkit-gradient',
};

/// Whether [value] is an image this port can parse.
bool isSupportedImage(CssValue value) =>
    !isIdentWithValue(value, 'none') &&
    (value is! CssFunction || _supportedImageFunctions.contains(value.name));

/// Parses an image value (port of the `image` type descriptor). URLs are
/// registered in [context]'s cache for preloading.
CssImage parseImage(CssValue value, [Html2CanvasContext? context]) {
  if (value is StringValueToken && value.type == TokenType.urlToken) {
    context?.cache.addImage(value.value);
    return CssUrlImage(value.value);
  }
  if (value is CssFunction) {
    switch (value.name) {
      case 'linear-gradient':
        return _linearGradient(value.values);
      case '-moz-linear-gradient':
      case '-ms-linear-gradient':
      case '-o-linear-gradient':
      case '-webkit-linear-gradient':
        return _prefixLinearGradient(value.values);
      case 'radial-gradient':
        return _radialGradient(value.values, prefixed: false);
      case '-moz-radial-gradient':
      case '-ms-radial-gradient':
      case '-o-radial-gradient':
      case '-webkit-radial-gradient':
        return _radialGradient(value.values, prefixed: true);
      case '-webkit-gradient':
        return _webkitGradient(value.values);
    }
    throw FormatException(
        'Attempting to parse an unsupported image function "${value.name}"');
  }
  throw FormatException('Unsupported image type ${value.type}');
}
