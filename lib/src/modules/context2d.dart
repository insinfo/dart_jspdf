/// Plugin Context2D — emula CanvasRenderingContext2D para geração de PDF.
///
/// Permite usar a API de Canvas 2D (moveTo, lineTo, arc, bezierCurveTo,
/// fillRect, stroke, fill, text, transform, gradients, patterns, etc.) para
/// gerar conteúdo PDF diretamente, sem precisar de um canvas HTML real.
///
/// Portado de modules/context2d.js do jsPDF (~2692 linhas), com as
/// seguintes extensões em relação ao original:
///
/// - gradients reais (shading patterns axiais/radiais com stitching
///   functions e soft mask para stops com opacidades diferentes);
/// - patterns de imagem reais (tiling patterns com modos de repetição);
/// - `globalCompositeOperation`: blend modes PDF (`/BM`) e operadores
///   Porter-Duff emulados com transparency groups e soft masks (ver
///   `context2d_compositing.dart`);
/// - clipping persistente (re-aplicado em cada operação e em cada página);
/// - `textBaseline`/`textAlign` com métricas reais da fonte;
/// - arcos/elipses convertidos para béziers antes da transformação (exatos
///   sob qualquer matriz afim), `arcTo`, `ellipse`, `isPointInPath`.
///
/// Operações que usam apenas recursos do jsPDF são emitidas exatamente como
/// no jsPDF (byte a byte; ver `context2d_jspdf.dart`): os setters de estilo
/// escrevem seus operadores imediatamente, `save()`/`restore()` escrevem
/// `q`/`Q` e `clip()` escreve `W n`. As extensões acima (paints com
/// gradiente/pattern, alpha, sombras, composite operations) são emitidas em
/// blocos `q ... Q` autocontidos (clip, ExtGState, estilos, path e operador
/// de pintura).
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../fonts.dart';
import '../geometry.dart';
import '../gstate.dart';
import '../jspdf.dart';
import '../libs/font_face.dart';
import '../libs/raster/raster.dart' as raster;
import '../libs/ttffont.dart';
import '../libs/zlib_codec.dart';
import '../matrix.dart';
import '../pdf_document.dart';
import '../platform/browser_platform.dart' as browser;
import '../rgb_color.dart';
import '../utils.dart' show f2;
import 'addimage.dart';
import 'bmp_support.dart';
import 'jpeg_support.dart';
import 'png_support.dart';
import 'rgba_support.dart';
import 'split_text_to_size.dart';

part 'context2d_compositing.dart';
part 'context2d_gradients.dart';
part 'context2d_jspdf.dart';
part 'context2d_path.dart';

// ============================================================================
// ContextLayer — Estado do contexto gráfico
// ============================================================================

/// Região de clipping registrada por [Context2D.clip].
class Context2DClipRegion {
  /// Elementos do path (coordenadas de dispositivo do canvas).
  final List<Map<String, dynamic>> path;

  /// `'nonzero'` ou `'evenodd'`.
  final String fillRule;

  /// Cria uma região de clipping.
  const Context2DClipRegion(this.path, [this.fillRule = 'nonzero']);
}

/// Estado de renderização salvo/restaurado via save()/restore().
class ContextLayer {
  /// Whether the solid stroke color is fully transparent.
  bool isStrokeTransparent;

  /// Alpha of the solid stroke color.
  double strokeOpacity;

  /// Stroke color string (fallback color when [strokePaint] is set).
  String strokeStyle;

  /// Fill color string (fallback color when [fillPaint] is set).
  String fillStyle;

  /// Whether the solid fill color is fully transparent.
  bool isFillTransparent;

  /// Alpha of the solid fill color.
  double fillOpacity;

  /// Gradient or pattern used for fills ([CanvasGradient]/[CanvasPattern]).
  Object? fillPaint;

  /// Gradient or pattern used for strokes.
  Object? strokePaint;

  /// CSS font shorthand.
  String font;

  /// First font family of [font], lowercased.
  String? fontFamily;

  /// `normal`, `italic` or `oblique`.
  String fontStyle;

  /// CSS font weight (`normal`, `bold`, `700`, ...).
  String fontWeight;

  /// Canvas `textBaseline`.
  String textBaseline;

  /// Canvas `textAlign`.
  String textAlign;

  /// Canvas `direction` (`ltr`, `rtl` or `inherit`).
  String direction;

  /// Line width in user units.
  double lineWidth;

  /// `miter`, `round` or `bevel`.
  String lineJoin;

  /// `butt`, `round` or `square`.
  String lineCap;

  /// Current path (device coordinates).
  List<Map<String, dynamic>> path;

  /// Current transformation matrix.
  PdfMatrix transform;

  /// Canvas `globalCompositeOperation`.
  String globalCompositeOperation;

  /// Canvas `globalAlpha`.
  double globalAlpha;

  /// Last clip path (kept for parity with the JS `clip_path`).
  List<Map<String, dynamic>> clipPath;

  /// All active clip regions (intersected).
  List<Context2DClipRegion> clipRegions;

  /// Current point (legacy, device coordinates).
  PdfPoint currentPoint;

  /// Miter limit.
  double miterLimit;

  /// Last point added to the path (device coordinates).
  PdfPoint lastPoint;

  /// Line dash offset in user units.
  double lineDashOffset;

  /// Line dash pattern in user units.
  List<double> lineDash;

  /// Auto paging margins `[top, right, bottom, left]`.
  List<double> margin;

  /// Extra vertical offset accumulated by `autoPaging = 'text'`.
  double prevPageLastElemOffset;

  /// When true, `clearRect` is a no-op (jsPDF default).
  bool ignoreClearRect;

  /// Resolved font size in points.
  double? fontSize;

  /// Line height factor parsed from the font shorthand (`16px/1.5`).
  double? lineHeight;

  /// Shadow color.
  String shadowColor;

  /// Shadow blur (canvas pixels; Gaussian σ = shadowBlur / 2).
  double shadowBlur;

  /// Shadow X offset in canvas pixels.
  double shadowOffsetX;

  /// Shadow Y offset in canvas pixels.
  double shadowOffsetY;

  /// Canvas `imageSmoothingEnabled` (stored only).
  bool imageSmoothingEnabled;

  /// Canvas `imageSmoothingQuality` (stored only).
  String imageSmoothingQuality;

  /// Creates a layer, copying every field from [from] when given.
  ContextLayer({
    ContextLayer? from,
  })  : isStrokeTransparent = from?.isStrokeTransparent ?? false,
        strokeOpacity = from?.strokeOpacity ?? 1,
        strokeStyle = from?.strokeStyle ?? '#000000',
        fillStyle = from?.fillStyle ?? '#000000',
        isFillTransparent = from?.isFillTransparent ?? false,
        fillOpacity = from?.fillOpacity ?? 1,
        fillPaint = from?.fillPaint,
        strokePaint = from?.strokePaint,
        font = from?.font ?? '10px sans-serif',
        fontFamily = from?.fontFamily,
        fontStyle = from?.fontStyle ?? 'normal',
        fontWeight = from?.fontWeight ?? 'normal',
        textBaseline = from?.textBaseline ?? 'alphabetic',
        textAlign = from?.textAlign ?? 'left',
        direction = from?.direction ?? 'inherit',
        lineWidth = from?.lineWidth ?? 1,
        lineJoin = from?.lineJoin ?? 'miter',
        lineCap = from?.lineCap ?? 'butt',
        path = from?.path != null
            ? List<Map<String, dynamic>>.from(from!.path)
            : <Map<String, dynamic>>[],
        transform = from?.transform.clone() ?? PdfMatrix(1, 0, 0, 1, 0, 0),
        globalCompositeOperation = from?.globalCompositeOperation ?? 'normal',
        globalAlpha = from?.globalAlpha ?? 1.0,
        clipPath = from?.clipPath != null
            ? List<Map<String, dynamic>>.from(from!.clipPath)
            : <Map<String, dynamic>>[],
        clipRegions = from?.clipRegions != null
            ? List<Context2DClipRegion>.from(from!.clipRegions)
            : <Context2DClipRegion>[],
        currentPoint = from?.currentPoint ?? PdfPoint(0, 0),
        miterLimit = from?.miterLimit ?? 10.0,
        lastPoint = from?.lastPoint ?? PdfPoint(0, 0),
        lineDashOffset = from?.lineDashOffset ?? 0.0,
        lineDash = from?.lineDash != null
            ? List<double>.from(from!.lineDash)
            : <double>[],
        margin = from?.margin != null
            ? List<double>.from(from!.margin)
            : <double>[0, 0, 0, 0],
        prevPageLastElemOffset = from?.prevPageLastElemOffset ?? 0,
        ignoreClearRect = from?.ignoreClearRect ?? true,
        fontSize = from?.fontSize,
        lineHeight = from?.lineHeight,
        shadowColor = from?.shadowColor ?? 'rgba(0, 0, 0, 0)',
        shadowBlur = from?.shadowBlur ?? 0,
        shadowOffsetX = from?.shadowOffsetX ?? 0,
        shadowOffsetY = from?.shadowOffsetY ?? 0,
        imageSmoothingEnabled = from?.imageSmoothingEnabled ?? true,
        imageSmoothingQuality = from?.imageSmoothingQuality ?? 'low';
}

/// Converte radianos para graus.
double rad2deg(double rad) => rad * 180 / pi;

// ============================================================================
// Mapa de fallback de fontes
// ============================================================================

/// Mapa de nomes de fontes CSS → nomes PDF padrão.
const Map<String, String> fallbackFonts = <String, String>{
  'arial': 'Helvetica',
  'Arial': 'Helvetica',
  'verdana': 'Helvetica',
  'Verdana': 'Helvetica',
  'helvetica': 'Helvetica',
  'Helvetica': 'Helvetica',
  'sans-serif': 'Helvetica',
  'fixed': 'Courier',
  'monospace': 'Courier',
  'terminal': 'Courier',
  'cursive': 'Times',
  'fantasy': 'Times',
  'serif': 'Times',
};

// ============================================================================
// TextMetrics
// ============================================================================

/// Resultado de measureText().
///
/// Distâncias verticais são relativas à linha indicada por `textBaseline`
/// (como no Canvas HTML); distâncias horizontais são relativas ao ponto de
/// alinhamento indicado por `textAlign`.
class Context2dTextMetrics {
  /// Advance width of the text.
  final double width;

  /// Distance from the baseline line to the top of the glyphs.
  final double actualBoundingBoxAscent;

  /// Distance from the baseline line to the bottom of the glyphs.
  final double actualBoundingBoxDescent;

  /// Distance from the baseline line to the font ascent.
  final double fontBoundingBoxAscent;

  /// Distance from the baseline line to the font descent.
  final double fontBoundingBoxDescent;

  /// Distance from the alignment point to the left of the text box.
  final double actualBoundingBoxLeft;

  /// Distance from the alignment point to the right of the text box.
  final double actualBoundingBoxRight;

  /// Height of the em-square top above the baseline line.
  final double emHeightAscent;

  /// Depth of the em-square bottom below the baseline line.
  final double emHeightDescent;

  /// Height of the hanging baseline above the baseline line.
  final double hangingBaseline;

  /// Height of the alphabetic baseline above the baseline line.
  final double alphabeticBaseline;

  /// Height of the ideographic baseline above the baseline line.
  final double ideographicBaseline;

  /// Creates text metrics.
  const Context2dTextMetrics(
    this.width, {
    this.actualBoundingBoxAscent = 0,
    this.actualBoundingBoxDescent = 0,
    this.fontBoundingBoxAscent = 0,
    this.fontBoundingBoxDescent = 0,
    this.actualBoundingBoxLeft = 0,
    this.actualBoundingBoxRight = 0,
    this.emHeightAscent = 0,
    this.emHeightDescent = 0,
    this.hangingBaseline = 0,
    this.alphabeticBaseline = 0,
    this.ideographicBaseline = 0,
  });
}

// ============================================================================
// Internal value types
// ============================================================================

/// Placement of one drawing operation on one page.
class _PageTarget {
  /// Page number, or null for "the current output page".
  final int? page;

  /// Horizontal offset (document units) added to device coordinates.
  final double shiftX;

  /// Vertical offset (document units) added to device coordinates.
  final double shiftY;

  /// Whether the content must be clipped to the page margins.
  final bool clipMargins;

  const _PageTarget(this.page, this.shiftX, this.shiftY, this.clipMargins);
}

/// Paint resolved for one drawing operation.
class _ResolvedPaint {
  final RGBAColor? color;
  final String? pattern;
  final double alpha;
  final String? softMask;
  final bool skip;

  const _ResolvedPaint({
    this.color,
    this.pattern,
    this.alpha = 1,
    this.softMask,
    this.skip = false,
  });

  static const _ResolvedPaint none = _ResolvedPaint(skip: true);

  /// PDF color operator for fills (`rg`/`scn`) or strokes (`RG`/`SCN`).
  String colorOperator({required bool stroke}) {
    if (pattern != null) {
      return stroke ? '/Pattern CS /$pattern SCN' : '/Pattern cs /$pattern scn';
    }
    final RGBAColor c = color ?? const RGBAColor(0, 0, 0, 1, '#000000');
    return '${_Fmt.color(c.r)} ${_Fmt.color(c.g)} ${_Fmt.color(c.b)} '
        '${stroke ? 'RG' : 'rg'}';
  }
}

/// How a block is painted (normal paint, shadow copy or clearRect).
enum _PaintMode { normal, shadow, clear }

/// Number formatting used for content stream operators.
abstract final class _Fmt {
  /// Up to 4 decimals, no trailing zeros, no `-0`.
  static String num4(num value) {
    if (value.abs() < 0.00005) return '0';
    final String fixed =
        value.toStringAsFixed(4).replaceAll(RegExp(r'0+$'), '');
    return fixed.endsWith('.') ? fixed.substring(0, fixed.length - 1) : fixed;
  }

  /// Color channel (0-255) to a PDF component (0-1).
  static String color(int channel) => num4(channel / 255);
}

class _ParsedCssFont {
  final double sizePx;
  final List<String> families;
  final String style;
  final String weight;
  final double? lineHeight;

  const _ParsedCssFont({
    required this.sizePx,
    required this.families,
    required this.style,
    required this.weight,
    this.lineHeight,
  });
}

// ============================================================================
// Context2D — Classe principal
// ============================================================================

/// Emulação de CanvasRenderingContext2D para geração de PDF.
///
/// Implementa as operações de drawing da API Canvas 2D
/// (path, fill, stroke, text, transformations, clipping, gradients,
/// patterns e paginação automática) gerando operadores PDF na saída.
///
/// Coordenadas são expressas na unidade do documento (por exemplo `px` com
/// `JsPdfOptions(unit: 'px')`), como no plugin original.
class Context2D {
  /// Referência ao documento PDF (genérica, para desacoplamento).
  final dynamic pdf;

  /// Estado do contexto gráfico.
  ContextLayer _ctx;

  /// Pilha de estados salvos.
  List<ContextLayer> _ctxStack = <ContextLayer>[];

  /// When true, horizontal page wrapping is enabled (stored, as in JS).
  bool pageWrapXEnabled = false;

  /// When true, [pageNumberByYPosition] honours [pageBreaks].
  bool pageWrapYEnabled = false;

  /// Optional horizontal wrap size used by [getPagesByPath].
  double? pageWrapX;

  /// Optional vertical wrap size; defaults to the page height minus the
  /// vertical margins.
  double? pageWrapY;

  double _posX = 0;
  double _posY = 0;

  /// Auto paging mode: `false`, `true`/`'slice'` or `'text'`.
  ///
  /// - `true`/`'slice'`: shapes and text crossing a page break are drawn on
  ///   every page they touch (cut by the page edge / margins).
  /// - `'text'`: text that would be cut is moved to the next page and every
  ///   following element is shifted by the same amount.
  dynamic autoPaging = false;

  /// Last page break position (see [pageNumberByYPosition]).
  double lastBreak = 0;

  /// Manual page break positions (see [pageNumberByYPosition]).
  List<double> pageBreaks = <double>[];

  /// Font faces passed by `html()`; when set, the CSS font family is resolved
  /// with the CSS font matching algorithm (see `resolveFontFace`).
  List<dynamic>? fontFaces;

  /// Generation counter of the document build (for per-build caches).
  int _buildGeneration = 0;

  /// Last line dash written by the jsPDF pipeline (`prevLineDash`).
  String? _jsPrevLineDash;

  /// Creates a context bound to [pdf] (normally a `JsPdf`).
  Context2D(this.pdf) : _ctx = ContextLayer();

  /// Typed document when [pdf] is a `JsPdf`.
  JsPdf? get _doc {
    final dynamic target = pdf;
    return target is JsPdf ? target : null;
  }

  /// Contexto atual.
  ContextLayer get ctx => _ctx;
  set ctx(ContextLayer value) => _ctx = value;

  /// Pilha de estados salvos por [save].
  List<ContextLayer> get ctxStack => _ctxStack;
  set ctxStack(List<ContextLayer> value) => _ctxStack = value;

  /// Path atual.
  List<Map<String, dynamic>> get path => _ctx.path;
  set path(List<Map<String, dynamic>> v) => _ctx.path = v;

  /// Horizontal offset (document units) of the canvas origin on the page.
  double get posX => _posX;
  set posX(double value) {
    if (!value.isNaN) _posX = value;
  }

  /// Vertical offset (document units) of the canvas origin on page 1.
  double get posY => _posY;
  set posY(double value) {
    if (!value.isNaN) _posY = value;
  }

  /// Extra vertical offset accumulated by `autoPaging = 'text'`.
  double get prevPageLastElemOffset => _ctx.prevPageLastElemOffset;
  set prevPageLastElemOffset(double value) =>
      _ctx.prevPageLastElemOffset = value;

  // ---- Style properties ----

  /// Fill color string. Assign a CSS color, a [CanvasGradient] or a
  /// [CanvasPattern]; reading returns the (fallback) color string.
  String get fillStyle => _ctx.fillStyle;
  set fillStyle(Object value) {
    if (value is CanvasGradient || value is CanvasPattern) {
      _ctx.fillPaint = value;
      _ctx.fillStyle = getRGBA(value).style;
      _ctx.isFillTransparent = false;
      _ctx.fillOpacity = 1;
      _jsEmitFillStyle();
      return;
    }
    final RGBAColor rgba = getRGBA(value.toString());
    _ctx.fillPaint = null;
    _ctx.fillStyle = rgba.style;
    _ctx.isFillTransparent = rgba.a == 0;
    _ctx.fillOpacity = rgba.a;
    _jsEmitFillStyle();
  }

  /// Gradient/pattern used for fills, or the color string when solid.
  Object get fillPaint => _ctx.fillPaint ?? _ctx.fillStyle;

  /// Stroke color string. Assign a CSS color, a [CanvasGradient] or a
  /// [CanvasPattern]; reading returns the (fallback) color string.
  String get strokeStyle => _ctx.strokeStyle;
  set strokeStyle(Object value) {
    if (value is CanvasGradient || value is CanvasPattern) {
      _ctx.strokePaint = value;
      _ctx.strokeStyle = getRGBA(value).style;
      _ctx.isStrokeTransparent = false;
      _ctx.strokeOpacity = 1;
      _jsEmitStrokeStyle();
      return;
    }
    final RGBAColor rgba = getRGBA(value.toString());
    _ctx.strokePaint = null;
    _ctx.strokeStyle = rgba.style;
    _ctx.isStrokeTransparent = rgba.a == 0;
    _ctx.strokeOpacity = rgba.a;
    _jsEmitStrokeStyle();
  }

  /// Gradient/pattern used for strokes, or the color string when solid.
  Object get strokePaint => _ctx.strokePaint ?? _ctx.strokeStyle;

  /// Line cap: `butt`, `round` or `square`.
  String get lineCap => _ctx.lineCap;
  set lineCap(String value) {
    if (<String>['butt', 'round', 'square'].contains(value)) {
      _ctx.lineCap = value;
      _jsEmitLineCap();
    }
  }

  /// Line width in user units.
  double get lineWidth => _ctx.lineWidth;
  set lineWidth(double value) {
    if (!value.isNaN) {
      _ctx.lineWidth = value;
      _jsEmitLineWidth();
    }
  }

  /// Line join: `bevel`, `round` or `miter`.
  String get lineJoin => _ctx.lineJoin;
  set lineJoin(String value) {
    if (<String>['bevel', 'round', 'miter'].contains(value)) {
      _ctx.lineJoin = value;
      _jsEmitLineJoin();
    }
  }

  /// Miter limit.
  double get miterLimit => _ctx.miterLimit;
  set miterLimit(double value) {
    if (!value.isNaN) {
      _ctx.miterLimit = value;
      _jsEmitMiterLimit();
    }
  }

  /// Text baseline: `alphabetic`, `top`, `hanging`, `middle`,
  /// `ideographic` or `bottom`.
  String get textBaseline => _ctx.textBaseline;
  set textBaseline(String value) => _ctx.textBaseline = value;

  /// Text alignment: `start`, `end`, `left`, `right` or `center`.
  String get textAlign => _ctx.textAlign;
  set textAlign(String value) {
    if (<String>['right', 'end', 'center', 'left', 'start'].contains(value)) {
      _ctx.textAlign = value;
    }
  }

  /// Text direction: `ltr`, `rtl` or `inherit` (treated as `ltr`).
  String get direction => _ctx.direction;
  set direction(String value) {
    if (<String>['ltr', 'rtl', 'inherit'].contains(value)) {
      _ctx.direction = value;
    }
  }

  /// CSS font shorthand (`italic bold 16px/1.2 "Open Sans", sans-serif`).
  ///
  /// Font sizes are converted to CSS pixels and then to points using the
  /// document scale factor (as the JS plugin does), so `16px` is 16
  /// document units tall.
  String get font => _ctx.font;
  set font(String value) {
    _ctx.font = value;
    final _ParsedCssFont? parsed = _parseCssFont(value);
    if (parsed == null) return;
    _ctx.fontSize = parsed.sizePx * _fontScale;
    _ctx.fontFamily = parsed.families.isEmpty
        ? 'sans-serif'
        : parsed.families.first.toLowerCase();
    _ctx.fontStyle = parsed.style;
    _ctx.fontWeight = parsed.weight;
    _ctx.lineHeight = parsed.lineHeight;
    // jsPDF: the font size is `floor(size × scaleFactor)` (px, pt, ... are
    // not converted) and the document font is set immediately.
    _jsApplyFont(value);
  }

  /// Line height factor used when text wraps (`maxWidth`); parsed from the
  /// font shorthand (`16px/1.5`) or set directly.
  double? get lineHeight => _ctx.lineHeight;
  set lineHeight(double? value) {
    if (value == null || (!value.isNaN && value > 0)) _ctx.lineHeight = value;
  }

  /// Composite operation.
  ///
  /// Blend modes (`multiply`, `screen`, ...) are rendered as PDF `/BM`.
  /// Porter-Duff operators (`source-in`, `source-out`, `source-atop`,
  /// `destination-over`, `destination-in`, `destination-out`,
  /// `destination-atop`, `xor`, `copy`, `lighter`) are emulated in vector
  /// form: the page content drawn so far and the drawing operation are
  /// moved into transparency group form XObjects and combined through soft
  /// masks, inside the clipping region only. Two-term operators (`*-atop`,
  /// `xor`) are exact where either alpha is 0 or 1; `lighter` is
  /// approximated with `/BM /Screen`. Shadows are composited separately
  /// before the shape (canvas spec). With [autoPaging], only the pages
  /// touched by the drawing are composited.
  String get globalCompositeOperation => _ctx.globalCompositeOperation;
  set globalCompositeOperation(String value) {
    if (_canvasCompositeOperations.contains(value)) {
      _ctx.globalCompositeOperation = value;
    }
  }

  /// Global alpha (0-1); invalid values are ignored like in the browser.
  double get globalAlpha => _ctx.globalAlpha;
  set globalAlpha(double value) {
    if (!value.isNaN && value >= 0 && value <= 1) _ctx.globalAlpha = value;
  }

  /// Line dash offset in user units.
  double get lineDashOffset => _ctx.lineDashOffset;
  set lineDashOffset(double value) {
    if (value.isFinite) {
      _ctx.lineDashOffset = value;
      _jsEmitLineDash();
    }
  }

  /// Raw line dash pattern (not HTML API).
  List<double> get lineDash => _ctx.lineDash;
  set lineDash(List<double> value) {
    _ctx.lineDash = value;
    _jsEmitLineDash();
  }

  /// When true (default, like jsPDF), `clearRect` does nothing; otherwise it
  /// paints the rectangle white.
  bool get ignoreClearRect => _ctx.ignoreClearRect;
  set ignoreClearRect(bool value) => _ctx.ignoreClearRect = value;

  /// Shadow color.
  String get shadowColor => _ctx.shadowColor;
  set shadowColor(String value) => _ctx.shadowColor = value;

  /// Shadow blur in canvas pixels (document units), not affected by the
  /// transform. When > 0 shadows are rasterized, blurred with a Gaussian of
  /// σ = shadowBlur / 2 (canvas spec) and drawn as an image with a soft
  /// mask (see [shadowResolution]); when 0 the shadow is a sharp vector
  /// copy of the shape.
  double get shadowBlur => _ctx.shadowBlur;
  set shadowBlur(double value) {
    if (value.isFinite && value >= 0) _ctx.shadowBlur = value;
  }

  /// Raster resolution of blurred shadows in pixels per PDF point
  /// (default 2, i.e. 144 dpi).
  ///
  /// Large blurs are rasterized at a lower resolution automatically (the
  /// blur removes that detail anyway): σ never exceeds 24 raster pixels and
  /// one shadow image never exceeds 4 million pixels.
  double get shadowResolution => _shadowResolution;
  set shadowResolution(double value) {
    if (value.isFinite && value > 0) _shadowResolution = value;
  }

  double _shadowResolution = 2;

  /// Shadow X offset in canvas pixels (not affected by the transform).
  double get shadowOffsetX => _ctx.shadowOffsetX;
  set shadowOffsetX(double value) {
    if (value.isFinite) _ctx.shadowOffsetX = value;
  }

  /// Shadow Y offset in canvas pixels (not affected by the transform).
  double get shadowOffsetY => _ctx.shadowOffsetY;
  set shadowOffsetY(double value) {
    if (value.isFinite) _ctx.shadowOffsetY = value;
  }

  /// Image smoothing flag (stored only; PDF viewers decide interpolation).
  bool get imageSmoothingEnabled => _ctx.imageSmoothingEnabled;
  set imageSmoothingEnabled(bool value) => _ctx.imageSmoothingEnabled = value;

  /// Image smoothing quality (stored only).
  String get imageSmoothingQuality => _ctx.imageSmoothingQuality;
  set imageSmoothingQuality(String value) {
    if (<String>['low', 'medium', 'high'].contains(value)) {
      _ctx.imageSmoothingQuality = value;
    }
  }

  /// Auto paging margins `[top, right, bottom, left]` (document units).
  List<double> get margin => _ctx.margin;
  set margin(dynamic value) {
    if (value is num) {
      _ctx.margin = <double>[
        value.toDouble(),
        value.toDouble(),
        value.toDouble(),
        value.toDouble()
      ];
    } else if (value is List) {
      final List<double> m = List<double>.filled(4, 0);
      m[0] = (value[0] as num).toDouble();
      m[1] = value.length >= 2 ? (value[1] as num).toDouble() : m[0];
      m[2] = value.length >= 3 ? (value[2] as num).toDouble() : m[0];
      m[3] = value.length >= 4 ? (value[3] as num).toDouble() : m[1];
      _ctx.margin = m;
    }
  }

  // ---- Line dash ----

  /// Sets the line dash pattern (user units).
  void setLineDash(List<double> dashArray) {
    if (dashArray.any((double v) => !v.isFinite || v < 0)) return;
    lineDash = List<double>.from(dashArray);
  }

  /// Returns the line dash; odd-length patterns are returned duplicated.
  List<double> getLineDash() {
    if (lineDash.length % 2 != 0) return <double>[...lineDash, ...lineDash];
    return List<double>.from(lineDash);
  }

  // ---- Path operations ----

  /// Starts a new path.
  void beginPath() {
    path = <Map<String, dynamic>>[
      <String, dynamic>{'type': 'begin'}
    ];
  }

  /// Starts a new subpath at (x, y).
  void moveTo(double x, double y) {
    _checkFinite('moveTo', <double>[x, y]);
    final PdfPoint pt = _ctx.transform.applyToPoint(PdfPoint(x, y));
    _pushPoint('mt', pt);
  }

  /// Adds a straight line to (x, y).
  void lineTo(double x, double y) {
    _checkFinite('lineTo', <double>[x, y]);
    final PdfPoint pt = _ctx.transform.applyToPoint(PdfPoint(x, y));
    _pushPoint(_hasCurrentPoint ? 'lt' : 'mt', pt);
  }

  /// Closes the current subpath.
  void closePath() {
    final PdfPoint start = _subpathStart() ?? PdfPoint(0, 0);
    path.add(<String, dynamic>{'type': 'close'});
    _ctx.lastPoint = PdfPoint(start.x, start.y);
  }

  /// Adds a quadratic bezier curve.
  void quadraticCurveTo(double cpx, double cpy, double x, double y) {
    _checkFinite('quadraticCurveTo', <double>[cpx, cpy, x, y]);
    final PdfPoint pt0 = _ctx.transform.applyToPoint(PdfPoint(x, y));
    final PdfPoint pt1 = _ctx.transform.applyToPoint(PdfPoint(cpx, cpy));
    if (!_hasCurrentPoint) _pushPoint('mt', pt1);
    path.add(<String, dynamic>{
      'type': 'qct',
      'x1': pt1.x,
      'y1': pt1.y,
      'x': pt0.x,
      'y': pt0.y,
    });
    _ctx.lastPoint = PdfPoint(pt0.x, pt0.y);
  }

  /// Adds a cubic bezier curve.
  void bezierCurveTo(
      double cp1x, double cp1y, double cp2x, double cp2y, double x, double y) {
    _checkFinite('bezierCurveTo', <double>[cp1x, cp1y, cp2x, cp2y, x, y]);
    final PdfPoint pt0 = _ctx.transform.applyToPoint(PdfPoint(x, y));
    final PdfPoint pt1 = _ctx.transform.applyToPoint(PdfPoint(cp1x, cp1y));
    final PdfPoint pt2 = _ctx.transform.applyToPoint(PdfPoint(cp2x, cp2y));
    if (!_hasCurrentPoint) _pushPoint('mt', pt1);
    _pushCubic(pt1, pt2, pt0);
  }

  /// Adds a circular arc (angles in radians, clockwise by default).
  ///
  /// The arc is converted to cubic beziers in user space and then
  /// transformed, so it stays exact under non-uniform scales and skews.
  void arc(
      double x, double y, double radius, double startAngle, double endAngle,
      [bool counterclockwise = false]) {
    _checkFinite('arc', <double>[x, y, radius, startAngle, endAngle]);
    if (radius < 0) {
      throw RangeError.value(radius, 'radius', 'The radius must be positive');
    }
    final PdfMatrix t = _ctx.transform;
    if (!_JsPdfPipeline._jsIsTranslateScale(t)) {
      // Dart extension: under rotations, skews and non-uniform scales the
      // arc is converted to beziers in user space (jsPDF only transforms
      // the center and the radius, which distorts the arc).
      _addEllipse(
          x, y, radius, radius, 0, startAngle, endAngle, counterclockwise);
      return;
    }
    // jsPDF: an `arc` element with the transformed center and radius.
    if (!t.isIdentity) {
      final PdfPoint center = t.applyToPoint(PdfPoint(x, y));
      x = center.x;
      y = center.y;
      final PdfPoint radPt = t.applyToPoint(PdfPoint(0, radius));
      final PdfPoint radPt0 = t.applyToPoint(PdfPoint(0, 0));
      radius = sqrt(pow(radPt.x - radPt0.x, 2) + pow(radPt.y - radPt0.y, 2));
    }
    if ((endAngle - startAngle).abs() >= 2 * pi) {
      startAngle = 0;
      endAngle = 2 * pi;
    }
    path.add(<String, dynamic>{
      'type': 'arc',
      'x': x,
      'y': y,
      'radius': radius,
      'startAngle': startAngle,
      'endAngle': endAngle,
      'counterclockwise': counterclockwise,
    });
  }

  /// Adds an elliptical arc.
  void ellipse(double x, double y, double radiusX, double radiusY,
      double rotation, double startAngle, double endAngle,
      [bool counterclockwise = false]) {
    _checkFinite('ellipse',
        <double>[x, y, radiusX, radiusY, rotation, startAngle, endAngle]);
    if (radiusX < 0 || radiusY < 0) {
      throw RangeError('The radii must be positive');
    }
    _addEllipse(x, y, radiusX, radiusY, rotation, startAngle, endAngle,
        counterclockwise);
  }

  /// Adds an arc tangent to the lines (current point → p1) and (p1 → p2).
  ///
  /// The JS plugin throws "arcTo not implemented"; this port follows the
  /// HTML canvas algorithm.
  void arcTo(double x1, double y1, double x2, double y2, double radius) {
    _checkFinite('arcTo', <double>[x1, y1, x2, y2, radius]);
    if (radius < 0) {
      throw RangeError.value(radius, 'radius', 'The radius must be positive');
    }
    if (!_hasCurrentPoint) {
      moveTo(x1, y1);
    }
    final PdfMatrix t = _ctx.transform;
    final double det = t.a * t.d - t.b * t.c;
    if (det.abs() < 1e-12) {
      lineTo(x1, y1);
      return;
    }
    final PdfPoint p0 = t.inversed().applyToPoint(_ctx.lastPoint);
    final double v1x = p0.x - x1;
    final double v1y = p0.y - y1;
    final double v2x = x2 - x1;
    final double v2y = y2 - y1;
    final double len1 = sqrt(v1x * v1x + v1y * v1y);
    final double len2 = sqrt(v2x * v2x + v2y * v2y);
    final double cross = v1x * v2y - v1y * v2x;
    if (len1 < 1e-12 || len2 < 1e-12 || radius == 0 || cross.abs() < 1e-12) {
      lineTo(x1, y1);
      return;
    }
    final double cosTheta =
        ((v1x * v2x + v1y * v2y) / (len1 * len2)).clamp(-1.0, 1.0);
    final double theta = acos(cosTheta);
    final double distance = radius / tan(theta / 2);
    final double t1x = x1 + v1x / len1 * distance;
    final double t1y = y1 + v1y / len1 * distance;
    final double t2x = x1 + v2x / len2 * distance;
    final double t2y = y1 + v2y / len2 * distance;
    final double bisX = v1x / len1 + v2x / len2;
    final double bisY = v1y / len1 + v2y / len2;
    final double bisLen = sqrt(bisX * bisX + bisY * bisY);
    final double centerDistance = radius / sin(theta / 2);
    final double cx = x1 + bisX / bisLen * centerDistance;
    final double cy = y1 + bisY / bisLen * centerDistance;
    final bool ccw = cross > 0;
    lineTo(t1x, t1y);
    final double start = atan2(t1y - cy, t1x - cx);
    final double end = atan2(t2y - cy, t2x - cx);
    _addEllipse(cx, cy, radius, radius, 0, start, end, ccw);
  }

  /// Adds a rectangle subpath.
  ///
  /// As in jsPDF, the outline is drawn back to the start and along the
  /// first edge again (so the first corner gets a proper join) instead of
  /// being closed with `h`.
  void rect(double x, double y, double w, double h) {
    _checkFinite('rect', <double>[x, y, w, h]);
    moveTo(x, y);
    lineTo(x + w, y);
    lineTo(x + w, y + h);
    lineTo(x, y + h);
    lineTo(x, y);
    lineTo(x + w, y);
    lineTo(x, y);
  }

  // ---- Drawing operations ----

  bool get _isFillTransparent =>
      (_ctx.fillPaint == null && _ctx.isFillTransparent) || globalAlpha == 0;
  bool get _isStrokeTransparent =>
      (_ctx.strokePaint == null && _ctx.isStrokeTransparent) ||
      globalAlpha == 0;

  /// Fills the current path (`'nonzero'` or `'evenodd'`).
  void fill([String fillRule = 'nonzero']) {
    if (!_jsNeedsExtension(stroke: false)) {
      _jsPathPreProcess('fill', false, fillRule: fillRule);
      return;
    }
    if (_isFillTransparent) return;
    _paintPath(path, stroke: false, fillRule: fillRule);
  }

  /// Strokes the current path.
  void stroke() {
    if (!_jsNeedsExtension(stroke: true)) {
      _jsPathPreProcess('stroke', false);
      return;
    }
    if (_isStrokeTransparent) return;
    _paintPath(path, stroke: true);
  }

  /// Intersects the clipping region with the current path.
  ///
  /// As in jsPDF the clipping path is written immediately (`W n`) and stays
  /// active until [restore]. The region is also stored in the drawing state
  /// and re-applied by the self-contained blocks of the Dart extensions.
  void clip([String fillRule = 'nonzero']) {
    final List<Map<String, dynamic>> copy = _copyPath(path);
    final String rule = fillRule == 'evenodd' ? 'evenodd' : 'nonzero';
    _ctx.clipPath = copy;
    _ctx.clipRegions = <Context2DClipRegion>[
      ..._ctx.clipRegions,
      Context2DClipRegion(copy, rule),
    ];
    if (_jsDoc != null) _jsPathPreProcess(null, true, fillRule: rule);
  }

  /// Whether the device point (x, y) is inside the current path.
  bool isPointInPath(double x, double y, [String fillRule = 'nonzero']) {
    if (!x.isFinite || !y.isFinite) return false;
    return _pointInFlattenedPath(_flattenPath(path), x, y, fillRule);
  }

  /// Whether the device point (x, y) is on the stroke of the current path.
  bool isPointInStroke(double x, double y) {
    if (!x.isFinite || !y.isFinite) return false;
    final PdfMatrix t = _ctx.transform;
    final double tolerance =
        lineWidth * sqrt((t.a * t.d - t.b * t.c).abs()) / 2;
    for (final ({List<PdfPoint> points, bool closed}) subpath
        in _flattenPath(path)) {
      final List<PdfPoint> pts = subpath.points;
      final int count = subpath.closed ? pts.length : pts.length - 1;
      for (int i = 0; i < count; i++) {
        if (_distanceToSegment(x, y, pts[i], pts[(i + 1) % pts.length]) <=
            tolerance) {
          return true;
        }
      }
    }
    return false;
  }

  /// Fills a rectangle without touching the current path.
  void fillRect(double x, double y, double w, double h) {
    _checkFinite('fillRect', <double>[x, y, w, h]);
    if (_isFillTransparent) return;
    if (!_jsNeedsExtension(stroke: false)) {
      _jsRectOperation(x, y, w, h, stroke: false);
      return;
    }
    _paintPath(_temporaryRectPath(x, y, w, h), stroke: false);
  }

  /// Strokes a rectangle without touching the current path.
  void strokeRect(double x, double y, double w, double h) {
    _checkFinite('strokeRect', <double>[x, y, w, h]);
    if (_isStrokeTransparent) return;
    if (!_jsNeedsExtension(stroke: true)) {
      _jsRectOperation(x, y, w, h, stroke: true);
      return;
    }
    _paintPath(_temporaryRectPath(x, y, w, h), stroke: true);
  }

  /// jsPDF `fillRect`/`strokeRect`: `beginPath(); rect(); fill()/stroke()`
  /// (fills use butt caps and miter joins).
  ///
  /// Unlike jsPDF (which replaces the current path with the rectangle) the
  /// current path is preserved, as in the HTML canvas.
  void _jsRectOperation(double x, double y, double w, double h,
      {required bool stroke}) {
    String? oldCap;
    String? oldJoin;
    if (!stroke) {
      if (lineCap != 'butt') {
        oldCap = lineCap;
        lineCap = 'butt';
      }
      if (lineJoin != 'miter') {
        oldJoin = lineJoin;
        lineJoin = 'miter';
      }
    }
    final List<Map<String, dynamic>> savedPath = path;
    final PdfPoint savedLastPoint = _ctx.lastPoint;
    beginPath();
    rect(x, y, w, h);
    _jsPathPreProcess(stroke ? 'stroke' : 'fill', false);
    path = savedPath;
    _ctx.lastPoint = savedLastPoint;
    if (oldCap != null) lineCap = oldCap;
    if (oldJoin != null) lineJoin = oldJoin;
  }

  /// Clears a rectangle.
  ///
  /// PDF content cannot be erased, so (like jsPDF) the rectangle is painted
  /// white when [ignoreClearRect] is false, and nothing happens otherwise
  /// (default). The white fill ignores fillStyle, globalAlpha, shadows and
  /// composite operations, but respects the clipping region; fillStyle is
  /// left untouched.
  void clearRect(double x, double y, double w, double h) {
    _checkFinite('clearRect', <double>[x, y, w, h]);
    if (ignoreClearRect) return;
    if (_jsDoc != null) {
      // jsPDF: `fillStyle = '#ffffff'; fillRect(...)`. The previous fill
      // style is restored afterwards (jsPDF leaves it white).
      final String oldStyle = _ctx.fillStyle;
      final Object? oldPaint = _ctx.fillPaint;
      final bool oldTransparent = _ctx.isFillTransparent;
      final double oldOpacity = _ctx.fillOpacity;
      fillStyle = '#ffffff';
      if (globalAlpha != 0) _jsRectOperation(x, y, w, h, stroke: false);
      _ctx
        ..fillStyle = oldStyle
        ..fillPaint = oldPaint
        ..isFillTransparent = oldTransparent
        ..fillOpacity = oldOpacity;
      _jsEmitFillStyle();
      return;
    }
    _paintPath(_temporaryRectPath(x, y, w, h),
        stroke: false, mode: _PaintMode.clear);
  }

  // ---- Text ----

  /// Draws filled text.
  void fillText(String text, double x, double y, [double? maxWidth]) {
    _checkFinite('fillText', <double>[x, y]);
    if (maxWidth != null && maxWidth.isNaN) maxWidth = null;
    if (_isFillTransparent) return;
    if (_jsTextIsPlain(stroke: false)) {
      _jsPutText(text, x, y, maxWidth, stroke: false);
      return;
    }
    _jsKeepDocumentFont(() =>
        _putText(text: text, x: x, y: y, maxWidth: maxWidth, stroke: false));
  }

  /// Draws stroked (outlined) text.
  void strokeText(String text, double x, double y, [double? maxWidth]) {
    _checkFinite('strokeText', <double>[x, y]);
    if (maxWidth != null && maxWidth.isNaN) maxWidth = null;
    if (_isStrokeTransparent) return;
    if (_jsTextIsPlain(stroke: true)) {
      _jsPutText(text, x, y, maxWidth, stroke: true);
      return;
    }
    _jsKeepDocumentFont(() =>
        _putText(text: text, x: x, y: y, maxWidth: maxWidth, stroke: true));
  }

  /// Whether text can be written like jsPDF does: no Dart extension paint,
  /// a rotation + uniform scale transform and a left-to-right direction.
  ///
  /// Otherwise the text uses the exact text matrix of the Dart pipeline
  /// (jsPDF ignores skews, non-uniform scales and reflections).
  bool _jsTextIsPlain({required bool stroke}) =>
      !_jsNeedsExtension(stroke: stroke) &&
      _JsPdfPipeline._jsIsSimilarity(_ctx.transform) &&
      _ctx.direction != 'rtl';

  /// Runs [draw] and restores the document font and size it changes.
  void _jsKeepDocumentFont(void Function() draw) {
    final JsPdf? doc = _jsDoc;
    if (doc == null) {
      draw();
      return;
    }
    final PdfFont font = doc.getFont();
    final double size = doc.getFontSize();
    draw();
    final RGBAColor rgba = getRGBA(_ctx.fillStyle);
    doc
      ..setFont(font.fontName, fontStyle: font.fontStyle)
      ..setFontSize(size)
      ..setTextColor(rgba.r, rgba.g, rgba.b, <String, double>{'a': rgba.a});
  }

  /// Measures [text] with the current font (document units).
  Context2dTextMetrics measureText(String text) {
    final ({String name, String style}) font = _resolveFontSelection();
    final double fontSizePt = _fontSizePt;
    final double fontSizeUser = fontSizePt / _fontScale;
    final dynamic metrics = _callPdf('measureTextMetrics',
        <dynamic>[text, font.name, font.style, fontSizePt]);

    double width = text.length * fontSizeUser * 0.5;
    double ascent = fontSizeUser * 0.8;
    double descent = fontSizeUser * 0.2;
    double fontAscent = ascent;
    double fontDescent = descent;
    if (metrics is Map) {
      width = _asDouble(metrics['width'], width);
      ascent = _asDouble(metrics['actualBoundingBoxAscent'], ascent);
      descent = _asDouble(metrics['actualBoundingBoxDescent'], descent);
      fontAscent = _asDouble(metrics['fontBoundingBoxAscent'], ascent);
      fontDescent = _asDouble(metrics['fontBoundingBoxDescent'], descent);
    }

    final double dy = _baselineShift(fontAscent, fontDescent);
    final double dx = _alignShift(width);
    return Context2dTextMetrics(
      width,
      actualBoundingBoxAscent: ascent - dy,
      actualBoundingBoxDescent: descent + dy,
      fontBoundingBoxAscent: fontAscent - dy,
      fontBoundingBoxDescent: fontDescent + dy,
      actualBoundingBoxLeft: -dx,
      actualBoundingBoxRight: width + dx,
      emHeightAscent: fontAscent - dy,
      emHeightDescent: fontDescent + dy,
      hangingBaseline: fontAscent * 0.8 - dy,
      alphabeticBaseline: -dy,
      ideographicBaseline: -fontDescent - dy,
    );
  }

  // ---- Transformations ----

  /// Scales the current transform.
  void scale(double scaleWidth, double scaleHeight) {
    _checkFinite('scale', <double>[scaleWidth, scaleHeight]);
    _ctx.transform =
        _ctx.transform.multiply(PdfMatrix(scaleWidth, 0, 0, scaleHeight, 0, 0));
  }

  /// Rotates the current transform (radians, clockwise on screen).
  void rotate(double angle) {
    _checkFinite('rotate', <double>[angle]);
    final PdfMatrix m =
        PdfMatrix(cos(angle), sin(angle), -sin(angle), cos(angle), 0, 0);
    _ctx.transform = _ctx.transform.multiply(m);
  }

  /// Translates the current transform.
  void translate(double x, double y) {
    _checkFinite('translate', <double>[x, y]);
    _ctx.transform = _ctx.transform.multiply(PdfMatrix(1, 0, 0, 1, x, y));
  }

  /// Multiplies the current transform by `[a b c d e f]`.
  void transform(double a, double b, double c, double d, double e, double f) {
    _checkFinite('transform', <double>[a, b, c, d, e, f]);
    _ctx.transform = _ctx.transform.multiply(PdfMatrix(a, b, c, d, e, f));
  }

  /// Replaces the current transform.
  ///
  /// Accepts either six numbers (missing/NaN values default to the identity,
  /// as in the JS plugin) or a single [PdfMatrix].
  void setTransform([Object? a, num? b, num? c, num? d, num? e, num? f]) {
    if (a is PdfMatrix) {
      _ctx.transform = a.clone();
      return;
    }
    double value(Object? v, double fallback) {
      if (v is num && !v.isNaN) return v.toDouble();
      return fallback;
    }

    _ctx.transform = PdfMatrix(value(a, 1), value(b, 0), value(c, 0),
        value(d, 1), value(e, 0), value(f, 0));
  }

  /// Resets the current transform to the identity.
  void resetTransform() => _ctx.transform = PdfMatrix();

  /// Returns a copy of the current transform.
  PdfMatrix getTransform() => _ctx.transform.clone();

  /// Alias of [setTransform] with explicit values (kept for compatibility).
  void setTransformValues(
          double a, double b, double c, double d, double e, double f) =>
      setTransform(a, b, c, d, e, f);

  /// Alias of [transform] (kept for compatibility).
  void applyTransform(
          double a, double b, double c, double d, double e, double f) =>
      transform(a, b, c, d, e, f);

  // ---- Save/Restore ----

  /// Pushes the drawing state (styles, transform, clip, paints, ...).
  ///
  /// As in jsPDF, a `q` operator is written on every page of the document
  /// (even when [doStackPush] is false).
  void save([bool doStackPush = true]) {
    if (_jsDoc != null) _jsSave();
    if (!doStackPush) return;
    _ctx.fontSize ??= _fontSizePt;
    _ctxStack.add(_ctx);
    _ctx = ContextLayer(from: _ctx);
  }

  /// Pops the drawing state.
  ///
  /// The current path, the current point and the text auto paging offset
  /// are not part of the drawing state and survive the restore (HTML canvas
  /// semantics).
  ///
  /// As in jsPDF, a `Q` operator is written on every page of the document
  /// and the restored styles are written again.
  void restore([bool doStackPop = true]) {
    if (_jsDoc != null) _jsRestore();
    if (!doStackPop || _ctxStack.isEmpty) return;
    final List<Map<String, dynamic>> currentPath = _ctx.path;
    final PdfPoint lastPoint = _ctx.lastPoint;
    final double offset = _ctx.prevPageLastElemOffset;
    _ctx = _ctxStack.removeLast();
    _ctx.path = currentPath;
    _ctx.lastPoint = lastPoint;
    _ctx.prevPageLastElemOffset = offset;
    if (_jsDoc != null) _jsAfterRestore();
  }

  /// Not supported (as in the JS plugin).
  String toDataURL([String type = 'image/png', dynamic quality]) {
    throw UnsupportedError('toDataUrl not implemented.');
  }

  // ---- Image ----

  /// Draws an image.
  ///
  /// Signatures (as the HTML canvas):
  /// - `drawImage(img, dx, dy)` (natural size)
  /// - `drawImage(img, dx, dy, dWidth, dHeight)`
  /// - `drawImage(img, sx, sy, sWidth, sHeight, dx, dy, dWidth, dHeight)`
  void drawImage(dynamic img,
      [double? sx,
      double? sy,
      double? swidth,
      double? sheight,
      double? dx,
      double? dy,
      double? dwidth,
      double? dheight]) {
    double targetX;
    double targetY;
    double targetWidth;
    double targetHeight;
    bool crop = false;

    if (dx != null && dy != null) {
      if (sx == null || sy == null || swidth == null || sheight == null) {
        throw ArgumentError('drawImage requires sx, sy, sWidth and sHeight.');
      }
      targetX = dx;
      targetY = dy;
      targetWidth = dwidth ?? swidth;
      targetHeight = dheight ?? sheight;
      crop = true;
    } else if (sx != null && sy != null && swidth != null && sheight != null) {
      targetX = sx;
      targetY = sy;
      targetWidth = swidth;
      targetHeight = sheight;
    } else if (sx != null && sy != null) {
      final PdfImage? decoded = _tryDecodeImage(img);
      if (decoded == null) {
        throw ArgumentError('drawImage requires x, y, width and height.');
      }
      targetX = sx;
      targetY = sy;
      targetWidth = decoded.width.toDouble();
      targetHeight = decoded.height.toDouble();
    } else {
      throw ArgumentError('drawImage requires x, y, width and height.');
    }
    final PdfMatrix transform = _ctx.transform;
    // A "crop" of the whole source (html2canvas draws replaced elements as
    // `drawImage(img, 0, 0, naturalWidth, naturalHeight, dx, dy, dw, dh)`)
    // is the 5-argument form, which jsPDF renders with its own pipeline.
    if (crop && sx == 0 && sy == 0 && _jsDoc != null) {
      final PdfImage? natural = _naturalImageSize(img);
      if (natural != null &&
          natural.width == swidth &&
          natural.height == sheight) {
        crop = false;
      }
    }
    if (!crop &&
        swidth != null &&
        _jsDoc != null &&
        globalAlpha == 1 &&
        !_hasShadow &&
        _jsNormalComposite &&
        transform.b == 0 &&
        transform.c == 0 &&
        transform.a > 0 &&
        transform.d > 0) {
      // jsPDF `drawImage(img, x, y, width, height)`. Crops (9 arguments),
      // the natural size form (3 arguments, NaN in jsPDF), rotations and
      // reflections use the exact Dart pipeline below.
      _jsDrawImage(img, targetX, targetY, targetWidth, targetHeight);
      return;
    }
    if (globalAlpha == 0) return;

    final PdfMatrix t = _ctx.transform;
    final _Bounds bounds = _Bounds();
    for (final PdfPoint corner in <PdfPoint>[
      PdfPoint(targetX, targetY),
      PdfPoint(targetX + targetWidth, targetY),
      PdfPoint(targetX, targetY + targetHeight),
      PdfPoint(targetX + targetWidth, targetY + targetHeight),
    ]) {
      bounds.addPoint(t.applyToPoint(corner));
    }

    final List<dynamic> cropArgs =
        crop ? <dynamic>[null, sx, sy, swidth, sheight] : const <dynamic>[];

    raster.RasterPath imageShadowShape(double tolerance) {
      final raster.RasterPath rectPath = raster.RasterPath()
        ..addRect(targetX, targetY, targetWidth, targetHeight);
      return rectPath.transformed(t.a, t.b, t.c, t.d, t.e, t.f);
    }

    _forEachTarget(bounds, (_PageTarget target) {
      final PdfMatrix page = _pageMatrix(target);
      if (_hasShadow && !_rasterShadow(target, imageShadowShape)) {
        final PdfMatrix shadowMatrix = _shadowShift().multiply(page);
        _paintBlock(
          target,
          page,
          _ResolvedPaint(
              color: getRGBA(shadowColor),
              alpha: getRGBA(shadowColor).a * globalAlpha),
          blend: true,
          body: () => <String>[
            ..._pathOperators(
                _temporaryRectPath(targetX, targetY, targetWidth, targetHeight),
                shadowMatrix),
            'f',
          ],
          fill: true,
        );
      }
      _composite(target, () {
        _emitRaw(_blockPrefix(target, page).join('\n'));
        try {
          _emitGraphicsState(fillAlpha: globalAlpha, blend: true);
          final bool axisAligned = t.b == 0 && t.c == 0 && t.a > 0 && t.d > 0;
          if (axisAligned) {
            final PdfPoint p = t.applyToPoint(PdfPoint(targetX, targetY));
            _callPdf('addImage', <dynamic>[
              img,
              p.x + target.shiftX,
              p.y + target.shiftY,
              targetWidth * t.a,
              targetHeight * t.d,
              ...cropArgs,
            ]);
          } else {
            final double k = _k;
            final PdfMatrix m = page
                .multiply(t)
                .multiply(PdfMatrix(1, 0, 0, 1, targetX, targetY))
                .multiply(PdfMatrix(1 / k, 0, 0, -1 / k, 0, 0));
            _emitRaw('${_pdfMatrix(m)} cm');
            _callPdf('addImage', <dynamic>[
              img,
              0.0,
              _currentPageHeightUnits(),
              targetWidth,
              targetHeight,
              ...cropArgs,
            ]);
          }
        } finally {
          _emitRaw('Q');
        }
      });
    });
  }

  // ---- Gradients / patterns ----

  /// Creates a linear gradient from (x0, y0) to (x1, y1).
  CanvasGradient createLinearGradient(
      double x0, double y0, double x1, double y1) {
    _checkFinite('createLinearGradient', <double>[x0, y0, x1, y1]);
    return CanvasGradient('linear', <double>[x0, y0, x1, y1]);
  }

  /// Creates a radial gradient between two circles.
  CanvasGradient createRadialGradient(
      double x0, double y0, double r0, double x1, double y1, double r1) {
    _checkFinite('createRadialGradient', <double>[x0, y0, r0, x1, y1, r1]);
    if (r0 < 0 || r1 < 0) {
      throw RangeError('The radii must be positive');
    }
    return CanvasGradient('radial', <double>[x0, y0, r0, x1, y1, r1]);
  }

  /// Creates an image pattern.
  ///
  /// [image] accepts what `JsPdf.addImage` accepts (bytes, data URL,
  /// base64, browser image elements on the Web). [repetition] is
  /// `'repeat'` (default for `''`/null), `'repeat-x'`, `'repeat-y'` or
  /// `'no-repeat'`. The tile size defaults to the natural image size in
  /// document units; override it with [width]/[height].
  CanvasPattern createPattern(Object image,
      [String? repetition, double? width, double? height]) {
    final String mode =
        (repetition == null || repetition.isEmpty) ? 'repeat' : repetition;
    if (!<String>['repeat', 'repeat-x', 'repeat-y', 'no-repeat']
        .contains(mode)) {
      throw ArgumentError.value(repetition, 'repetition',
          'Expected repeat, repeat-x, repeat-y or no-repeat');
    }
    final PdfImage? decoded = _tryDecodeImage(image);
    final double tileWidth = width ?? decoded?.width.toDouble() ?? 0;
    final double tileHeight = height ?? decoded?.height.toDouble() ?? 0;
    if (tileWidth <= 0 || tileHeight <= 0) {
      throw ArgumentError(
          'createPattern could not determine the image size; pass width '
          'and height explicitly.');
    }
    final CanvasPattern pattern =
        CanvasPattern(image, mode, tileWidth, tileHeight);
    _patternImages[pattern] = decoded;
    return pattern;
  }

  final Expando<PdfImage> _patternImages = Expando<PdfImage>();
  final Expando<({int generation, int id})> _patternImageObjects =
      Expando<({int generation, int id})>();

  // ---- Auto paging ----

  bool get _isAutoPaging {
    final dynamic value = autoPaging;
    if (value == null || value == false) return false;
    if (value is String) return value.isNotEmpty;
    if (value is num) return value != 0;
    return true;
  }

  bool get _hasMargins =>
      margin[0] > 0 || margin[1] > 0 || margin[2] > 0 || margin[3] > 0;

  /// Returns the one-based page number of the vertical position [y]
  /// (port of `setPageByYPosition`, which only honours manual
  /// [pageBreaks] when [pageWrapYEnabled] is true).
  int pageNumberByYPosition(double y) {
    if (!pageWrapYEnabled) return _currentPageNumber;
    final double wrap = _effectivePageWrapY;
    lastBreak = 0;
    int manualBreaks = 0;
    int autoBreaks = 0;
    for (final double pageBreak in pageBreaks) {
      if (y >= pageBreak) {
        manualBreaks++;
        if (lastBreak == 0) autoBreaks++;
        final double space = pageBreak - lastBreak;
        lastBreak = pageBreak;
        autoBreaks += (space / wrap).floor();
      }
    }
    if (lastBreak == 0) {
      autoBreaks += (y / wrap).floor() + 1;
    }
    return autoBreaks + manualBreaks;
  }

  /// Returns the pages touched by a path element (port of
  /// `getPagesByPath`), adding pages to the document when needed.
  ///
  /// [element] uses the path element format (`type`, `x`, `y`, ...);
  /// `rect` elements use `x`, `y`, `w`, `h`.
  List<int> getPagesByPath(Map<String, dynamic> element,
      [double? pageWrapX, double? pageWrapY]) {
    final double wrapY = pageWrapY ?? _effectivePageWrapY;
    final double yOffset = posY + _ctx.prevPageLastElemOffset;
    int pageOf(double y) => max(1, ((y + yOffset) / wrapY).floor() + 1);
    final List<int> result = <int>[];
    switch (element['type']) {
      case 'arc':
        final double y = _num(element, 'y');
        final double r = _num(element, 'radius');
        result
          ..add(pageOf(y - r))
          ..add(pageOf(y + r));
        break;
      case 'qct':
        final PdfRectangle box = _quadraticCurveBoundary(
            _ctx.lastPoint.x,
            _ctx.lastPoint.y,
            _num(element, 'x1'),
            _num(element, 'y1'),
            _num(element, 'x'),
            _num(element, 'y'));
        result
          ..add(pageOf(box.y))
          ..add(pageOf(box.y + box.h));
        break;
      case 'bct':
        final PdfRectangle box = _bezierCurveBoundary(
            _ctx.lastPoint.x,
            _ctx.lastPoint.y,
            _num(element, 'x1'),
            _num(element, 'y1'),
            _num(element, 'x2'),
            _num(element, 'y2'),
            _num(element, 'x'),
            _num(element, 'y'));
        result
          ..add(pageOf(box.y))
          ..add(pageOf(box.y + box.h));
        break;
      case 'rect':
        final double y = _num(element, 'y');
        result
          ..add(pageOf(y))
          ..add(pageOf(y + _num(element, 'h')));
        break;
      default:
        result.add(pageOf(_num(element, 'y')));
    }
    for (final int page in result) {
      while (_numberOfPages() < page) {
        _addPage();
      }
    }
    return result;
  }

  double get _effectivePageWrapY =>
      pageWrapY ?? (_currentPageHeightUnits() - margin[0] - margin[2]);

  /// Runs [draw] once per page touched by [bounds] (device coordinates).
  void _forEachTarget(_Bounds bounds, void Function(_PageTarget target) draw) {
    if (!_isAutoPaging) {
      draw(_PageTarget(null, posX, posY, false));
      return;
    }
    if (bounds.isEmpty) return;
    final List<int> pages = <int>[
      ...getPagesByPath(<String, dynamic>{
        'type': 'rect',
        'x': bounds.minX,
        'y': bounds.minY,
        'w': bounds.maxX - bounds.minX,
        'h': bounds.maxY - bounds.minY,
      }),
    ]..sort();
    final int first = pages.first;
    final int last = pages.last;
    for (int k = first; k <= last; k++) {
      _setPage(k);
      draw(_targetForPage(k, first, last));
    }
  }

  _PageTarget _targetForPage(int k, int first, int last) {
    final double height = _pageHeightUnits(k);
    final double topMargin = k == 1 ? posY + margin[0] : margin[0];
    final double firstPageHeight = height - posY - margin[0] - margin[2];
    final double pageHeightMinusMargins = height - margin[0] - margin[2];
    final double previousPageHeightSum =
        k == 1 ? 0 : firstPageHeight + (k - 2) * pageHeightMinusMargins;
    return _PageTarget(
      k,
      posX + margin[3],
      -previousPageHeightSum + topMargin + _ctx.prevPageLastElemOffset,
      last > first && _hasMargins,
    );
  }

  // ---- Private: paths ----

  bool get _hasCurrentPoint => path.isNotEmpty && path.last['type'] != 'begin';

  PdfPoint? _subpathStart() {
    for (int i = path.length - 1; i >= 0; i--) {
      if (path[i]['type'] == 'mt') return _elementPoint(path[i]);
    }
    return null;
  }

  void _pushPoint(String type, PdfPoint pt) {
    path.add(<String, dynamic>{'type': type, 'x': pt.x, 'y': pt.y});
    _ctx.lastPoint = PdfPoint(pt.x, pt.y);
  }

  void _pushCubic(PdfPoint cp1, PdfPoint cp2, PdfPoint end) {
    path.add(<String, dynamic>{
      'type': 'bct',
      'x1': cp1.x,
      'y1': cp1.y,
      'x2': cp2.x,
      'y2': cp2.y,
      'x': end.x,
      'y': end.y,
    });
    _ctx.lastPoint = PdfPoint(end.x, end.y);
  }

  void _addEllipse(double x, double y, double rx, double ry, double rotation,
      double startAngle, double endAngle, bool counterclockwise) {
    final ({PdfPoint start, List<_Cubic> curves}) arc = _ellipseArcCurves(
      cx: x,
      cy: y,
      rx: rx,
      ry: ry,
      rotation: rotation,
      startAngle: startAngle,
      sweep: _arcSweep(startAngle, endAngle, counterclockwise),
      matrix: _ctx.transform,
    );
    _pushPoint(_hasCurrentPoint ? 'lt' : 'mt', arc.start);
    for (final _Cubic c in arc.curves) {
      _pushCubic(c.cp1, c.cp2, c.end);
    }
  }

  List<Map<String, dynamic>> _temporaryRectPath(
      double x, double y, double w, double h) {
    final List<Map<String, dynamic>> savedPath = path;
    final PdfPoint savedLastPoint = _ctx.lastPoint;
    path = <Map<String, dynamic>>[
      <String, dynamic>{'type': 'begin'}
    ];
    rect(x, y, w, h);
    final List<Map<String, dynamic>> result = path;
    path = savedPath;
    _ctx.lastPoint = savedLastPoint;
    return result;
  }

  static List<Map<String, dynamic>> _copyPath(
          List<Map<String, dynamic>> source) =>
      <Map<String, dynamic>>[
        for (final Map<String, dynamic> element in source)
          Map<String, dynamic>.from(element),
      ];

  _Bounds _pathBounds(List<Map<String, dynamic>> source) {
    final _Bounds bounds = _Bounds();
    PdfPoint? current;
    for (final Map<String, dynamic> element in source) {
      switch (element['type']) {
        case 'mt':
        case 'lt':
          current = _elementPoint(element);
          bounds.addPoint(current);
          break;
        case 'qct':
          final PdfPoint end = _elementPoint(element);
          final PdfPoint start =
              current ?? PdfPoint(_num(element, 'x1'), _num(element, 'y1'));
          final PdfRectangle box = _quadraticCurveBoundary(start.x, start.y,
              _num(element, 'x1'), _num(element, 'y1'), end.x, end.y);
          bounds
            ..add(box.x, box.y)
            ..add(box.x + box.w, box.y + box.h);
          current = end;
          break;
        case 'bct':
          final PdfPoint end = _elementPoint(element);
          final PdfPoint start =
              current ?? PdfPoint(_num(element, 'x1'), _num(element, 'y1'));
          final PdfRectangle box = _bezierCurveBoundary(
              start.x,
              start.y,
              _num(element, 'x1'),
              _num(element, 'y1'),
              _num(element, 'x2'),
              _num(element, 'y2'),
              end.x,
              end.y);
          bounds
            ..add(box.x, box.y)
            ..add(box.x + box.w, box.y + box.h);
          current = end;
          break;
        case 'arc':
          final double r = _num(element, 'radius');
          bounds
            ..add(_num(element, 'x') - r, _num(element, 'y') - r)
            ..add(_num(element, 'x') + r, _num(element, 'y') + r);
          break;
      }
    }
    return bounds;
  }

  /// Converts path elements to PDF path operators through [toOut].
  ///
  /// Dangling `moveTo`s are dropped and an explicit `m` is emitted after
  /// each `h` when the subpath continues.
  List<String> _pathOperators(
      List<Map<String, dynamic>> source, PdfMatrix toOut) {
    final List<String> operators = <String>[];
    PdfPoint? current;
    PdfPoint? subpathStart;
    String? pendingMove;
    bool subpathHasSegments = false;

    String pt(PdfPoint p) {
      final PdfPoint o = toOut.applyToPoint(p);
      return '${_Fmt.num4(o.x)} ${_Fmt.num4(o.y)}';
    }

    void flush() {
      if (pendingMove != null) {
        operators.add(pendingMove!);
        pendingMove = null;
      }
    }

    void moveTo(PdfPoint p) {
      pendingMove = '${pt(p)} m';
      current = p;
      subpathStart = p;
      subpathHasSegments = false;
    }

    void cubic(PdfPoint c1, PdfPoint c2, PdfPoint end) {
      flush();
      operators.add('${pt(c1)} ${pt(c2)} ${pt(end)} c');
      current = end;
      subpathHasSegments = true;
    }

    for (final Map<String, dynamic> element in source) {
      switch (element['type'] as String?) {
        case 'mt':
          moveTo(_elementPoint(element));
          break;
        case 'lt':
          final PdfPoint p = _elementPoint(element);
          if (current == null) {
            moveTo(p);
            break;
          }
          flush();
          operators.add('${pt(p)} l');
          current = p;
          subpathHasSegments = true;
          break;
        case 'bct':
          final PdfPoint c1 =
              PdfPoint(_num(element, 'x1'), _num(element, 'y1'));
          if (current == null) moveTo(c1);
          cubic(c1, PdfPoint(_num(element, 'x2'), _num(element, 'y2')),
              _elementPoint(element));
          break;
        case 'qct':
          final PdfPoint control =
              PdfPoint(_num(element, 'x1'), _num(element, 'y1'));
          final PdfPoint end = _elementPoint(element);
          if (current == null) moveTo(control);
          final PdfPoint start = current!;
          cubic(
            PdfPoint(start.x + (control.x - start.x) * 2 / 3,
                start.y + (control.y - start.y) * 2 / 3),
            PdfPoint(end.x + (control.x - end.x) * 2 / 3,
                end.y + (control.y - end.y) * 2 / 3),
            end,
          );
          break;
        case 'arc':
          final ({PdfPoint start, List<_Cubic> curves}) arc =
              _legacyArcCurves(element);
          if (current == null) {
            moveTo(arc.start);
          } else {
            flush();
            operators.add('${pt(arc.start)} l');
            current = arc.start;
            subpathHasSegments = true;
          }
          for (final _Cubic c in arc.curves) {
            cubic(c.cp1, c.cp2, c.end);
          }
          break;
        case 'close':
          if (current == null) break;
          if (subpathHasSegments && pendingMove == null) {
            operators.add('h');
          }
          if (subpathStart != null) moveTo(subpathStart!);
          break;
      }
    }
    return operators;
  }

  // ---- Private: painting ----

  bool get _hasShadow {
    final RGBAColor color = getRGBA(shadowColor);
    return color.a > 0 &&
        (shadowBlur > 0 || shadowOffsetX != 0 || shadowOffsetY != 0);
  }

  /// Translation (in PDF points) of the shadow offsets.
  PdfMatrix _shadowShift() {
    final double k = _k;
    return PdfMatrix(1, 0, 0, 1, shadowOffsetX * k, -shadowOffsetY * k);
  }

  // ---- Private: blurred (rasterized) shadows ----

  /// Whether the target can draw RGBA shadow images.
  bool get _canDrawRasterShadow {
    if (_doc != null) return true;
    try {
      _pdfMethod(pdf, 'addImageFromRGBA');
      return true;
    } on NoSuchMethodError {
      return false;
    }
  }

  /// Alpha of the shape's own paint, which scales its shadow (canvas
  /// shadows are computed from the drawn image). Gradients and patterns
  /// count as opaque.
  double _shadowSourceAlpha({required bool stroke}) {
    final Object? paint = stroke ? _ctx.strokePaint : _ctx.fillPaint;
    if (paint != null) return 1;
    return stroke ? _ctx.strokeOpacity : _ctx.fillOpacity;
  }

  /// Device-space fill path of a path (fill) or of its stroke outline.
  raster.RasterPath _shadowPathShape(List<Map<String, dynamic>> source,
      {required bool stroke, required double tolerance}) {
    final raster.RasterPath device = _rasterPathOf(source);
    if (!stroke) return device;
    final PdfMatrix t = _ctx.transform;
    final List<double> dash = getLineDash();
    if (_isConformal(t)) {
      final double s = sqrt((t.a * t.d - t.b * t.c).abs());
      return raster.strokeToPath(device,
          lineWidth: lineWidth * s,
          lineCap: lineCap,
          lineJoin: lineJoin,
          miterLimit: miterLimit,
          dash: <double>[for (final double d in dash) d * s],
          dashOffset: lineDashOffset * s,
          tolerance: tolerance);
    }
    final double det = t.a * t.d - t.b * t.c;
    if (det.abs() < 1e-12) return raster.RasterPath();
    final PdfMatrix inv = t.inversed();
    final raster.RasterPath user =
        device.transformed(inv.a, inv.b, inv.c, inv.d, inv.e, inv.f);
    return _strokeUserPath(user, t, tolerance);
  }

  /// Strokes a user-space path with the current line style and maps the
  /// outline to device space through [t] (exact under any affine matrix).
  raster.RasterPath _strokeUserPath(
      raster.RasterPath user, PdfMatrix t, double tolerance) {
    final double maxScale =
        max(1e-9, max(t.a.abs() + t.c.abs(), t.b.abs() + t.d.abs()));
    final raster.RasterPath outline = raster.strokeToPath(user,
        lineWidth: lineWidth,
        lineCap: lineCap,
        lineJoin: lineJoin,
        miterLimit: miterLimit,
        dash: getLineDash(),
        dashOffset: lineDashOffset,
        tolerance: tolerance / maxScale);
    return outline.transformed(t.a, t.b, t.c, t.d, t.e, t.f);
  }

  /// Converts Context2D path elements (device coordinates) to a
  /// [raster.RasterPath].
  raster.RasterPath _rasterPathOf(List<Map<String, dynamic>> source) {
    final raster.RasterPath out = raster.RasterPath();
    bool hasPoint = false;
    for (final Map<String, dynamic> element in source) {
      switch (element['type'] as String?) {
        case 'mt':
          out.moveTo(_num(element, 'x'), _num(element, 'y'));
          hasPoint = true;
          break;
        case 'lt':
          out.lineTo(_num(element, 'x'), _num(element, 'y'));
          hasPoint = true;
          break;
        case 'bct':
          out.cubicTo(
              _num(element, 'x1'),
              _num(element, 'y1'),
              _num(element, 'x2'),
              _num(element, 'y2'),
              _num(element, 'x'),
              _num(element, 'y'));
          hasPoint = true;
          break;
        case 'qct':
          out.quadTo(_num(element, 'x1'), _num(element, 'y1'),
              _num(element, 'x'), _num(element, 'y'));
          hasPoint = true;
          break;
        case 'arc':
          final ({PdfPoint start, List<_Cubic> curves}) arc =
              _legacyArcCurves(element);
          if (hasPoint) {
            out.lineTo(arc.start.x, arc.start.y);
          } else {
            out.moveTo(arc.start.x, arc.start.y);
          }
          for (final _Cubic c in arc.curves) {
            out.cubicTo(c.cp1.x, c.cp1.y, c.cp2.x, c.cp2.y, c.end.x, c.end.y);
          }
          hasPoint = true;
          break;
        case 'close':
          out.close();
          break;
      }
    }
    return out;
  }

  /// Draws a blurred shadow of the device-space shape built by [shape] on
  /// [target].
  ///
  /// The shape is rasterized in page space (shifted by the shadow offsets,
  /// which ignore the transform), blurred with σ = shadowBlur / 2,
  /// colorized with shadowColor (alpha × globalAlpha × [alphaFactor]) and
  /// painted as an image with a soft mask, inside the current clip and
  /// with the current composite operation.
  ///
  /// Returns false (caller draws the sharp vector shadow) when
  /// shadowBlur is 0 or the target cannot draw RGBA images.
  bool _rasterShadow(
      _PageTarget target, raster.RasterPath Function(double tolerance) shape,
      {bool evenOdd = false, double alphaFactor = 1}) {
    if (!(shadowBlur > 0) || !_canDrawRasterShadow) return false;
    final RGBAColor color = getRGBA(shadowColor);
    final double alpha = color.a * globalAlpha * alphaFactor;
    if (!(alpha > 0)) return true;
    final double k = _k;
    final double sigma = shadowBlur / 2;
    double pixelsPerPoint = _shadowResolution;
    final double sigmaPt = sigma * k;
    if (sigmaPt * pixelsPerPoint > 24) {
      pixelsPerPoint = max(24 / sigmaPt, 0.05);
    }
    double scale = pixelsPerPoint * k;
    final raster.RasterPath path = shape(0.2 / scale);
    final ({double left, double top, double right, double bottom})? box =
        path.isEmpty ? null : path.bounds();
    if (box == null) return true;

    final double dx = target.shiftX + shadowOffsetX;
    final double dy = target.shiftY + shadowOffsetY;
    final double pad = 3 * sigma + 2 / scale;
    final double pageWidth = _pageWidthUnits(target.page);
    final double pageHeight = _pageHeightUnits(target.page);
    // Only the page (plus the blur margin) can be visible; targets that
    // do not report a page size are not clamped.
    double left = box.left + dx - pad;
    double top = box.top + dy - pad;
    double right = box.right + dx + pad;
    double bottom = box.bottom + dy + pad;
    if (pageWidth > 0) {
      left = max(left, -pad);
      right = min(right, pageWidth + pad);
    }
    if (pageHeight > 0) {
      top = max(top, -pad);
      bottom = min(bottom, pageHeight + pad);
    }
    if (!(right > left) || !(bottom > top)) return true;
    const double maxPixels = 4000000;
    final double area = (right - left) * (bottom - top) * scale * scale;
    if (area > maxPixels) scale *= sqrt(maxPixels / area);

    final int x0 = (left * scale).floor();
    final int y0 = (top * scale).floor();
    final int width = (right * scale).ceil() - x0;
    final int height = (bottom * scale).ceil() - y0;
    if (width <= 0 || height <= 0) return true;
    final raster.RasterPath pixels =
        path.transformed(scale, 0, 0, scale, dx * scale - x0, dy * scale - y0);
    final Uint8List mask =
        raster.rasterizeFill(pixels, width, height, evenOdd: evenOdd);
    final Uint8List blurred =
        raster.gaussianBlurAlpha(mask, width, height, sigma * scale);
    final ({Uint8List alpha, int x, int y, int width, int height})? cropped =
        _cropAlpha(blurred, width, height, alpha);
    if (cropped == null) return true;
    final raster.RasterImage image = raster.colorizeMask(cropped.alpha,
        cropped.width, cropped.height, color.r, color.g, color.b, 1);
    _drawShadowImage(
      target,
      image,
      (x0 + cropped.x) / scale,
      (y0 + cropped.y) / scale,
      cropped.width / scale,
      cropped.height / scale,
    );
    return true;
  }

  /// Scales [mask] by [alpha] and crops it to its non-zero pixels.
  static ({Uint8List alpha, int x, int y, int width, int height})? _cropAlpha(
      Uint8List mask, int width, int height, double alpha) {
    int minX = width;
    int minY = height;
    int maxX = -1;
    int maxY = -1;
    final Uint8List scaled = Uint8List(mask.length);
    for (int y = 0; y < height; y++) {
      final int row = y * width;
      for (int x = 0; x < width; x++) {
        final int m = mask[row + x];
        if (m == 0) continue;
        final int v = (m * alpha + 0.5).floor();
        if (v == 0) continue;
        scaled[row + x] = v > 255 ? 255 : v;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
    if (maxX < 0) return null;
    final int w = maxX - minX + 1;
    final int h = maxY - minY + 1;
    final Uint8List out = Uint8List(w * h);
    for (int y = 0; y < h; y++) {
      final int from = (minY + y) * width + minX;
      out.setRange(y * w, y * w + w, scaled, from);
    }
    return (alpha: out, x: minX, y: minY, width: w, height: h);
  }

  /// Paints a shadow image at (x, y, w, h) page units of [target].
  void _drawShadowImage(_PageTarget target, raster.RasterImage image, double x,
      double y, double w, double h) {
    final PdfMatrix page = _pageMatrix(target);
    _composite(target, () {
      _emitRaw(_blockPrefix(target, page).join('\n'));
      final List<String> ops = <String>[];
      try {
        _emitGraphicsState(blend: true);
        final JsPdf? doc = _doc;
        final String? name = doc == null ? null : _shadowImageResource(image);
        if (name != null) {
          final double k = _k;
          final double pageHeight = _pageHeightUnits(target.page);
          ops
            ..add('${_Fmt.num4(w * k)} 0 0 ${_Fmt.num4(h * k)} '
                '${_Fmt.num4(x * k)} ${_Fmt.num4((pageHeight - y - h) * k)} cm')
            ..add('/$name Do');
        } else {
          _callPdf('addImageFromRGBA', <dynamic>[
            RgbaImageData(
                data: image.rgba, width: image.width, height: image.height),
            x,
            y,
            w,
            h,
          ]);
        }
      } finally {
        ops.add('Q');
        _emitRaw(ops.join('\n'));
      }
    });
  }

  /// Registers (deduplicated) a Flate-compressed image XObject with soft
  /// mask for a shadow image.
  String? _shadowImageResource(raster.RasterImage image) {
    final Uint8List rgba = image.rgba;
    int h1 = 0;
    int h2 = 7;
    for (int i = 0; i < rgba.length; i++) {
      final int v = rgba[i];
      h1 = (h1 * 31 + v) & 0x3fffffff;
      h2 = (h2 * 131 + v + i) % 1000000007;
    }
    final int width = image.width;
    final int height = image.height;
    return _registerResource(
      'XObject',
      'C2dSh',
      'shadow|${width}x$height|$h1|$h2',
      (PdfDocumentBuilder out) => _writeShadowImage(out, image),
    );
  }

  /// Writes the RGB image + `/SMask` of a shadow; returns the image id.
  static int _writeShadowImage(
      PdfDocumentBuilder out, raster.RasterImage image) {
    final int pixels = image.width * image.height;
    final Uint8List rgb = Uint8List(pixels * 3);
    final Uint8List alpha = Uint8List(pixels);
    final Uint8List rgba = image.rgba;
    for (int i = 0; i < pixels; i++) {
      rgb[i * 3] = rgba[i * 4];
      rgb[i * 3 + 1] = rgba[i * 4 + 1];
      rgb[i * 3 + 2] = rgba[i * 4 + 2];
      alpha[i] = rgba[i * 4 + 3];
    }
    final ZLibCodec codec = ZLibCodec();
    List<Map<String, String>> header(String colorSpace) =>
        <Map<String, String>>[
          <String, String>{'key': 'Type', 'value': '/XObject'},
          <String, String>{'key': 'Subtype', 'value': '/Image'},
          <String, String>{'key': 'Width', 'value': '${image.width}'},
          <String, String>{'key': 'Height', 'value': '${image.height}'},
          <String, String>{'key': 'ColorSpace', 'value': colorSpace},
          <String, String>{'key': 'BitsPerComponent', 'value': '8'},
        ];
    final int maskId = out.newObject();
    out.putStream(
      data: uint8ArrayToBinaryString(codec.encode(alpha)),
      alreadyAppliedFilters: const <String>['FlateDecode'],
      objectId: maskId,
      additionalKeyValues: header('/DeviceGray'),
    );
    out.out('endobj');
    final int id = out.newObject();
    out.putStream(
      data: uint8ArrayToBinaryString(codec.encode(rgb)),
      alreadyAppliedFilters: const <String>['FlateDecode'],
      objectId: id,
      additionalKeyValues: <Map<String, String>>[
        ...header('/DeviceRGB'),
        <String, String>{'key': 'SMask', 'value': '$maskId 0 R'},
      ],
    );
    out.out('endobj');
    return id;
  }

  /// Blurred shadow of a text run; returns false to fall back to the sharp
  /// vector text shadow.
  ///
  /// TrueType fonts are rasterized from their real glyph outlines. The
  /// standard 14 fonts have no outlines: small blurs (σ below 12% of the
  /// font size) keep the sharp vector shadow, larger ones blur per-glyph
  /// ink boxes (advance × x-height/cap-height/descender, inset and at 50%
  /// density), which is indistinguishable from the real glyph blur at that
  /// scale.
  bool _textRasterShadow(
      String text, double ax, double ay, double? maxWidth, _PageTarget target,
      {required bool stroke}) {
    if (!(shadowBlur > 0) || !_canDrawRasterShadow) return false;
    final PdfMatrix t = _ctx.transform;
    final double det = (t.a * t.d - t.b * t.c).abs();
    if (det < 1e-12) return true;
    final ({String name, String style}) font = _resolveFontSelection();
    final double fontSizeUser = _fontSizePt / _k;
    final JsPdf? doc = _doc;
    TTFFont? ttf;
    PdfFont? pdfFont;
    List<String> lines = text.split(RegExp(r'\r?\n'));
    double lineHeightFactor = _ctx.lineHeight ?? 1.15;
    if (doc != null) {
      try {
        doc
          ..setFont(font.name, fontStyle: font.style)
          ..setFontSize(_fontSizePt);
        pdfFont = doc.getFont();
        final Object? metadata = pdfFont.metadata['ttf'];
        if (metadata is TTFFont) ttf = metadata;
        lineHeightFactor = _ctx.lineHeight ?? doc.getLineHeightFactor();
        if (maxWidth != null && maxWidth > 0) {
          lines = <String>[
            for (final String line in lines)
              ...doc.splitTextToSize(line, maxWidth),
          ];
        }
      } on Object {
        return false;
      }
    }
    final raster.TrueTypeOutlineReader? reader =
        ttf == null ? null : _outlineReader(ttf);
    double density = 1;
    if (reader == null) {
      final double fontSizeDevice = fontSizeUser * sqrt(det);
      if (shadowBlur / 2 < 0.12 * fontSizeDevice) return false;
      density = 0.5;
    }
    final double leading = fontSizeUser * lineHeightFactor;

    raster.RasterPath shape(double tolerance) {
      final raster.RasterPath user = raster.RasterPath();
      for (int lineIndex = 0; lineIndex < lines.length; lineIndex++) {
        final String line = lines[lineIndex];
        final double baseline = ay + lineIndex * leading;
        if (reader != null) {
          final TTFFont font = ttf!;
          final double unitScale = fontSizeUser / font.head.unitsPerEm;
          double pen = ax;
          for (int i = 0; i < line.length; i++) {
            final int glyph = font.characterToGlyph(line.codeUnitAt(i));
            user.addPath(reader.outline(glyph), unitScale, 0, 0, -unitScale,
                pen, baseline);
            pen += font.widthOfGlyph(glyph) / 1000 * fontSizeUser;
          }
        } else {
          _addGlyphBoxes(user, line, ax, baseline, fontSizeUser, doc, pdfFont);
        }
      }
      if (stroke && reader != null) return _strokeUserPath(user, t, tolerance);
      return user.transformed(t.a, t.b, t.c, t.d, t.e, t.f);
    }

    final double paintAlpha = _shadowSourceAlpha(stroke: stroke);
    return _rasterShadow(target, shape,
        alphaFactor:
            paintAlpha * density * (stroke && reader == null ? 0.6 : 1));
  }

  static final Expando<raster.TrueTypeOutlineReader> _outlineReaders =
      Expando<raster.TrueTypeOutlineReader>();

  /// Cached outline reader of a TrueType font, or null without `glyf`.
  static raster.TrueTypeOutlineReader? _outlineReader(TTFFont font) {
    if (!font.glyf.exists) return null;
    return _outlineReaders[font] ??= raster.TrueTypeOutlineReader(
      data: font.rawData,
      glyfOffset: font.glyf.offset,
      locate: (int glyph) =>
          (offset: font.loca.indexOf(glyph), length: font.loca.lengthOf(glyph)),
    );
  }

  /// Approximate ink boxes of [line] (standard fonts have no outlines).
  void _addGlyphBoxes(raster.RasterPath out, String line, double x,
      double baseline, double size, JsPdf? doc, PdfFont? font) {
    List<double>? widths;
    if (doc != null) {
      try {
        widths = doc.getCharWidthsArray(line, font: font);
      } on Object {
        widths = null;
      }
    }
    const String ascenders = 'bdfhiklt';
    const String descenders = 'gjpqy';
    double pen = x;
    for (int i = 0; i < line.length; i++) {
      final String ch = line[i];
      final double advance =
          (widths != null && i < widths.length ? widths[i] : 0.5) * size;
      if (ch.trim().isNotEmpty) {
        final bool lower = ch.toLowerCase() == ch && ch.toUpperCase() != ch;
        double top = -0.72 * size;
        if (lower && !ascenders.contains(ch)) top = -0.52 * size;
        final double bottom = descenders.contains(ch) ? 0.21 * size : 0;
        final double inset = advance * 0.08;
        if (advance > 2 * inset) {
          out.addRect(
              pen + inset, baseline + top, advance - 2 * inset, bottom - top);
        }
      }
      pen += advance;
    }
  }

  /// Device → PDF matrix for [target] (scale factor, y flip, offsets).
  PdfMatrix _pageMatrix(_PageTarget target) {
    final double k = _k;
    final double heightPt = _pageHeightUnits(target.page) * k;
    return PdfMatrix(
        k, 0, 0, -k, target.shiftX * k, heightPt - target.shiftY * k);
  }

  /// `q`, margin clip and clip regions for a block.
  List<String> _blockPrefix(_PageTarget target, PdfMatrix page) {
    final List<String> ops = <String>['q'];
    if (target.clipMargins) {
      final double k = _k;
      final double height = _pageHeightUnits(target.page);
      final double width = _pageWidthUnits(target.page);
      ops.add('${_Fmt.num4(margin[3] * k)} '
          '${_Fmt.num4((margin[2]) * k)} '
          '${_Fmt.num4((width - margin[3] - margin[1]) * k)} '
          '${_Fmt.num4((height - margin[0] - margin[2]) * k)} re W n');
    }
    for (final Context2DClipRegion region in _ctx.clipRegions) {
      final List<String> clipOps = _pathOperators(region.path, page);
      if (clipOps.isEmpty) {
        ops.add('0 0 0 0 re W n');
      } else {
        ops
          ..addAll(clipOps)
          ..add(region.fillRule == 'evenodd' ? 'W* n' : 'W n');
      }
    }
    return ops;
  }

  /// Emits alpha (core ExtGState), blend mode and soft mask states.
  void _emitGraphicsState({
    double? fillAlpha,
    double? strokeAlpha,
    bool blend = false,
    String? softMask,
  }) {
    final double? fa = fillAlpha != null && fillAlpha < 1 ? fillAlpha : null;
    final double? sa =
        strokeAlpha != null && strokeAlpha < 1 ? strokeAlpha : null;
    if (fa != null || sa != null) {
      final GState state = GState(
        opacity: fa == null ? null : double.parse(fa.toStringAsFixed(4)),
        strokeOpacity: sa == null ? null : double.parse(sa.toStringAsFixed(4)),
      );
      final JsPdf? doc = _doc;
      if (doc != null) {
        // Always emitted: the block's `Q` restores the alpha, so the
        // document-level "active GState" cache of setGState() must not be
        // used (it would drop the alpha of the next block).
        _emitRaw('/${doc.addGState(state)} gs');
      } else {
        _callPdf('setGState', <dynamic>[state]);
      }
    }
    if (blend) {
      final String? blendName = _blendModeResource();
      if (blendName != null) _emitRaw('/$blendName gs');
    }
    if (softMask != null) _emitRaw('/$softMask gs');
  }

  /// Emits a complete `q ... Q` block for a resolved paint.
  void _paintBlock(
    _PageTarget target,
    PdfMatrix page,
    _ResolvedPaint paint, {
    required bool fill,
    required bool blend,
    required List<String> Function() body,
  }) {
    if (paint.skip) return;
    _composite(target, enabled: blend, () {
      _emitRaw(_blockPrefix(target, page).join('\n'));
      final List<String> ops = <String>[];
      try {
        _emitGraphicsState(
          fillAlpha: fill ? paint.alpha : null,
          strokeAlpha: fill ? null : paint.alpha,
          blend: blend,
          softMask: paint.softMask,
        );
        ops.addAll(body());
      } finally {
        ops.add('Q');
        _emitRaw(ops.join('\n'));
      }
    });
  }

  void _paintPath(
    List<Map<String, dynamic>> source, {
    required bool stroke,
    String fillRule = 'nonzero',
    _PaintMode mode = _PaintMode.normal,
  }) {
    final _Bounds bounds = _pathBounds(source);
    if (bounds.isEmpty) return;
    raster.RasterPath shadowShape(double tolerance) =>
        _shadowPathShape(source, stroke: stroke, tolerance: tolerance);
    _forEachTarget(bounds, (_PageTarget target) {
      if (mode == _PaintMode.normal &&
          _hasShadow &&
          !_rasterShadow(target, shadowShape,
              evenOdd: !stroke && fillRule == 'evenodd',
              alphaFactor: _shadowSourceAlpha(stroke: stroke))) {
        _emitPathBlock(source, target,
            stroke: stroke, fillRule: fillRule, mode: _PaintMode.shadow);
      }
      _emitPathBlock(source, target,
          stroke: stroke, fillRule: fillRule, mode: mode);
    });
  }

  void _emitPathBlock(
    List<Map<String, dynamic>> source,
    _PageTarget target, {
    required bool stroke,
    required String fillRule,
    required _PaintMode mode,
  }) {
    final PdfMatrix page = _pageMatrix(target);
    final PdfMatrix content =
        mode == _PaintMode.shadow ? _shadowShift().multiply(page) : page;
    final PdfMatrix t = _ctx.transform;
    final _ResolvedPaint paint = _paintFor(
      stroke: stroke,
      mode: mode,
      patternMatrix: content.multiply(t),
      page: target.page,
    );
    if (paint.skip) return;

    _paintBlock(target, page, paint,
        fill: !stroke, blend: mode != _PaintMode.clear, body: () {
      final List<String> ops = <String>[];
      PdfMatrix toOut = content;
      if (stroke) {
        double widthScale;
        if (_isConformal(t)) {
          widthScale = sqrt((t.a * t.d - t.b * t.c).abs()) * _k;
        } else {
          final double det = t.a * t.d - t.b * t.c;
          if (det.abs() < 1e-12) return ops;
          ops.add('${_pdfMatrix(content.multiply(t))} cm');
          toOut = t.inversed();
          widthScale = 1;
        }
        ops
          ..addAll(_strokeStateOperators(widthScale))
          ..add(paint.colorOperator(stroke: true));
      } else {
        ops.add(paint.colorOperator(stroke: false));
      }
      final List<String> pathOps = _pathOperators(source, toOut);
      if (pathOps.isEmpty) return <String>[];
      ops
        ..addAll(pathOps)
        ..add(stroke ? 'S' : (fillRule == 'evenodd' ? 'f*' : 'f'));
      return ops;
    });
  }

  List<String> _strokeStateOperators(double widthScale) {
    final List<String> ops = <String>[
      '${_Fmt.num4(lineWidth * widthScale)} w',
      '${_lineCapCode(lineCap)} J',
      '${_lineJoinCode(lineJoin)} j',
      '${_Fmt.num4(miterLimit)} M',
    ];
    final List<double> dash = getLineDash();
    ops.add('[${dash.map((double d) => _Fmt.num4(d * widthScale)).join(' ')}] '
        '${_Fmt.num4(lineDashOffset * widthScale)} d');
    return ops;
  }

  /// Whether [t] maps circles to circles (rotation + uniform scale, with or
  /// without reflection), so strokes can be emitted in device space.
  bool _isConformal(PdfMatrix t) {
    final double scale =
        max(1e-12, t.a.abs() + t.b.abs() + t.c.abs() + t.d.abs());
    const double eps = 1e-9;
    final bool rotation =
        ((t.a - t.d).abs() / scale < eps) && ((t.b + t.c).abs() / scale < eps);
    final bool reflection =
        ((t.a + t.d).abs() / scale < eps) && ((t.b - t.c).abs() / scale < eps);
    return rotation || reflection;
  }

  /// Resolves the paint of a fill/stroke operation.
  _ResolvedPaint _paintFor({
    required bool stroke,
    required _PaintMode mode,
    required PdfMatrix patternMatrix,
    required int? page,
  }) {
    switch (mode) {
      case _PaintMode.clear:
        return const _ResolvedPaint(
            color: RGBAColor(255, 255, 255, 1, '#ffffff'));
      case _PaintMode.shadow:
        final RGBAColor color = getRGBA(shadowColor);
        return _ResolvedPaint(color: color, alpha: color.a * globalAlpha);
      case _PaintMode.normal:
        break;
    }
    final Object? paint = stroke ? _ctx.strokePaint : _ctx.fillPaint;
    if (paint is CanvasGradient) {
      return _gradientPaint(paint, patternMatrix, page);
    }
    if (paint is CanvasPattern) {
      final String? name = _tilingPatternResource(paint, patternMatrix);
      if (name == null) {
        return _ResolvedPaint(color: getRGBA(paint), alpha: globalAlpha);
      }
      return _ResolvedPaint(pattern: name, alpha: globalAlpha);
    }
    final RGBAColor color = getRGBA(stroke ? _ctx.strokeStyle : _ctx.fillStyle);
    final double alpha =
        (stroke ? _ctx.strokeOpacity : _ctx.fillOpacity) * globalAlpha;
    if (alpha <= 0) return _ResolvedPaint.none;
    return _ResolvedPaint(color: color, alpha: alpha);
  }

  _ResolvedPaint _gradientPaint(
      CanvasGradient gradient, PdfMatrix matrix, int? page) {
    final List<CanvasColorStop> stops = gradient.normalizedStops();
    if (stops.isEmpty || gradient.isDegenerate) return _ResolvedPaint.none;
    final double firstAlpha = stops.first.rgba.a;
    final bool uniformAlpha =
        stops.every((CanvasColorStop s) => s.rgba.a == firstAlpha);
    final bool uniformColor = stops.every((CanvasColorStop s) =>
        s.rgba.r == stops.first.rgba.r &&
        s.rgba.g == stops.first.rgba.g &&
        s.rgba.b == stops.first.rgba.b);
    if (uniformAlpha && firstAlpha <= 0) return _ResolvedPaint.none;
    if (_doc == null || (uniformColor && uniformAlpha)) {
      final RGBAColor color = getRGBA(gradient);
      return _ResolvedPaint(color: color, alpha: color.a * globalAlpha);
    }
    final String type = gradient.type;
    final List<double> coords = gradient.coords;
    final String matrixKey = _pdfMatrix(matrix);
    final String? pattern = _registerResource(
      'Pattern',
      'C2dP',
      'gradient|${gradient.signature}|$matrixKey',
      (PdfDocumentBuilder out) => _writeShadingPatternObject(
          out, _writeShadingObject(out, type, coords, stops), matrix),
    );
    String? softMask;
    if (!uniformAlpha) {
      final double k = _k;
      final double widthPt = _pageWidthUnits(page) * k;
      final double heightPt = _pageHeightUnits(page) * k;
      softMask = _registerResource(
        'ExtGState',
        'C2dSM',
        'mask|${gradient.signature}|$matrixKey|$widthPt|$heightPt',
        (PdfDocumentBuilder out) => _writeAlphaMaskGState(
            out, type, coords, stops, matrix, widthPt, heightPt),
      );
    }
    return _ResolvedPaint(
      pattern: pattern,
      alpha: (uniformAlpha ? firstAlpha : 1) * globalAlpha,
      softMask: softMask,
    );
  }

  String? _tilingPatternResource(CanvasPattern pattern, PdfMatrix matrix) {
    final JsPdf? doc = _doc;
    final PdfImage? image = _patternImages[pattern];
    if (doc == null || image == null) return null;
    _ensureBuildListener(doc);
    final PdfMatrix full = matrix.multiply(pattern.transform);
    return _registerResource(
      'Pattern',
      'C2dP',
      'tiling|${identityHashCode(pattern)}|${pattern.repetition}|'
          '${pattern.width}x${pattern.height}|${_pdfMatrix(full)}',
      (PdfDocumentBuilder out) {
        final int imageId = _patternImageObject(out, pattern, image);
        return _writeTilingPatternObject(
          out,
          imageName: 'C2dIm',
          width: pattern.width,
          height: pattern.height,
          repetition: pattern.repetition,
          matrix: full,
          resources: '<< /XObject << /C2dIm $imageId 0 R >> >>',
        );
      },
    );
  }

  /// Writes (once per document build) the image XObject of a pattern.
  int _patternImageObject(
      PdfDocumentBuilder out, CanvasPattern pattern, PdfImage image) {
    final ({int generation, int id})? cached = _patternImageObjects[pattern];
    if (cached != null && cached.generation == _buildGeneration) {
      return cached.id;
    }
    final int id = _writeImageXObject(out, image);
    _patternImageObjects[pattern] = (generation: _buildGeneration, id: id);
    return id;
  }

  void _ensureBuildListener(JsPdf doc) {
    const String key = 'context2d.buildListener';
    if (doc.pluginData[key] == this) return;
    doc.pluginData[key] = this;
    doc.events.subscribe('putResources', (List<dynamic> _) {
      _buildGeneration++;
    });
  }

  String? _blendModeResource() {
    final String? blendMode =
        canvasCompositeToPdfBlendMode[globalCompositeOperation];
    if (blendMode == null || blendMode == 'Normal') return null;
    return _registerResource('ExtGState', 'C2dBM', 'blend|$blendMode',
        (PdfDocumentBuilder out) => _writeBlendModeGState(out, blendMode));
  }

  /// Registers (once per document) a named resource written by [writer].
  String? _registerResource(String category, String prefix, String cacheKey,
      int Function(PdfDocumentBuilder out) writer) {
    final JsPdf? doc = _doc;
    if (doc == null) return null;
    final Map<String, String> cache = doc.pluginData.putIfAbsent(
        'context2d.resources', () => <String, String>{}) as Map<String, String>;
    final String? existing = cache[cacheKey];
    if (existing != null && doc.hasResource(category, existing)) {
      return existing;
    }
    int counter = (doc.pluginData['context2d.resourceCounter'] as int?) ?? 0;
    String name;
    do {
      counter++;
      name = '$prefix$counter';
    } while (doc.hasResource(category, name));
    doc.pluginData['context2d.resourceCounter'] = counter;
    doc.registerResource(category, name, () => writer(doc.internal));
    cache[cacheKey] = name;
    return name;
  }

  // ---- Private: images ----

  PdfImage? _tryDecodeImage(Object? image) {
    try {
      final Uint8List? bytes = _imageBytes(image);
      if (bytes == null) return null;
      final String type = getImageFileTypeByImageData(bytes).toUpperCase();
      if (type == 'JPEG' || type == 'JPG') {
        final JpegProcessResult? result = processJpeg(data: bytes);
        if (result == null) return null;
        return PdfImage(
          data: result.data,
          width: result.width,
          height: result.height,
          colorSpace: result.colorSpace,
          bitsPerComponent: result.bitsPerComponent,
          filter: result.filter,
        );
      }
      if (type == 'PNG') {
        final PngProcessResult result =
            processPNG(bytes, compression: PngCompression.fast);
        return PdfImage(
          data: result.data,
          width: result.width,
          height: result.height,
          colorSpace: result.colorSpace,
          bitsPerComponent: result.bitsPerComponent,
          filter: result.filter,
          decodeParameters: result.decodeParameters,
          sMask: result.sMask,
          palette: result.palette == null
              ? null
              : Uint8List.fromList(result.palette!),
          transparency: result.mask,
        );
      }
      if (type == 'BMP') {
        return processBMP(bytes, 0);
      }
    } on Object {
      return null;
    }
    return null;
  }

  /// Image properties (natural size) of [image], or `null` if it cannot be
  /// decoded (jsPDF `getImageProperties`).
  PdfImage? _naturalImageSize(Object? image) {
    try {
      final Uint8List? bytes = _imageBytes(image);
      if (bytes == null) return null;
      return _jsDoc?.getImageProperties(bytes);
    } on Object {
      return null;
    }
  }

  Uint8List? _imageBytes(Object? image) {
    if (image is Uint8List) return image;
    if (image is ByteBuffer) return Uint8List.view(image);
    if (image is List<int>) return Uint8List.fromList(image);
    if (image is String) {
      final String payload = extractImageFromDataUrl(image) ?? image;
      if (validateStringAsBase64(payload)) {
        return base64.decode(payload.trim());
      }
      return null;
    }
    return browser.extractImageBytes(image);
  }

  // ---- Private: text ----

  void _putText({
    required String text,
    required double x,
    required double y,
    double? maxWidth,
    required bool stroke,
  }) {
    final Context2dTextMetrics alphabetic = _alphabeticMetrics(text);
    final double width = maxWidth != null && maxWidth < alphabetic.width
        ? maxWidth
        : alphabetic.width;
    final double ascent = alphabetic.fontBoundingBoxAscent;
    final double descent = alphabetic.fontBoundingBoxDescent;
    final double ax = x + _alignShift(width);
    final double ay = y + _baselineShift(ascent, descent);

    final PdfMatrix t = _ctx.transform;
    final _Bounds bounds = _Bounds();
    for (final PdfPoint corner in <PdfPoint>[
      PdfPoint(ax, ay - ascent),
      PdfPoint(ax + width, ay - ascent),
      PdfPoint(ax, ay + descent),
      PdfPoint(ax + width, ay + descent),
    ]) {
      bounds.addPoint(t.applyToPoint(corner));
    }
    final bool textMode = _isAutoPaging && autoPaging == 'text';

    _forEachTarget(bounds, (_PageTarget target) {
      String drawText = text;
      _PageTarget effective = target;
      if (textMode) {
        final int pageNumber = target.page ?? 1;
        final double pageHeight = _pageHeightUnits(pageNumber);
        final double pageWidth = _pageWidthUnits(pageNumber);
        final double pageBottom = pageHeight - margin[2];
        final double pageRight = pageWidth - margin[1];
        final double topMargin = pageNumber == 1 ? posY + margin[0] : margin[0];
        final double top = bounds.minY + target.shiftY;
        final double bottom = bounds.maxY + target.shiftY;
        final double left = bounds.minX + target.shiftX;
        if (bottom <= pageBottom) {
          if (top < topMargin || left > pageRight) return;
          drawText = _splitFirstLine(text, maxWidth ?? pageRight - left);
        } else {
          if (top < pageBottom) {
            _ctx.prevPageLastElemOffset += pageBottom - top;
          }
          return;
        }
        effective =
            _PageTarget(target.page, target.shiftX, target.shiftY, false);
      }
      if (_hasShadow &&
          !_textRasterShadow(drawText, ax, ay, maxWidth, effective,
              stroke: stroke)) {
        _emitTextBlock(drawText, ax, ay, width, maxWidth, effective,
            stroke: stroke, shadow: true);
      }
      _emitTextBlock(drawText, ax, ay, width, maxWidth, effective,
          stroke: stroke, shadow: false);
    });
  }

  void _emitTextBlock(
    String text,
    double ax,
    double ay,
    double width,
    double? maxWidth,
    _PageTarget target, {
    required bool stroke,
    required bool shadow,
  }) {
    final double k = _k;
    final PdfMatrix page = _pageMatrix(target);
    final PdfMatrix content = shadow ? _shadowShift().multiply(page) : page;
    final PdfMatrix t = _ctx.transform;
    final _ResolvedPaint paint = _paintFor(
      stroke: stroke,
      mode: shadow ? _PaintMode.shadow : _PaintMode.normal,
      patternMatrix: content.multiply(t),
      page: target.page,
    );
    if (paint.skip) return;

    final ({String name, String style}) font = _resolveFontSelection();
    final double fontSizePt = _fontSizePt;
    final bool simple = t.b == 0 && t.c == 0 && t.a > 0 && t.a == t.d;

    _composite(target, () {
      _emitRaw(_blockPrefix(target, page).join('\n'));
      final List<String> post = <String>[];
      try {
        _emitGraphicsState(
          fillAlpha: stroke ? null : paint.alpha,
          strokeAlpha: stroke ? paint.alpha : null,
          blend: true,
          softMask: paint.softMask,
        );
        final List<String> pre = <String>[];
        double textX;
        double textY;
        double fontSize;
        double widthScale;
        PdfMatrix? textMatrix;
        if (simple) {
          final PdfPoint p = t.applyToPoint(PdfPoint(ax, ay));
          final double shadowX = shadow ? shadowOffsetX : 0;
          final double shadowY = shadow ? shadowOffsetY : 0;
          textX = p.x + target.shiftX + shadowX;
          textY = p.y + target.shiftY + shadowY;
          fontSize = fontSizePt * t.a;
          widthScale = t.a * k;
        } else {
          textMatrix = content
              .multiply(t)
              .multiply(PdfMatrix(1, 0, 0, 1, ax, ay))
              .multiply(PdfMatrix(1 / k, 0, 0, -1 / k, 0, 0));
          pre.add('${_pdfMatrix(textMatrix)} cm');
          textX = 0;
          textY = _currentPageHeightUnits();
          fontSize = fontSizePt;
          widthScale = k;
        }
        if (stroke) {
          pre
            ..addAll(_strokeStateOperators(widthScale))
            ..add(paint.colorOperator(stroke: true))
            ..add('1 Tr');
        } else if (paint.pattern != null) {
          pre.add('7 Tr');
          if (textMatrix != null) {
            post.add('${_pdfMatrix(textMatrix.inversed())} cm');
          }
          final double widthPt = _pageWidthUnits(target.page) * k;
          final double heightPt = _pageHeightUnits(target.page) * k;
          post
            ..add(paint.colorOperator(stroke: false))
            ..add('0 0 ${_Fmt.num4(widthPt)} ${_Fmt.num4(heightPt)} re')
            ..add('f');
        } else {
          final RGBAColor c = paint.color!;
          _callPdf('setTextColor', <dynamic>[c.r, c.g, c.b]);
        }
        if (pre.isNotEmpty) _emitRaw(pre.join('\n'));

        _callPdf('setFont', <dynamic>[font.name],
            <Symbol, dynamic>{#fontStyle: font.style});
        _callPdf('setFontSize', <dynamic>[fontSize]);
        _callPdf('text', <dynamic>[
          text,
          textX,
          textY
        ], <Symbol, dynamic>{
          if (maxWidth != null) #maxWidth: maxWidth,
          if (_ctx.lineHeight != null) #lineHeightFactor: _ctx.lineHeight,
        });
      } finally {
        post.add('Q');
        _emitRaw(post.join('\n'));
      }
    });
  }

  String _splitFirstLine(String text, double maxWidth) {
    final JsPdf? doc = _doc;
    if (doc == null || maxWidth <= 0) return text;
    final ({String name, String style}) font = _resolveFontSelection();
    doc
      ..setFont(font.name, fontStyle: font.style)
      ..setFontSize(_fontSizePt);
    final List<String> lines = doc.splitTextToSize(text, maxWidth);
    return lines.isEmpty ? text : lines.first;
  }

  /// Metrics relative to the alphabetic baseline and left alignment.
  Context2dTextMetrics _alphabeticMetrics(String text) {
    final String baseline = _ctx.textBaseline;
    final String align = _ctx.textAlign;
    _ctx.textBaseline = 'alphabetic';
    _ctx.textAlign = 'left';
    try {
      return measureText(text);
    } finally {
      _ctx.textBaseline = baseline;
      _ctx.textAlign = align;
    }
  }

  /// Vertical offset (y down) from the `textBaseline` line to the
  /// alphabetic baseline, using the font ascent/descent.
  double _baselineShift(double ascent, double descent) {
    switch (_ctx.textBaseline) {
      case 'top':
        return ascent;
      case 'hanging':
        return ascent * 0.8;
      case 'middle':
        return (ascent - descent) / 2;
      case 'ideographic':
      case 'bottom':
        return -descent;
      case 'alphabetic':
      default:
        return 0;
    }
  }

  /// Horizontal offset from the alignment point to the left of the text.
  double _alignShift(double width) {
    final bool rtl = _ctx.direction == 'rtl';
    switch (_ctx.textAlign) {
      case 'right':
        return -width;
      case 'center':
        return -width / 2;
      case 'end':
        return rtl ? 0 : -width;
      case 'start':
        return rtl ? -width : 0;
      case 'left':
      default:
        return 0;
    }
  }

  /// Resolves the PDF font (name/style) for the current CSS font, using the
  /// JS algorithm (registered fonts first, then [fallbackFonts], then Times).
  ({String name, String style}) _resolveFontSelection() {
    final _ParsedCssFont? parsed = _parseCssFont(_ctx.font);
    final List<String> families = parsed == null || parsed.families.isEmpty
        ? <String>[_ctx.fontFamily ?? 'sans-serif']
        : parsed.families;
    String style = _fontStyleForPdf();
    final dynamic list = _callPdf('getFontList', const <dynamic>[]);

    // Como no jsPDF: com `fontFaces` (opção do html()), a família é
    // resolvida pelo algoritmo CSS de font matching sobre as fontes
    // registradas + as faces informadas.
    final List<dynamic>? faces = fontFaces;
    if (faces != null && faces.isNotEmpty && parsed != null) {
      final List<FontFace> all = <FontFace>[
        if (list is Map<String, List<String>>) ...fontFacesFromFontList(list),
        ...faces.whereType<FontFace>(),
      ];
      final List<FontFace> rules = <FontFace>[
        for (final String family in families)
          FontFace(family: family, style: parsed.style, weight: parsed.weight),
      ];
      try {
        final FontFaceRef? ref =
            resolveFontFace(buildFontFaceMap(all), rules).ref;
        if (ref != null) return (name: ref.name, style: ref.style);
      } on StateError {
        // Nenhuma família compatível: segue o algoritmo legado abaixo.
      }
    }
    if (list is! Map) {
      final String first = families.first.toLowerCase();
      return (name: fallbackFonts[first] ?? first, style: style);
    }

    String? lookup(String family, String fontStyle) {
      for (final dynamic key in list.keys) {
        if (key is String && key.toLowerCase() == family.toLowerCase()) {
          final dynamic styles = list[key];
          if (styles is List && styles.contains(fontStyle)) return key;
        }
      }
      return null;
    }

    String name = '';
    for (final String family in families) {
      final String? exact = lookup(family, style);
      if (exact != null) {
        name = exact;
        break;
      }
      final String? bold =
          style == 'bolditalic' ? lookup(family, 'bold') : null;
      if (bold != null) {
        name = bold;
        style = 'bold';
        continue;
      }
      final String? normal = lookup(family, 'normal');
      if (normal != null) {
        name = normal;
        style = 'normal';
        break;
      }
    }
    if (name.isEmpty) {
      for (final String family in families) {
        final String? fallback =
            fallbackFonts[family] ?? fallbackFonts[family.toLowerCase()];
        if (fallback != null) {
          name = fallback;
          break;
        }
      }
    }
    return (name: name.isEmpty ? 'Times' : name, style: style);
  }

  // ---- Private: PDF bridge ----

  /// Document scale factor (points per document unit); 1 for fakes.
  double get _k {
    final JsPdf? doc = _doc;
    if (doc != null) return doc.scaleFactor;
    try {
      final dynamic value = pdf.scaleFactor;
      if (value is num) return value.toDouble();
    } on NoSuchMethodError {
      // Not a JsPdf-like object.
    }
    return 1;
  }

  /// Points per CSS pixel of font size (document scale factor, or the CSS
  /// default 0.75 when the target does not expose one).
  double get _fontScale {
    final JsPdf? doc = _doc;
    if (doc != null) return doc.scaleFactor;
    try {
      final dynamic value = pdf.scaleFactor;
      if (value is num) return value.toDouble();
    } on NoSuchMethodError {
      // Not a JsPdf-like object.
    }
    return 72 / 96;
  }

  double get _fontSizePt {
    final double? size = _ctx.fontSize;
    if (size != null) return size;
    final _ParsedCssFont? parsed = _parseCssFont(_ctx.font);
    return (parsed?.sizePx ?? 10) * _fontScale;
  }

  int get _currentPageNumber {
    final JsPdf? doc = _doc;
    return doc?.internal.currentPage ?? 1;
  }

  double _pageHeightUnits([int? page]) {
    final JsPdf? doc = _doc;
    if (doc != null) return doc.getPageHeight(page);
    return _currentPageHeightUnits();
  }

  double _currentPageHeightUnits() {
    final dynamic height = _callPdf('getPageHeight', const <dynamic>[]);
    return height is num ? height.toDouble() : 0;
  }

  double _pageWidthUnits([int? page]) {
    final JsPdf? doc = _doc;
    if (doc != null) return doc.getPageWidth(page);
    final dynamic width = _callPdf('getPageWidth', const <dynamic>[]);
    return width is num ? width.toDouble() : 0;
  }

  int _numberOfPages() {
    final dynamic count = _callPdf('getNumberOfPages', const <dynamic>[]);
    return count is int ? count : 1;
  }

  void _setPage(int page) => _callPdf('setPage', <dynamic>[page]);

  void _addPage() {
    if (_jsDoc != null) {
      // jsPDF `addPage`: the styles are written again on the new page.
      _jsAddPage();
      return;
    }
    _callPdf('addPage', const <dynamic>[]);
  }

  void _emitRaw(String content) {
    if (content.isEmpty) return;
    final dynamic result = _callPdf('addRawContent', <dynamic>[content]);
    if (result == null) {
      _callPdf('internal.out', <dynamic>[content]);
    }
  }

  dynamic _callPdf(String method, List<dynamic> positional,
      [Map<Symbol, dynamic>? named]) {
    final dynamic target = pdf;
    try {
      final Function function = _pdfMethod(target, method);
      return Function.apply(
          function, positional, named ?? const <Symbol, dynamic>{});
    } on NoSuchMethodError {
      return null;
    }
  }

  static Function _pdfMethod(dynamic target, String method) {
    switch (method) {
      case 'addRawContent':
        return target.addRawContent as Function;
      case 'getPageHeight':
        return target.getPageHeight as Function;
      case 'getPageWidth':
        return target.getPageWidth as Function;
      case 'getNumberOfPages':
        return target.getNumberOfPages as Function;
      case 'setPage':
        return target.setPage as Function;
      case 'addPage':
        return target.addPage as Function;
      case 'getFontList':
        return target.getFontList as Function;
      case 'setTextColor':
        return target.setTextColor as Function;
      case 'setFontSize':
        return target.setFontSize as Function;
      case 'setFont':
        return target.setFont as Function;
      case 'setGState':
        return target.setGState as Function;
      case 'text':
        return target.text as Function;
      case 'addImage':
        return target.addImage as Function;
      case 'addImageFromRGBA':
        return target.addImageFromRGBA as Function;
      case 'measureTextMetrics':
        return target.measureTextMetrics as Function;
      case 'internal.out':
        return target.internal.out as Function;
    }
    throw ArgumentError.value(method, 'method');
  }

  // ---- Private: misc ----

  void _checkFinite(String method, List<double> values) {
    for (final double value in values) {
      if (value.isNaN || value.isInfinite) {
        throw ArgumentError('Invalid arguments passed to '
            'jsPDF.context2d.$method');
      }
    }
  }

  int _lineCapCode(String cap) {
    if (cap == 'round') return 1;
    if (cap == 'square') return 2;
    return 0;
  }

  int _lineJoinCode(String join) {
    if (join == 'round') return 1;
    if (join == 'bevel') return 2;
    return 0;
  }

  _ParsedCssFont? _parseCssFont(String value) {
    final RegExpMatch? sizeMatch = RegExp(
      r'(xx-small|x-small|small|medium|large|x-large|xx-large|smaller|larger|\d+(?:\.\d+)?(?:%|in|cm|mm|em|rem|ex|pt|pc|px)|\.\d+(?:%|in|cm|mm|em|rem|ex|pt|pc|px))',
      caseSensitive: false,
    ).firstMatch(value);
    if (sizeMatch == null) return null;

    final String beforeSize = value.substring(0, sizeMatch.start).toLowerCase();
    String afterSize = value.substring(sizeMatch.end).trim();
    double? lineHeight;
    if (afterSize.startsWith('/')) {
      final RegExpMatch? lh = RegExp(
              r'^/\s*(normal|\d*\.?\d+)(%|in|cm|mm|em|rem|ex|pt|pc|px)?',
              caseSensitive: false)
          .firstMatch(afterSize);
      if (lh != null) {
        afterSize = afterSize.substring(lh.end).trim();
        final String amount = lh.group(1)!;
        if (amount.toLowerCase() != 'normal') {
          final double number = double.parse(amount);
          final String? unit = lh.group(2);
          final double size = _parseCssFontSizePx(sizeMatch.group(0)!);
          if (unit == null) {
            lineHeight = number;
          } else if (unit == '%') {
            lineHeight = number / 100;
          } else if (unit == 'em') {
            lineHeight = number;
          } else if (size > 0) {
            lineHeight = _parseCssFontSizePx('$amount$unit') / size;
          }
        }
      }
    }

    final String style =
        beforeSize.contains('italic') || beforeSize.contains('oblique')
            ? 'italic'
            : 'normal';
    final RegExpMatch? weightMatch =
        RegExp(r'\b(bold(?:er)?|lighter|[1-9]00)\b').firstMatch(beforeSize);
    final String weight = weightMatch?.group(1) ?? 'normal';
    return _ParsedCssFont(
      sizePx: _parseCssFontSizePx(sizeMatch.group(0)!),
      families: _fontFamilies(afterSize),
      style: style,
      weight: weight,
      lineHeight: lineHeight,
    );
  }

  /// Converts a CSS font size to CSS pixels.
  double _parseCssFontSizePx(String value) {
    final String normalized = value.toLowerCase();
    const Map<String, double> namedSizes = <String, double>{
      'xx-small': 9,
      'x-small': 10,
      'small': 13,
      'medium': 16,
      'large': 18,
      'x-large': 24,
      'xx-large': 32,
      'smaller': 13,
      'larger': 18,
    };
    final double? named = namedSizes[normalized];
    if (named != null) return named;

    final RegExpMatch? match =
        RegExp(r'(\d*\.?\d+)(%|in|cm|mm|em|rem|ex|pt|pc|px)?')
            .firstMatch(normalized);
    if (match == null) return 10;
    final double amount = double.parse(match.group(1)!);
    switch (match.group(2)) {
      case 'pt':
        return amount * 96 / 72;
      case 'in':
        return amount * 96;
      case 'cm':
        return amount * 96 / 2.54;
      case 'mm':
        return amount * 96 / 25.4;
      case 'pc':
        return amount * 16;
      case 'em':
      case 'rem':
        return amount * 16;
      case 'ex':
        return amount * 8;
      case '%':
        return amount * 16 / 100;
      case 'px':
      default:
        return amount;
    }
  }

  /// Splits a CSS font-family list, removing quotes.
  List<String> _fontFamilies(String value) {
    final List<String> result = <String>[];
    for (final String part in value.split(',')) {
      final String cleaned =
          part.trim().replaceAll('"', '').replaceAll("'", '').trim();
      if (cleaned.isNotEmpty) result.add(cleaned);
    }
    return result.isEmpty ? <String>['sans-serif'] : result;
  }

  String _fontStyleForPdf() {
    final bool italic =
        _ctx.fontStyle == 'italic' || _ctx.fontStyle == 'oblique';
    final bool bold = _ctx.fontWeight == 'bold' ||
        _ctx.fontWeight == 'bolder' ||
        (int.tryParse(_ctx.fontWeight) ?? 400) >= 600;
    if (bold && italic) return 'bolditalic';
    if (bold) return 'bold';
    if (italic) return 'italic';
    return 'normal';
  }

  double _asDouble(dynamic value, double fallback) {
    if (value is num) return value.toDouble();
    return fallback;
  }

  /// Sets a property on this context by name.
  ///
  /// Used by [PdfCanvas.getContext] to apply `contextAttributes` entries.
  /// Unknown property names are silently ignored.
  void applyAttribute(String key, dynamic value) {
    switch (key) {
      case 'fillStyle':
        if (value is String ||
            value is CanvasGradient ||
            value is CanvasPattern) {
          fillStyle = value as Object;
        }
        break;
      case 'strokeStyle':
        if (value is String ||
            value is CanvasGradient ||
            value is CanvasPattern) {
          strokeStyle = value as Object;
        }
        break;
      case 'lineWidth':
        if (value is num) lineWidth = value.toDouble();
        break;
      case 'font':
        if (value is String) font = value;
        break;
      case 'globalAlpha':
        if (value is num) globalAlpha = value.toDouble();
        break;
      case 'globalCompositeOperation':
        if (value is String) globalCompositeOperation = value;
        break;
      case 'textAlign':
        if (value is String) textAlign = value;
        break;
      case 'textBaseline':
        if (value is String) textBaseline = value;
        break;
      case 'direction':
        if (value is String) direction = value;
        break;
      case 'lineCap':
        if (value is String) lineCap = value;
        break;
      case 'lineJoin':
        if (value is String) lineJoin = value;
        break;
      case 'miterLimit':
        if (value is num) miterLimit = value.toDouble();
        break;
      case 'lineDashOffset':
        if (value is num) lineDashOffset = value.toDouble();
        break;
      case 'ignoreClearRect':
        if (value is bool) ignoreClearRect = value;
        break;
      case 'shadowColor':
        if (value is String) shadowColor = value;
        break;
      case 'shadowBlur':
        if (value is num) shadowBlur = value.toDouble();
        break;
      case 'shadowOffsetX':
        if (value is num) shadowOffsetX = value.toDouble();
        break;
      case 'shadowOffsetY':
        if (value is num) shadowOffsetY = value.toDouble();
        break;
      case 'imageSmoothingEnabled':
        if (value is bool) imageSmoothingEnabled = value;
        break;
      case 'autoPaging':
        autoPaging = value;
        break;
      case 'posX':
        if (value is num) posX = value.toDouble();
        break;
      case 'posY':
        if (value is num) posY = value.toDouble();
        break;
      case 'margin':
        if (value is num || value is List) margin = value;
        break;
      case 'pageWrapXEnabled':
        // JavaScript `Boolean(value)`.
        pageWrapXEnabled = value != null && value != false && value != 0;
        break;
      case 'pageWrapYEnabled':
        pageWrapYEnabled = value != null && value != false && value != 0;
        break;
      case 'pageWrapX':
        if (value is num) pageWrapX = value.toDouble();
        break;
      case 'pageWrapY':
        if (value is num) pageWrapY = value.toDouble();
        break;
      case 'lastBreak':
        if (value is num) lastBreak = value.toDouble();
        break;
      case 'pageBreaks':
        if (value is List) {
          pageBreaks = <double>[
            for (final dynamic b in value)
              if (b is num) b.toDouble(),
          ];
        }
        break;
      case 'lineDash':
        if (value is List) {
          lineDash = <double>[
            for (final dynamic d in value)
              if (d is num) d.toDouble(),
          ];
        }
        break;
      case 'fontFaces':
        if (value is List?) fontFaces = value;
        break;
    }
  }
}

/// Writes an image XObject (and its soft mask) for a pattern tile.
int _writeImageXObject(PdfDocumentBuilder out, PdfImage image) {
  int? sMaskId;
  if (image.sMask != null) {
    sMaskId = out.newObject();
    out.out('<<');
    out.out('/Type /XObject');
    out.out('/Subtype /Image');
    out.out('/Width ${image.width}');
    out.out('/Height ${image.height}');
    out.out('/ColorSpace /DeviceGray');
    out.out('/BitsPerComponent ${image.bitsPerComponent}');
    if (image.filter != null) {
      out.out('/Filter /${image.filter}');
      if (image.decodeParameters != null) {
        out.out('/DecodeParms <<${image.decodeParameters}>>');
      }
    }
    out.out('/Length ${image.sMask!.length}');
    out.out('>>');
    out.out('stream');
    out.out(uint8ArrayToBinaryString(image.sMask!));
    out.out('endstream');
    out.out('endobj');
  }
  String colorSpace = '/${image.colorSpace}';
  if (image.colorSpace == ColorSpaces.indexed && image.palette != null) {
    final int maxIndex = (image.palette!.length ~/ 3) - 1;
    final String paletteHex = image.palette!
        .map((int value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    colorSpace = '[/Indexed /DeviceRGB $maxIndex <$paletteHex>]';
  }
  final int id = out.newObject();
  out.out('<<');
  out.out('/Type /XObject');
  out.out('/Subtype /Image');
  out.out('/Width ${image.width}');
  out.out('/Height ${image.height}');
  out.out('/ColorSpace $colorSpace');
  out.out('/BitsPerComponent ${image.bitsPerComponent}');
  if (image.filter != null) out.out('/Filter /${image.filter}');
  if (image.decodeParameters != null) {
    out.out('/DecodeParms <<${image.decodeParameters}>>');
  }
  if (image.transparency != null && image.transparency!.isNotEmpty) {
    out.out('/Mask [${image.transparency!.join(' ')}]');
  }
  if (sMaskId != null) out.out('/SMask $sMaskId 0 R');
  out.out('/Length ${image.data.length}');
  out.out('>>');
  out.out('stream');
  out.out(uint8ArrayToBinaryString(image.data));
  out.out('endstream');
  out.out('endobj');
  return id;
}
