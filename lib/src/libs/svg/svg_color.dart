/// SVG/CSS color parsing.
///
/// Handles `#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa`, `rgb()`/`rgba()` with
/// integer, decimal or percentage channels (comma or space syntax, optional
/// `/ alpha`), `hsl()`/`hsla()`, `transparent` and the CSS named colors
/// (delegated to [RGBColor]).
library;

import 'dart:math' as math;

import '../../rgb_color.dart';

/// An sRGB color with alpha.
class SvgColor {
  /// Red channel (0–255).
  final int r;

  /// Green channel (0–255).
  final int g;

  /// Blue channel (0–255).
  final int b;

  /// Alpha (0–1).
  final double a;

  /// Creates a color.
  const SvgColor(this.r, this.g, this.b, [this.a = 1]);

  /// Opaque black.
  static const SvgColor black = SvgColor(0, 0, 0);

  /// Parses [input]; returns `null` for unrecognized values (including
  /// `none` and `currentColor`, which are resolved by the caller).
  static SvgColor? parse(String? input) {
    if (input == null) return null;
    final String s = input.trim().toLowerCase();
    if (s.isEmpty || s == 'none' || s == 'currentcolor') return null;
    if (s == 'transparent') return const SvgColor(0, 0, 0, 0);
    if (s.startsWith('#')) return _parseHex(s.substring(1));
    final RegExpMatch? fn = RegExp(r'^(rgba?|hsla?)\s*\((.*)\)$').firstMatch(s);
    if (fn != null) {
      final String name = fn.group(1)!;
      final List<String> parts = fn
          .group(2)!
          .replaceAll('/', ' / ')
          .split(RegExp(r'[\s,]+'))
          .where((String p) => p.isNotEmpty)
          .toList();
      String? alphaPart;
      final int slash = parts.indexOf('/');
      if (slash >= 0) {
        alphaPart = slash + 1 < parts.length ? parts[slash + 1] : null;
        parts.removeRange(slash, parts.length);
      } else if (parts.length == 4) {
        alphaPart = parts.removeLast();
      }
      if (parts.length != 3) return null;
      final double alpha =
          alphaPart == null ? 1 : (_parseAlpha(alphaPart) ?? 1);
      if (name.startsWith('rgb')) {
        final List<int?> channels = parts.map(_parseChannel).toList();
        if (channels.contains(null)) return null;
        return SvgColor(channels[0]!, channels[1]!, channels[2]!, alpha);
      }
      final double? h = double.tryParse(parts[0].replaceAll('deg', ''));
      final double? sat = _parsePercent(parts[1]);
      final double? light = _parsePercent(parts[2]);
      if (h == null || sat == null || light == null) return null;
      return _fromHsl(h, sat, light, alpha);
    }
    final RGBColor named = RGBColor(s);
    if (named.ok) return SvgColor(named.r, named.g, named.b, named.a);
    return null;
  }

  static SvgColor? _parseHex(String hex) {
    if (!RegExp(r'^[0-9a-f]+$').hasMatch(hex)) return null;
    int nibble(int i) => int.parse(hex[i] * 2, radix: 16);
    int byte(int i) => int.parse(hex.substring(i, i + 2), radix: 16);
    switch (hex.length) {
      case 3:
        return SvgColor(nibble(0), nibble(1), nibble(2));
      case 4:
        return SvgColor(nibble(0), nibble(1), nibble(2), nibble(3) / 255);
      case 6:
        return SvgColor(byte(0), byte(2), byte(4));
      case 8:
        return SvgColor(byte(0), byte(2), byte(4), byte(6) / 255);
    }
    return null;
  }

  static int? _parseChannel(String part) {
    if (part.endsWith('%')) {
      final double? p = double.tryParse(part.substring(0, part.length - 1));
      if (p == null) return null;
      return (p * 255 / 100).round().clamp(0, 255);
    }
    final double? v = double.tryParse(part);
    if (v == null) return null;
    return v.round().clamp(0, 255);
  }

  static double? _parsePercent(String part) {
    final double? v = double.tryParse(part.replaceAll('%', ''));
    if (v == null) return null;
    return (v / 100).clamp(0.0, 1.0);
  }

  static double? _parseAlpha(String part) {
    if (part.endsWith('%')) return _parsePercent(part);
    final double? v = double.tryParse(part);
    return v?.clamp(0.0, 1.0);
  }

  static SvgColor _fromHsl(double h, double s, double l, double alpha) {
    final double hue = ((h % 360) + 360) % 360 / 360;
    double channel(double t) {
      double tt = t;
      if (tt < 0) tt += 1;
      if (tt > 1) tt -= 1;
      final double q = l < 0.5 ? l * (1 + s) : l + s - l * s;
      final double p = 2 * l - q;
      if (tt < 1 / 6) return p + (q - p) * 6 * tt;
      if (tt < 1 / 2) return q;
      if (tt < 2 / 3) return p + (q - p) * (2 / 3 - tt) * 6;
      return p;
    }

    int to255(double v) => math.max(0, math.min(255, (v * 255).round()));
    if (s == 0) {
      final int gray = to255(l);
      return SvgColor(gray, gray, gray, alpha);
    }
    return SvgColor(to255(channel(hue + 1 / 3)), to255(channel(hue)),
        to255(channel(hue - 1 / 3)), alpha);
  }

  /// Returns a copy with alpha multiplied by [factor].
  SvgColor withAlphaFactor(double factor) => SvgColor(r, g, b, a * factor);

  @override
  bool operator ==(Object other) =>
      other is SvgColor &&
      other.r == r &&
      other.g == g &&
      other.b == b &&
      (other.a - a).abs() < 1e-9;

  @override
  int get hashCode => Object.hash(r, g, b, a);

  @override
  String toString() => 'SvgColor($r, $g, $b, $a)';
}
