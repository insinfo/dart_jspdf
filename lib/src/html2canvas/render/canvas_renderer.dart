/// Canvas renderer — port of html2canvas `render/canvas/canvas-renderer.ts`
/// that paints onto jsPDF's [Context2D] (i.e. directly into the PDF) instead
/// of an `HTMLCanvasElement`.
///
/// Differences from upstream, forced by the PDF target:
/// * `createPattern` is not used: background images are tiled with
///   `drawImage` (cropped at the painting area) and gradients are drawn
///   with `createLinearGradient`/`createRadialGradient` when the
///   [Context2D] returns a gradient object, otherwise approximated with
///   clipped solid strips/rings.
/// * Canvas shadows are not available: `box-shadow` (outset, no blur
///   emulation) is painted as an offset shape behind the element and
///   `text-shadow` as offset text; inset shadows are skipped.
/// * Effects use [Context2D.transform] / `save` / `restore` / `clip`.
///
/// Pure Dart: works on the VM with hand-built containers (tests) and on the
/// Web with containers produced by the DOM parser.
library;

import 'dart:math' as math;

import '../../modules/context2d.dart';
import '../core.dart';
import '../css/counter.dart';
import '../css/declaration.dart';
import '../css/tokenizer.dart';
import '../css/types.dart';
import '../dom/containers.dart';
import 'background.dart';
import 'font_metrics.dart';
import 'paths.dart';
import 'stacking_context.dart';

/// Render configuration (port of `RenderConfigurations`).
class RenderConfigurations {
  /// Scale applied before painting (`pdf width / windowWidth` in jsPDF).
  final double scale;

  /// Crop x (document coordinates of the rendered area).
  final double x;

  /// Crop y.
  final double y;

  /// Rendered width (CSS px).
  final double width;

  /// Rendered height (CSS px).
  final double height;

  /// Background color painted first, or `null`.
  final Color? backgroundColor;

  /// Creates a configuration.
  const RenderConfigurations({
    this.scale = 1,
    this.x = 0,
    this.y = 0,
    required this.width,
    required this.height,
    this.backgroundColor,
  });
}

/// Number of strips/rings used to approximate gradients when the target
/// context has no native gradient support.
const int gradientApproximationSteps = 48;

/// Renders an [ElementContainer] tree onto a [Context2D].
class CanvasRenderer {
  /// Render context (logger, cache).
  final Html2CanvasContext context;

  /// Options.
  final RenderConfigurations options;

  /// Target context.
  final Context2D ctx;

  /// Font metrics provider.
  final FontMetricsProvider fontMetrics;

  final List<ElementEffect> _activeEffects = <ElementEffect>[];

  /// Creates the renderer and applies the initial scale/translation.
  CanvasRenderer(this.context, this.options, this.ctx,
      {FontMetricsProvider? fontMetrics})
      : fontMetrics = fontMetrics ?? EstimatedFontMetrics() {
    ctx.scale(options.scale, options.scale);
    ctx.translate(-options.x, -options.y);
    ctx.textBaseline = 'bottom';
    context.logger.debug('Canvas renderer initialized '
        '(${options.width}x${options.height}) with scale ${options.scale}');
  }

  // ---------------------------------------------------------------------
  // Effects
  // ---------------------------------------------------------------------

  /// Replaces the active effects by [effects].
  void applyEffects(List<ElementEffect> effects) {
    while (_activeEffects.isNotEmpty) {
      popEffect();
    }
    for (final ElementEffect effect in effects) {
      applyEffect(effect);
    }
  }

  /// Pushes [effect].
  void applyEffect(ElementEffect effect) {
    ctx.save();
    switch (effect) {
      case OpacityEffect():
        ctx.globalAlpha = effect.opacity;
        break;
      case TransformEffect():
        ctx.translate(effect.offsetX, effect.offsetY);
        final CssMatrix m = effect.matrix;
        ctx.transform(m[0], m[1], m[2], m[3], m[4], m[5]);
        ctx.translate(-effect.offsetX, -effect.offsetY);
        break;
      case ClipEffect():
        path(effect.path);
        ctx.clip();
        break;
    }
    _activeEffects.add(effect);
  }

  /// Pops the last effect.
  void popEffect() {
    _activeEffects.removeLast();
    ctx.restore();
  }

  // ---------------------------------------------------------------------
  // Stack / node rendering
  // ---------------------------------------------------------------------

  /// Renders [stack] if visible.
  Future<void> renderStack(StackingContext stack) async {
    if (stack.element.container.styles.isVisible()) {
      await renderStackContent(stack);
    }
  }

  /// Renders background, borders and content of [paint].
  Future<void> renderNode(ElementPaint paint) async {
    if (paint.container.styles.isVisible()) {
      await renderNodeBackgroundAndBorders(paint);
      await renderNodeContent(paint);
    }
  }

  /// Paints [text] honoring `letter-spacing`.
  void renderTextWithLetterSpacing(
      TextBounds text, double letterSpacing, double baseline) {
    if (letterSpacing == 0) {
      ctx.fillText(text.text, text.bounds.left, text.bounds.top + baseline);
    } else {
      double left = text.bounds.left;
      for (final String letter in segmentGraphemes(text.text)) {
        ctx.fillText(letter, left, text.bounds.top + baseline);
        left += ctx.measureText(letter).width + letterSpacing;
      }
    }
  }

  /// Returns `[font, fontFamily, fontSize]` for [styles].
  List<String> createFontStyle(CssParsedDeclaration styles) {
    final String fontVariant = styles.fontVariant
        .where((String v) => v == 'normal' || v == 'small-caps')
        .join('');
    // Computed styles always carry a family; hand-built styles may not.
    final String fontFamily =
        styles.fontFamily.isEmpty ? 'sans-serif' : styles.fontFamily.join(', ');
    final String number = _formatNumber(styles.fontSize.number);
    final String fontSize = styles.fontSize is DimensionToken
        ? '$number${(styles.fontSize as DimensionToken).unit}'
        : '${number}px';
    final String font = <String>[
      styles.fontStyle.cssName,
      fontVariant,
      _formatNumber(styles.fontWeight),
      fontSize,
      fontFamily,
    ].where((String part) => part.isNotEmpty).join(' ');
    return <String>[font, fontFamily, fontSize];
  }

  /// Renders a text node.
  Future<void> renderTextNode(
      TextContainer text, CssParsedDeclaration styles) async {
    final List<String> fontStyle = createFontStyle(styles);
    ctx.font = fontStyle[0];
    ctx.textAlign = 'left';
    ctx.textBaseline = 'alphabetic';
    final FontMetric metric =
        fontMetrics.getMetrics(fontStyle[1], fontStyle[2]);
    final double baseline = metric.baseline;
    final double middle = metric.middle;

    for (final TextBounds bounds in text.textBounds) {
      for (final PaintOrderLayer layer in styles.paintOrder) {
        switch (layer) {
          case PaintOrderLayer.fill:
            if (styles.textShadow.isNotEmpty && bounds.text.trim().isNotEmpty) {
              for (final TextShadowItem shadow in styles.textShadow.reversed) {
                if (isTransparent(shadow.color)) continue;
                ctx.fillStyle = asString(shadow.color);
                renderTextWithLetterSpacing(
                    TextBounds(
                        bounds.text,
                        bounds.bounds.add(shadow.offsetX.number,
                            shadow.offsetY.number, 0, 0)),
                    styles.letterSpacing,
                    baseline);
              }
            }
            ctx.fillStyle = asString(styles.color);
            renderTextWithLetterSpacing(bounds, styles.letterSpacing, baseline);

            if (styles.textDecorationLine.isNotEmpty) {
              ctx.fillStyle = asString(styles.textDecorationColor);
              for (final TextDecorationLine line in styles.textDecorationLine) {
                switch (line) {
                  case TextDecorationLine.underline:
                    ctx.fillRect(
                        bounds.bounds.left,
                        (bounds.bounds.top + baseline).roundToDouble(),
                        bounds.bounds.width,
                        1);
                    break;
                  case TextDecorationLine.overline:
                    ctx.fillRect(
                        bounds.bounds.left,
                        bounds.bounds.top.roundToDouble(),
                        bounds.bounds.width,
                        1);
                    break;
                  case TextDecorationLine.lineThrough:
                    ctx.fillRect(
                        bounds.bounds.left,
                        (bounds.bounds.top + middle).ceilToDouble(),
                        bounds.bounds.width,
                        1);
                    break;
                  case TextDecorationLine.blink:
                    break;
                }
              }
            }
            break;
          case PaintOrderLayer.stroke:
            if (styles.webkitTextStrokeWidth > 0 &&
                bounds.text.trim().isNotEmpty) {
              ctx.strokeStyle = asString(styles.webkitTextStrokeColor);
              ctx.lineWidth = styles.webkitTextStrokeWidth;
              ctx.lineJoin = 'miter';
              ctx.strokeText(bounds.text, bounds.bounds.left,
                  bounds.bounds.top + baseline);
            }
            ctx.lineJoin = 'miter';
            break;
          case PaintOrderLayer.markers:
            break;
        }
      }
    }
  }

  /// Draws a replaced element ([image]) into its content box.
  void renderReplacedElement(
      ReplacedElementContainer container, BoundCurves curves, Object image) {
    if (container.intrinsicWidth > 0 && container.intrinsicHeight > 0) {
      final Bounds box = contentBox(container);
      path(calculatePaddingBoxPath(curves));
      ctx.save();
      ctx.clip();
      _drawImage(image, 0, 0, container.intrinsicWidth,
          container.intrinsicHeight, box.left, box.top, box.width, box.height);
      ctx.restore();
    }
  }

  /// Renders the content (text, replaced elements, inputs, markers).
  Future<void> renderNodeContent(ElementPaint paint) async {
    applyEffects(paint.getEffects(EffectTarget.content));
    final ElementContainer container = paint.container;
    final BoundCurves curves = paint.curves;
    final CssParsedDeclaration styles = container.styles;

    for (final TextContainer child in container.textNodes) {
      await renderTextNode(child, styles);
    }

    if (container is ImageElementContainer) {
      try {
        final Html2CanvasImage? image =
            await context.cache.match(container.src);
        if (image != null) {
          renderReplacedElement(container, curves, image.source);
        }
      } catch (e) {
        context.logger.error('Error loading image ${container.src}');
      }
    }

    if (container is CanvasElementContainer) {
      renderReplacedElement(container, curves, container.canvas);
    }

    if (container is SvgElementContainer) {
      try {
        final Html2CanvasImage? image =
            await context.cache.match(container.svg);
        if (image != null) {
          renderReplacedElement(container, curves, image.source);
        }
      } catch (e) {
        context.logger.error('Error loading svg '
            '${container.svg.substring(0, math.min(255, container.svg.length))}');
      }
    }

    if (container is IFrameElementContainer && container.tree != null) {
      final ElementContainer tree = container.tree!;
      if (container.width > 0 && container.height > 0) {
        ctx.save();
        ctx.translate(container.bounds.left, container.bounds.top);
        ctx.scale(container.bounds.width / container.width,
            container.bounds.height / container.height);
        if (!isTransparent(container.backgroundColor)) {
          ctx.fillStyle = asString(container.backgroundColor);
          ctx.fillRect(0, 0, container.width, container.height);
        }
        await renderStack(parseStackingContexts(tree));
        applyEffects(const <ElementEffect>[]);
        ctx.restore();
      }
    }

    if (container is InputElementContainer) {
      final double size =
          math.min(container.bounds.width, container.bounds.height);
      final double left = container.bounds.left;
      final double top = container.bounds.top;
      if (container.type == inputCheckbox) {
        if (container.checked) {
          ctx.save();
          path(<PathSegment>[
            Vector(left + size * 0.39363, top + size * 0.79),
            Vector(left + size * 0.16, top + size * 0.5549),
            Vector(left + size * 0.27347, top + size * 0.44071),
            Vector(left + size * 0.39694, top + size * 0.5649),
            Vector(left + size * 0.72983, top + size * 0.23),
            Vector(left + size * 0.84, top + size * 0.34085),
            Vector(left + size * 0.39363, top + size * 0.79),
          ]);
          ctx.fillStyle = asString(inputColor);
          ctx.fill();
          ctx.restore();
        }
      } else if (container.type == inputRadio) {
        if (container.checked) {
          ctx.save();
          ctx.beginPath();
          ctx.arc(
              left + size / 2, top + size / 2, size / 4, 0, math.pi * 2, true);
          ctx.fillStyle = asString(inputColor);
          ctx.fill();
          ctx.restore();
        }
      }
    }

    final String? textInputValue = _textInputValue(container);
    if (textInputValue != null && textInputValue.isNotEmpty) {
      final List<String> fontStyle = createFontStyle(styles);
      final double baseline =
          fontMetrics.getMetrics(fontStyle[1], fontStyle[2]).baseline;
      ctx.font = fontStyle[0];
      ctx.fillStyle = asString(styles.color);
      ctx.textBaseline = 'alphabetic';
      ctx.textAlign = _canvasTextAlign(styles.textAlign);

      final Bounds bounds = contentBox(container);
      double x = 0;
      switch (styles.textAlign) {
        case TextAlign.center:
          x += bounds.width / 2;
          break;
        case TextAlign.right:
          x += bounds.width;
          break;
        case TextAlign.left:
          break;
      }
      final Bounds textBounds = bounds.add(x, 0, 0, -bounds.height / 2 + 1);

      ctx.save();
      path(<PathSegment>[
        Vector(bounds.left, bounds.top),
        Vector(bounds.left + bounds.width, bounds.top),
        Vector(bounds.left + bounds.width, bounds.top + bounds.height),
        Vector(bounds.left, bounds.top + bounds.height),
      ]);
      ctx.clip();
      renderTextWithLetterSpacing(TextBounds(textInputValue, textBounds),
          styles.letterSpacing, baseline);
      ctx.restore();
      ctx.textBaseline = 'alphabetic';
      ctx.textAlign = 'left';
    }

    if (containsFlag(styles.display, Display.listItem)) {
      final CssImage? listStyleImage = styles.listStyleImage;
      if (listStyleImage != null) {
        if (listStyleImage is CssUrlImage) {
          try {
            final Html2CanvasImage? image =
                await context.cache.match(listStyleImage.url);
            if (image != null) {
              _drawImage(
                  image.source,
                  0,
                  0,
                  image.width,
                  image.height,
                  container.bounds.left - (image.width + 10),
                  container.bounds.top,
                  image.width,
                  image.height);
            }
          } catch (e) {
            context.logger
                .error('Error loading list-style-image ${listStyleImage.url}');
          }
        }
      } else if (paint.listValue != null &&
          styles.listStyleType != ListStyleType.none) {
        final List<String> fontStyle = createFontStyle(styles);
        ctx.font = fontStyle[0];
        ctx.fillStyle = asString(styles.color);
        ctx.textBaseline = 'middle';
        ctx.textAlign = 'right';
        final double lineHeight =
            computeLineHeight(styles.lineHeight, styles.fontSize.number);
        final Bounds bounds = Bounds(
          container.bounds.left,
          container.bounds.top +
              getAbsoluteValue(styles.paddingTop, container.bounds.width),
          container.bounds.width,
          lineHeight / 2 + 1,
        );
        renderTextWithLetterSpacing(TextBounds(paint.listValue!, bounds),
            styles.letterSpacing, lineHeight / 2 + 2);
        ctx.textBaseline = 'bottom';
        ctx.textAlign = 'left';
      }
    }
  }

  /// Renders a stacking context in CSS painting order
  /// (https://www.w3.org/TR/css-position-3/#painting-order).
  Future<void> renderStackContent(StackingContext stack) async {
    await renderNodeBackgroundAndBorders(stack.element);
    for (final StackingContext child in stack.negativeZIndex) {
      await renderStack(child);
    }
    await renderNodeContent(stack.element);
    for (final ElementPaint child in stack.nonInlineLevel) {
      await renderNode(child);
    }
    for (final StackingContext child in stack.nonPositionedFloats) {
      await renderStack(child);
    }
    for (final StackingContext child in stack.nonPositionedInlineLevel) {
      await renderStack(child);
    }
    for (final ElementPaint child in stack.inlineLevel) {
      await renderNode(child);
    }
    for (final StackingContext child
        in stack.zeroOrAutoZIndexOrTransformedOrOpacity) {
      await renderStack(child);
    }
    for (final StackingContext child in stack.positiveZIndex) {
      await renderStack(child);
    }
  }

  // ---------------------------------------------------------------------
  // Paths
  // ---------------------------------------------------------------------

  /// Begins a new path made of [paths] and closes it.
  void path(List<PathSegment> paths) {
    ctx.beginPath();
    formatPath(paths);
    ctx.closePath();
  }

  /// Appends [paths] to the current path.
  void formatPath(List<PathSegment> paths) {
    for (int index = 0; index < paths.length; index++) {
      final PathSegment point = paths[index];
      final Vector start = point is BezierCurve ? point.start : point as Vector;
      if (index == 0) {
        ctx.moveTo(start.x, start.y);
      } else {
        ctx.lineTo(start.x, start.y);
      }
      if (point is BezierCurve) {
        ctx.bezierCurveTo(point.startControl.x, point.startControl.y,
            point.endControl.x, point.endControl.y, point.end.x, point.end.y);
      }
    }
  }

  // ---------------------------------------------------------------------
  // Backgrounds
  // ---------------------------------------------------------------------

  /// Paints the background images of [container] (last layer first).
  Future<void> renderBackgroundImage(ElementContainer container) async {
    final List<CssImage> images = container.styles.backgroundImage;
    int index = images.length - 1;
    for (final CssImage backgroundImage in images.reversed) {
      if (backgroundImage is CssUrlImage) {
        Html2CanvasImage? image;
        try {
          image = await context.cache.match(backgroundImage.url);
        } catch (e) {
          context.logger
              .error('Error loading background-image ${backgroundImage.url}');
        }
        if (image != null && image.width > 0 && image.height > 0) {
          final BackgroundRendering rendering =
              calculateBackgroundRendering(container, index, <double?>[
            image.width,
            image.height,
            image.width / image.height,
          ]);
          _renderRepeatImage(rendering, image);
        }
      } else if (backgroundImage is CssLinearGradientImage) {
        final BackgroundRendering rendering = calculateBackgroundRendering(
            container, index, const <double?>[null, null, null]);
        if (rendering.width > 0 && rendering.height > 0) {
          _renderRepeatLinearGradient(rendering, backgroundImage);
        }
      } else if (backgroundImage is CssRadialGradientImage) {
        final BackgroundRendering rendering = calculateBackgroundRendering(
            container, index, const <double?>[null, null, null]);
        _renderRadialGradient(container, rendering, backgroundImage);
      }
      index--;
    }
  }

  /// Tiles that intersect the repeat area of [rendering]:
  /// `[tileX, tileY, clipLeft, clipTop, clipRight, clipBottom]`.
  List<List<double>> _tiles(BackgroundRendering rendering) {
    final _Rect area = _Rect.ofPath(rendering.path);
    final double w = rendering.width;
    final double h = rendering.height;
    final List<List<double>> tiles = <List<double>>[];
    if (w <= 0 || h <= 0 || area.isEmpty) return tiles;
    final int i0 = ((area.left - rendering.offsetX) / w).floor();
    final int i1 = ((area.right - rendering.offsetX) / w).ceil();
    final int j0 = ((area.top - rendering.offsetY) / h).floor();
    final int j1 = ((area.bottom - rendering.offsetY) / h).ceil();
    const int maxTiles = 2500;
    if ((i1 - i0) * (j1 - j0) > maxTiles) {
      context.logger.warn('Background has too many tiles; truncating');
    }
    int count = 0;
    for (int j = j0; j < j1; j++) {
      for (int i = i0; i < i1; i++) {
        if (++count > maxTiles) return tiles;
        final double tx = rendering.offsetX + i * w;
        final double ty = rendering.offsetY + j * h;
        final double cl = math.max(tx, area.left);
        final double ct = math.max(ty, area.top);
        final double cr = math.min(tx + w, area.right);
        final double cb = math.min(ty + h, area.bottom);
        if (cr > cl && cb > ct) {
          tiles.add(<double>[tx, ty, cl, ct, cr, cb]);
        }
      }
    }
    return tiles;
  }

  void _renderRepeatImage(
      BackgroundRendering rendering, Html2CanvasImage image) {
    ctx.save();
    path(rendering.path);
    ctx.clip();
    final double sxScale = image.width / rendering.width;
    final double syScale = image.height / rendering.height;
    for (final List<double> tile in _tiles(rendering)) {
      final double tx = tile[0], ty = tile[1];
      final double cl = tile[2], ct = tile[3], cr = tile[4], cb = tile[5];
      _drawImage(
        image.source,
        (cl - tx) * sxScale,
        (ct - ty) * syScale,
        (cr - cl) * sxScale,
        (cb - ct) * syScale,
        cl,
        ct,
        cr - cl,
        cb - ct,
      );
    }
    ctx.restore();
  }

  void _renderRepeatLinearGradient(
      BackgroundRendering rendering, CssLinearGradientImage gradient) {
    final List<double> direction = calculateGradientDirection(
        gradient.angle, rendering.width, rendering.height);
    final double lineLength = direction[0];
    final double x0 = direction[1], x1 = direction[2];
    final double y0 = direction[3], y1 = direction[4];
    final List<GradientColorStop> stops =
        processColorStops(gradient.stops, lineLength);
    if (stops.isEmpty) return;

    ctx.save();
    path(rendering.path);
    ctx.clip();
    for (final List<double> tile in _tiles(rendering)) {
      final double tx = tile[0], ty = tile[1];
      final _Rect clip =
          _Rect(tile[2] - tx, tile[3] - ty, tile[4] - tx, tile[5] - ty);
      ctx.save();
      ctx.translate(tx, ty);
      final dynamic native = _nativeLinearGradient(x0, y0, x1, y1, stops);
      if (native != null) {
        _setDynamicFillStyle(native);
        ctx.fillRect(clip.left, clip.top, clip.width, clip.height);
      } else {
        _approximateLinearGradient(x0, y0, x1, y1, stops, clip);
      }
      ctx.restore();
    }
    ctx.restore();
  }

  void _renderRadialGradient(ElementContainer container,
      BackgroundRendering rendering, CssRadialGradientImage gradient) {
    final double left = rendering.offsetX;
    final double top = rendering.offsetY;
    final double width = rendering.width;
    final double height = rendering.height;
    final List<LengthPercentage> position = gradient.position.isEmpty
        ? const <LengthPercentage>[fiftyPercent]
        : gradient.position;
    final double x = getAbsoluteValue(position[0], width);
    final double y = getAbsoluteValue(position[position.length - 1], height);
    final List<double> radius = calculateRadius(gradient, x, y, width, height);
    final double rx = radius[0];
    final double ry = radius[1];
    if (!(rx > 0 && ry > 0)) return;
    final List<GradientColorStop> stops =
        processColorStops(gradient.stops, rx * 2);
    if (stops.isEmpty) return;

    final dynamic native = _nativeRadialGradient(left + x, top + y, rx, stops);
    if (native != null) {
      path(rendering.path);
      _setDynamicFillStyle(native);
      if (rx != ry) {
        final double midX =
            container.bounds.left + 0.5 * container.bounds.width;
        final double midY =
            container.bounds.top + 0.5 * container.bounds.height;
        final double f = ry / rx;
        final double invF = 1 / f;
        ctx.save();
        ctx.translate(midX, midY);
        ctx.transform(1, 0, 0, f, 0, 0);
        ctx.translate(-midX, -midY);
        ctx.fillRect(left, invF * (top - midY) + midY, width, height * invF);
        ctx.restore();
      } else {
        ctx.fill();
      }
      return;
    }

    // Approximation: concentric (elliptical) rings clipped to the area.
    final _Rect area = _Rect.ofPath(rendering.path);
    ctx.save();
    path(rendering.path);
    ctx.clip();
    _fillPolygon(area.toPolygon(), area, stops.last.color);
    const int steps = gradientApproximationSteps;
    for (int k = steps; k >= 1; k--) {
      final double t = k / steps;
      final Color color = _colorAt(stops, t);
      final List<Vector> ellipse = <Vector>[];
      const int segments = 64;
      for (int s = 0; s < segments; s++) {
        final double a = 2 * math.pi * s / segments;
        ellipse.add(Vector(
            left + x + rx * t * math.cos(a), top + y + ry * t * math.sin(a)));
      }
      _fillPolygon(ellipse, area, color);
    }
    ctx.restore();
  }

  dynamic _nativeLinearGradient(double x0, double y0, double x1, double y1,
      List<GradientColorStop> stops) {
    try {
      final dynamic gradient = ctx.createLinearGradient(x0, y0, x1, y1);
      if (gradient == null) return null;
      for (final GradientColorStop stop in stops) {
        gradient.addColorStop(stop.stop, asString(stop.color));
      }
      return gradient;
    } catch (_) {
      return null;
    }
  }

  dynamic _nativeRadialGradient(
      double cx, double cy, double r, List<GradientColorStop> stops) {
    try {
      final dynamic gradient = ctx.createRadialGradient(cx, cy, 0, cx, cy, r);
      if (gradient == null) return null;
      for (final GradientColorStop stop in stops) {
        gradient.addColorStop(stop.stop, asString(stop.color));
      }
      return gradient;
    } catch (_) {
      return null;
    }
  }

  void _setDynamicFillStyle(dynamic style) {
    final dynamic target = ctx;
    target.fillStyle = style;
  }

  void _approximateLinearGradient(double x0, double y0, double x1, double y1,
      List<GradientColorStop> stops, _Rect clip) {
    final double dx = x1 - x0;
    final double dy = y1 - y0;
    final double length = math.sqrt(dx * dx + dy * dy);
    if (length == 0) {
      _fillPolygon(clip.toPolygon(), clip, stops.last.color);
      return;
    }
    // Perpendicular extent large enough to cover the clip rect.
    final double extent = (clip.width + clip.height) * 2 + length;
    final double px = -dy / length * extent;
    final double py = dx / length * extent;
    const int steps = gradientApproximationSteps;
    // Areas before/after the gradient line take the first/last color.
    _fillPolygon(<Vector>[
      Vector(x0 + px - dx * extent / length, y0 + py - dy * extent / length),
      Vector(x0 + px, y0 + py),
      Vector(x0 - px, y0 - py),
      Vector(x0 - px - dx * extent / length, y0 - py - dy * extent / length),
    ], clip, stops.first.color);
    _fillPolygon(<Vector>[
      Vector(x1 + px, y1 + py),
      Vector(x1 + px + dx * extent / length, y1 + py + dy * extent / length),
      Vector(x1 - px + dx * extent / length, y1 - py + dy * extent / length),
      Vector(x1 - px, y1 - py),
    ], clip, stops.last.color);
    for (int i = 0; i < steps; i++) {
      final double t0 = i / steps;
      // Overlap slightly to avoid hairline gaps between strips.
      final double t1 = math.min(1, (i + 1) / steps + 0.002);
      final Color color = _colorAt(stops, (i + 0.5) / steps);
      final double ax = x0 + dx * t0, ay = y0 + dy * t0;
      final double bx = x0 + dx * t1, by = y0 + dy * t1;
      _fillPolygon(<Vector>[
        Vector(ax + px, ay + py),
        Vector(bx + px, by + py),
        Vector(bx - px, by - py),
        Vector(ax - px, ay - py),
      ], clip, color);
    }
  }

  void _fillPolygon(List<Vector> polygon, _Rect clip, Color color) {
    final List<Vector> clipped = clip.clipPolygon(polygon);
    if (clipped.length < 3 || isTransparent(color)) return;
    ctx.fillStyle = asString(color);
    ctx.beginPath();
    ctx.moveTo(clipped.first.x, clipped.first.y);
    for (int i = 1; i < clipped.length; i++) {
      ctx.lineTo(clipped[i].x, clipped[i].y);
    }
    ctx.closePath();
    ctx.fill();
  }

  // ---------------------------------------------------------------------
  // Borders
  // ---------------------------------------------------------------------

  /// Paints a solid border side.
  Future<void> renderSolidBorder(
      Color color, int side, BoundCurves curvePoints) async {
    path(parsePathForBorder(curvePoints, side));
    ctx.fillStyle = asString(color);
    ctx.fill();
  }

  /// Paints a double border side.
  Future<void> renderDoubleBorder(
      Color color, double width, int side, BoundCurves curvePoints) async {
    if (width < 3) {
      await renderSolidBorder(color, side, curvePoints);
      return;
    }
    path(parsePathForBorderDoubleOuter(curvePoints, side));
    ctx.fillStyle = asString(color);
    ctx.fill();
    path(parsePathForBorderDoubleInner(curvePoints, side));
    ctx.fill();
  }

  /// Paints background color/images, box shadows and borders of [paint].
  Future<void> renderNodeBackgroundAndBorders(ElementPaint paint) async {
    applyEffects(paint.getEffects(EffectTarget.backgroundBorders));
    final CssParsedDeclaration styles = paint.container.styles;
    final bool hasBackground = !isTransparent(styles.backgroundColor) ||
        styles.backgroundImage.isNotEmpty;

    final List<_BorderSide> borders = <_BorderSide>[
      _BorderSide(
          styles.borderTopStyle, styles.borderTopColor, styles.borderTopWidth),
      _BorderSide(styles.borderRightStyle, styles.borderRightColor,
          styles.borderRightWidth),
      _BorderSide(styles.borderBottomStyle, styles.borderBottomColor,
          styles.borderBottomWidth),
      _BorderSide(styles.borderLeftStyle, styles.borderLeftColor,
          styles.borderLeftWidth),
    ];

    final List<PathSegment> backgroundPaintingArea =
        _calculateBackgroundCurvedPaintingArea(
            getBackgroundValueForIndex(
                styles.backgroundClip, 0, BackgroundBox.borderBox),
            paint.curves);

    // Outset box shadows (no blur): painted behind the element because the
    // PDF context has no shadow/mask support.
    for (final BoxShadowItem shadow in styles.boxShadow.reversed) {
      if (shadow.inset || isTransparent(shadow.color)) continue;
      final double spread = shadow.spread.number;
      final List<PathSegment> shadowArea = transformPath(
          calculateBorderBoxPath(paint.curves),
          shadow.offsetX.number - spread,
          shadow.offsetY.number - spread,
          spread * 2,
          spread * 2);
      ctx.save();
      path(shadowArea);
      ctx.fillStyle = asString(shadow.color);
      ctx.fill();
      ctx.restore();
    }

    if (hasBackground) {
      ctx.save();
      path(backgroundPaintingArea);
      ctx.clip();
      if (!isTransparent(styles.backgroundColor)) {
        path(backgroundPaintingArea);
        ctx.fillStyle = asString(styles.backgroundColor);
        ctx.fill();
      }
      await renderBackgroundImage(paint.container);
      ctx.restore();
    }

    int side = 0;
    for (final _BorderSide border in borders) {
      if (border.style != BorderStyle.none &&
          !isTransparent(border.color) &&
          border.width > 0) {
        switch (border.style) {
          case BorderStyle.dashed:
          case BorderStyle.dotted:
            await renderDashedDottedBorder(
                border.color, border.width, side, paint.curves, border.style);
            break;
          case BorderStyle.double:
            await renderDoubleBorder(
                border.color, border.width, side, paint.curves);
            break;
          case BorderStyle.solid:
          case BorderStyle.none:
            await renderSolidBorder(border.color, side, paint.curves);
            break;
        }
      }
      side++;
    }
  }

  /// Paints a dashed or dotted border side.
  Future<void> renderDashedDottedBorder(Color color, double width, int side,
      BoundCurves curvePoints, BorderStyle style) async {
    ctx.save();
    final List<PathSegment> strokePaths =
        parsePathForBorderStroke(curvePoints, side);
    final List<PathSegment> boxPaths = parsePathForBorder(curvePoints, side);

    if (style == BorderStyle.dashed) {
      path(boxPaths);
      ctx.clip();
    }

    final PathSegment p0 = boxPaths[0];
    final PathSegment p1 = boxPaths[1];
    final double startX = p0 is BezierCurve ? p0.start.x : (p0 as Vector).x;
    final double startY = p0 is BezierCurve ? p0.start.y : (p0 as Vector).y;
    final double endX = p1 is BezierCurve ? p1.end.x : (p1 as Vector).x;
    final double endY = p1 is BezierCurve ? p1.end.y : (p1 as Vector).y;

    final double length =
        side == 0 || side == 2 ? (startX - endX).abs() : (startY - endY).abs();

    double dashLength = width < 3 ? width * 3 : width * 2;
    double spaceLength = width < 3 ? width * 2 : width;
    if (style == BorderStyle.dotted) {
      dashLength = width;
      spaceLength = width;
    }

    bool useLineDash = true;
    if (length <= dashLength * 2) {
      useLineDash = false;
    } else if (length <= dashLength * 2 + spaceLength) {
      final double multiplier = length / (2 * dashLength + spaceLength);
      dashLength *= multiplier;
      spaceLength *= multiplier;
    } else {
      final int numberOfDashes =
          ((length + spaceLength) / (dashLength + spaceLength)).floor();
      final double minSpace =
          (length - numberOfDashes * dashLength) / (numberOfDashes - 1);
      final double maxSpace =
          (length - (numberOfDashes + 1) * dashLength) / numberOfDashes;
      spaceLength = maxSpace <= 0 ||
              (spaceLength - minSpace).abs() < (spaceLength - maxSpace).abs()
          ? minSpace
          : maxSpace;
    }

    if (useLineDash) {
      if (style == BorderStyle.dotted) {
        ctx.setLineDash(<double>[0, dashLength + spaceLength]);
      } else {
        ctx.setLineDash(<double>[dashLength, spaceLength]);
      }
    }

    if (style == BorderStyle.dotted) ctx.lineCap = 'round';
    // Upstream strokes the outer edge with `width * 2 + 1.1` and relies on
    // the clip for dashed borders; PDF clipping through Context2D is not
    // guaranteed, so both styles stroke the center line with the border
    // width, which paints the same area.
    ctx.lineWidth = width;
    ctx.strokeStyle = asString(color);
    ctx.beginPath();
    formatPath(strokePaths);
    ctx.stroke();
    ctx.setLineDash(<double>[]);

    if (style == BorderStyle.dashed) {
      if (boxPaths[0] is BezierCurve) {
        final BezierCurve path1 = boxPaths[3] as BezierCurve;
        final BezierCurve path2 = boxPaths[0] as BezierCurve;
        ctx.beginPath();
        formatPath(<PathSegment>[
          Vector(path1.end.x, path1.end.y),
          Vector(path2.start.x, path2.start.y),
        ]);
        ctx.stroke();
      }
      if (boxPaths[1] is BezierCurve) {
        final BezierCurve path1 = boxPaths[1] as BezierCurve;
        final BezierCurve path2 = boxPaths[2] as BezierCurve;
        ctx.beginPath();
        formatPath(<PathSegment>[
          Vector(path1.end.x, path1.end.y),
          Vector(path2.start.x, path2.start.y),
        ]);
        ctx.stroke();
      }
    }
    ctx.restore();
  }

  /// Renders [element] (root of the tree) and returns when done.
  Future<void> render(ElementContainer element) async {
    final Color? backgroundColor = options.backgroundColor;
    if (backgroundColor != null && !isTransparent(backgroundColor)) {
      ctx.fillStyle = asString(backgroundColor);
      ctx.fillRect(options.x, options.y, options.width, options.height);
    }
    final StackingContext stack = parseStackingContexts(element);
    await renderStack(stack);
    applyEffects(const <ElementEffect>[]);
  }

  void _drawImage(Object image, double sx, double sy, double sw, double sh,
      double dx, double dy, double dw, double dh) {
    try {
      ctx.drawImage(image, sx, sy, sw, sh, dx, dy, dw, dh);
    } catch (e) {
      context.logger.error('Unable to draw image: $e');
    }
  }
}

class _BorderSide {
  final BorderStyle style;
  final Color color;
  final double width;

  const _BorderSide(this.style, this.color, this.width);
}

String? _textInputValue(ElementContainer container) {
  if (container is TextareaElementContainer) return container.value;
  if (container is SelectElementContainer) return container.value;
  if (container is InputElementContainer &&
      container.type != inputRadio &&
      container.type != inputCheckbox) {
    return container.value;
  }
  return null;
}

List<PathSegment> _calculateBackgroundCurvedPaintingArea(
    BackgroundBox clip, BoundCurves curves) {
  switch (clip) {
    case BackgroundBox.borderBox:
      return calculateBorderBoxPath(curves);
    case BackgroundBox.contentBox:
      return calculateContentBoxPath(curves);
    case BackgroundBox.paddingBox:
      return calculatePaddingBoxPath(curves);
  }
}

String _canvasTextAlign(TextAlign textAlign) {
  switch (textAlign) {
    case TextAlign.center:
      return 'center';
    case TextAlign.right:
      return 'right';
    case TextAlign.left:
      return 'left';
  }
}

String _formatNumber(double value) =>
    value == value.roundToDouble() ? value.toInt().toString() : '$value';

/// Interpolates the color of [stops] at [t] (0..1).
Color _colorAt(List<GradientColorStop> stops, double t) {
  if (t <= stops.first.stop) return stops.first.color;
  for (int i = 1; i < stops.length; i++) {
    final GradientColorStop a = stops[i - 1];
    final GradientColorStop b = stops[i];
    if (t <= b.stop) {
      final double span = b.stop - a.stop;
      final double f = span <= 0 ? 1 : (t - a.stop) / span;
      double lerp(int x, int y) => x + (y - x) * f;
      return pack(
        lerp(colorRed(a.color), colorRed(b.color)).round(),
        lerp(colorGreen(a.color), colorGreen(b.color)).round(),
        lerp(colorBlue(a.color), colorBlue(b.color)).round(),
        lerp(colorAlpha(a.color), colorAlpha(b.color)) / 255,
      );
    }
  }
  return stops.last.color;
}

/// Axis-aligned rectangle with Sutherland–Hodgman polygon clipping.
class _Rect {
  final double left;
  final double top;
  final double right;
  final double bottom;

  const _Rect(this.left, this.top, this.right, this.bottom);

  factory _Rect.ofPath(List<PathSegment> path) {
    double l = double.infinity, t = double.infinity;
    double r = double.negativeInfinity, b = double.negativeInfinity;
    void include(Vector v) {
      l = math.min(l, v.x);
      t = math.min(t, v.y);
      r = math.max(r, v.x);
      b = math.max(b, v.y);
    }

    for (final PathSegment segment in path) {
      if (segment is Vector) {
        include(segment);
      } else if (segment is BezierCurve) {
        include(segment.start);
        include(segment.end);
      }
    }
    if (l.isInfinite) return const _Rect(0, 0, 0, 0);
    return _Rect(l, t, r, b);
  }

  double get width => right - left;
  double get height => bottom - top;
  bool get isEmpty => width <= 0 || height <= 0;

  List<Vector> toPolygon() => <Vector>[
        Vector(left, top),
        Vector(right, top),
        Vector(right, bottom),
        Vector(left, bottom),
      ];

  List<Vector> clipPolygon(List<Vector> polygon) {
    List<Vector> output = polygon;
    for (int edge = 0; edge < 4; edge++) {
      if (output.isEmpty) break;
      final List<Vector> input = output;
      output = <Vector>[];
      bool inside(Vector p) {
        switch (edge) {
          case 0:
            return p.x >= left;
          case 1:
            return p.x <= right;
          case 2:
            return p.y >= top;
          default:
            return p.y <= bottom;
        }
      }

      Vector intersect(Vector a, Vector b) {
        double t;
        switch (edge) {
          case 0:
            t = (left - a.x) / (b.x - a.x);
            break;
          case 1:
            t = (right - a.x) / (b.x - a.x);
            break;
          case 2:
            t = (top - a.y) / (b.y - a.y);
            break;
          default:
            t = (bottom - a.y) / (b.y - a.y);
        }
        return Vector(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);
      }

      for (int i = 0; i < input.length; i++) {
        final Vector current = input[i];
        final Vector previous = input[(i + input.length - 1) % input.length];
        final bool currentIn = inside(current);
        final bool previousIn = inside(previous);
        if (currentIn) {
          if (!previousIn) output.add(intersect(previous, current));
          output.add(current);
        } else if (previousIn) {
          output.add(intersect(previous, current));
        }
      }
    }
    return output;
  }
}
