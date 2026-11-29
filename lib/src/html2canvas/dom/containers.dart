/// Element/text containers — port of html2canvas `dom/element-container.ts`,
/// `dom/text-container.ts`, `dom/elements/*`, `dom/replaced-elements/*` and
/// the platform-independent part of `css/layout/text.ts`.
///
/// Containers are plain data built by the DOM parser (web) or by hand
/// (VM tests), so the renderer itself is platform independent.
library;

import '../core.dart';
import '../css/declaration.dart';
import '../css/tokenizer.dart';
import '../css/types.dart';

/// Container flags.
abstract final class ContainerFlags {
  /// Creates a (pseudo) stacking context.
  static const int createsStackingContext = 1 << 1;

  /// Creates a real stacking context.
  static const int createsRealStackingContext = 1 << 2;

  /// `OL`, `UL` or `MENU`.
  static const int isListOwner = 1 << 3;

  /// Debug render flag (unused).
  static const int debugRender = 1 << 4;
}

/// A fragment of text with its client rect.
class TextBounds {
  /// Text of the fragment.
  final String text;

  /// Client bounds.
  final Bounds bounds;

  /// Creates text bounds.
  const TextBounds(this.text, this.bounds);
}

/// A text node.
class TextContainer {
  /// Transformed text.
  final String text;

  /// Painted fragments.
  final List<TextBounds> textBounds;

  /// Creates a text container.
  TextContainer(this.text, this.textBounds);
}

/// A rendered element.
class ElementContainer {
  /// Parsed computed style.
  final CssParsedDeclaration styles;

  /// Child text nodes.
  final List<TextContainer> textNodes = <TextContainer>[];

  /// Child elements.
  final List<ElementContainer> elements = <ElementContainer>[];

  /// Border box bounds.
  Bounds bounds;

  /// [ContainerFlags] bits.
  int flags = 0;

  /// Tag name (upper case), informative.
  final String tagName;

  /// Creates an element container.
  ElementContainer(this.styles, this.bounds, {this.tagName = 'DIV'});
}

/// Base for replaced elements with intrinsic size (img, canvas, svg).
abstract class ReplacedElementContainer extends ElementContainer {
  /// Intrinsic width.
  final double intrinsicWidth;

  /// Intrinsic height.
  final double intrinsicHeight;

  /// Creates a replaced element.
  ReplacedElementContainer(super.styles, super.bounds,
      {required this.intrinsicWidth,
      required this.intrinsicHeight,
      super.tagName});
}

/// `<img>`.
class ImageElementContainer extends ReplacedElementContainer {
  /// Image source URL.
  final String src;

  /// Creates an image container.
  ImageElementContainer(super.styles, super.bounds,
      {required this.src,
      required super.intrinsicWidth,
      required super.intrinsicHeight})
      : super(tagName: 'IMG');
}

/// `<canvas>`.
class CanvasElementContainer extends ReplacedElementContainer {
  /// Platform canvas object passed to `drawImage`.
  final Object canvas;

  /// Creates a canvas container.
  CanvasElementContainer(super.styles, super.bounds,
      {required this.canvas,
      required super.intrinsicWidth,
      required super.intrinsicHeight})
      : super(tagName: 'CANVAS');
}

/// `<svg>` rendered as an image (`data:image/svg+xml,...`).
class SvgElementContainer extends ReplacedElementContainer {
  /// SVG data URL.
  final String svg;

  /// Creates an SVG container.
  SvgElementContainer(super.styles, super.bounds,
      {required this.svg,
      required super.intrinsicWidth,
      required super.intrinsicHeight})
      : super(tagName: 'svg');
}

/// `<li>`.
class LiElementContainer extends ElementContainer {
  /// `value` attribute (0 when unset).
  final int value;

  /// Creates an LI container.
  LiElementContainer(super.styles, super.bounds, {this.value = 0})
      : super(tagName: 'LI');
}

/// `<ol>`.
class OlElementContainer extends ElementContainer {
  /// `start` attribute.
  final int start;

  /// `reversed` attribute.
  final bool reversed;

  /// Creates an OL container.
  OlElementContainer(super.styles, super.bounds,
      {this.start = 1, this.reversed = false})
      : super(tagName: 'OL');
}

/// `<select>` (renders the selected option text).
class SelectElementContainer extends ElementContainer {
  /// Selected option text.
  final String value;

  /// Creates a select container.
  SelectElementContainer(super.styles, super.bounds, {required this.value})
      : super(tagName: 'SELECT');
}

/// `<textarea>`.
class TextareaElementContainer extends ElementContainer {
  /// Current value.
  final String value;

  /// Creates a textarea container.
  TextareaElementContainer(super.styles, super.bounds, {required this.value})
      : super(tagName: 'TEXTAREA');
}

/// Input type `checkbox`.
const String inputCheckbox = 'checkbox';

/// Input type `radio`.
const String inputRadio = 'radio';

/// Input type `password`.
const String inputPassword = 'password';

/// Color of checkbox/radio marks.
const Color inputColor = 0x2a2a2aff;

const List<LengthPercentage> _checkboxBorderRadius = <LengthPercentage>[
  DimensionToken(3, 0, 'px'),
];

const List<LengthPercentage> _radioBorderRadius = <LengthPercentage>[
  NumberValueToken(TokenType.percentageToken, 50, 0),
];

Bounds _reformatInputBounds(Bounds bounds) {
  if (bounds.width > bounds.height) {
    return Bounds(bounds.left + (bounds.width - bounds.height) / 2, bounds.top,
        bounds.height, bounds.height);
  } else if (bounds.width < bounds.height) {
    return Bounds(bounds.left, bounds.top + (bounds.height - bounds.width) / 2,
        bounds.width, bounds.width);
  }
  return bounds;
}

/// Display value of an input: bullets for passwords, placeholder when empty.
String inputDisplayValue(
    {required String type, required String value, String? placeholder}) {
  final String shown = type == inputPassword
      ? List<String>.filled(value.length, '•').join()
      : value;
  return shown.isEmpty ? (placeholder ?? '') : shown;
}

/// `<input>`.
class InputElementContainer extends ElementContainer {
  /// Lower-case input type.
  final String type;

  /// Checked state (checkbox/radio).
  final bool checked;

  /// Display value.
  final String value;

  /// Creates an input container; checkbox/radio get the upstream default
  /// look (grey box, 1px border, square bounds).
  InputElementContainer(super.styles, super.bounds,
      {required String type, this.checked = false, required this.value})
      : type = type.toLowerCase(),
        super(tagName: 'INPUT') {
    if (this.type == inputCheckbox || this.type == inputRadio) {
      styles.backgroundColor = 0xdededeff;
      styles.borderTopColor = styles.borderRightColor =
          styles.borderBottomColor = styles.borderLeftColor = 0xa5a5a5ff;
      styles.borderTopWidth = styles.borderRightWidth =
          styles.borderBottomWidth = styles.borderLeftWidth = 1;
      styles.borderTopStyle = styles.borderRightStyle =
          styles.borderBottomStyle = styles.borderLeftStyle = BorderStyle.solid;
      styles.backgroundClip = <BackgroundBox>[BackgroundBox.borderBox];
      styles.backgroundOrigin = <BackgroundBox>[BackgroundBox.borderBox];
      bounds = _reformatInputBounds(bounds);
    }
    switch (this.type) {
      case inputCheckbox:
        styles.borderTopRightRadius = styles.borderTopLeftRadius =
            styles.borderBottomRightRadius =
                styles.borderBottomLeftRadius = _checkboxBorderRadius;
        break;
      case inputRadio:
        styles.borderTopRightRadius = styles.borderTopLeftRadius =
            styles.borderBottomRightRadius =
                styles.borderBottomLeftRadius = _radioBorderRadius;
        break;
    }
  }
}

/// `<iframe>` with a parsed same-origin tree (rendered recursively).
class IFrameElementContainer extends ElementContainer {
  /// iframe `src`.
  final String src;

  /// `width` attribute.
  final double width;

  /// `height` attribute.
  final double height;

  /// Parsed tree of the iframe document, when accessible.
  final ElementContainer? tree;

  /// Background color of the iframe document.
  final Color backgroundColor;

  /// Creates an iframe container.
  IFrameElementContainer(super.styles, super.bounds,
      {required this.src,
      required this.width,
      required this.height,
      this.tree,
      Color? backgroundColor})
      : backgroundColor = backgroundColor ?? styles.backgroundColor,
        super(tagName: 'IFRAME');
}

// ===========================================================================
// Text helpers (css/layout/text.ts, dom/text-container.ts)
// ===========================================================================

final RegExp _capitalize = RegExp(r'(^|\s|:|-|\(|\))([a-z])');

/// Applies `text-transform`.
String applyTextTransform(String text, TextTransform transform) {
  switch (transform) {
    case TextTransform.lowercase:
      return text.toLowerCase();
    case TextTransform.capitalize:
      return text.replaceAllMapped(_capitalize,
          (Match m) => '${m.group(1)}${m.group(2)!.toUpperCase()}');
    case TextTransform.uppercase:
      return text.toUpperCase();
    case TextTransform.none:
      return text;
  }
}

/// Splits [value] into user-perceived characters. Approximation of
/// `Intl.Segmenter('grapheme')`: combining marks, ZWJ sequences and
/// variation selectors are kept with their base character.
List<String> segmentGraphemes(String value) {
  final List<String> result = <String>[];
  final StringBuffer current = StringBuffer();
  bool joinNext = false;
  for (final int rune in value.runes) {
    final bool extend = _isGraphemeExtend(rune);
    if (current.isNotEmpty && !extend && !joinNext) {
      result.add(current.toString());
      current.clear();
    }
    current.writeCharCode(rune);
    joinNext = rune == 0x200d;
  }
  if (current.isNotEmpty) result.add(current.toString());
  return result;
}

bool _isGraphemeExtend(int rune) =>
    (rune >= 0x0300 && rune <= 0x036f) ||
    (rune >= 0x1ab0 && rune <= 0x1aff) ||
    (rune >= 0x1dc0 && rune <= 0x1dff) ||
    (rune >= 0x20d0 && rune <= 0x20ff) ||
    (rune >= 0xfe00 && rune <= 0xfe0f) ||
    (rune >= 0xfe20 && rune <= 0xfe2f) ||
    (rune >= 0x1f3fb && rune <= 0x1f3ff) ||
    (rune >= 0xe0100 && rune <= 0xe01ef) ||
    rune == 0x200d;

/// Word separators (https://drafts.csswg.org/css-text/#word-separator).
const List<int> wordSeparators = <int>[
  0x0020,
  0x00a0,
  0x1361,
  0x10100,
  0x10101,
  0x1039,
  0x1091,
];

/// Splits [value] into words and separators (approximation of the
/// `css-line-break` based `breakWords`): separators become their own
/// entries; with `word-break: break-all` every grapheme is its own word;
/// line feeds and tabs are also treated as breaks.
List<String> breakWords(String value, CssParsedDeclaration styles) {
  if (styles.wordBreak == WordBreak.breakAll) return segmentGraphemes(value);
  final List<String> words = <String>[];
  final StringBuffer word = StringBuffer();
  for (final int codePoint in value.runes) {
    if (wordSeparators.contains(codePoint) ||
        codePoint == 0x0a ||
        codePoint == 0x09) {
      if (word.isNotEmpty) {
        words.add(word.toString());
        word.clear();
      }
      words.add(String.fromCharCode(codePoint));
    } else {
      word.writeCharCode(codePoint);
      // Allow breaks after hyphens like UAX #14 does.
      if (codePoint == 0x2d && word.length > 1) {
        words.add(word.toString());
        word.clear();
      }
    }
  }
  if (word.isNotEmpty) words.add(word.toString());
  return words;
}

/// Breaks [value] into the fragments measured individually
/// (graphemes when `letter-spacing` is set, otherwise words).
List<String> breakText(String value, CssParsedDeclaration styles) =>
    styles.letterSpacing != 0
        ? segmentGraphemes(value)
        : breakWords(value, styles);
