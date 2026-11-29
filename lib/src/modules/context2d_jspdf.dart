part of 'context2d.dart';

// ============================================================================
// jsPDF drawing pipeline (port of context2d.js, jsPDF 2.0.0).
//
// When the context draws into a `JsPdf` and the current state only uses
// features that jsPDF implements, every operation is emitted exactly like
// jsPDF does: style setters write their operators immediately (`rg`, `RG`,
// `w`, `J`, `j`, `M`, `d`), paths are written with `JsPdf.lines()`, arcs with
// jsPDF's bezier approximation, text with `JsPdf.text()`, `save()`/`restore()`
// write `q`/`Q` on every page, `clip()` writes `W n` once, and auto paging
// re-applies the styles on every page. The output is byte-for-byte identical
// to jsPDF's.
//
// The Dart extensions (gradient/pattern paints, alpha, shadows, composite
// operations, ...) keep using the self-contained `q ... Q` blocks of
// `Context2D._paintPath` & co.
// ============================================================================

extension _JsPdfPipeline on Context2D {
  /// The document, when the jsPDF pipeline is available.
  JsPdf? get _jsDoc => _doc;

  bool get _jsNormalComposite =>
      _ctx.globalCompositeOperation == 'normal' ||
      _ctx.globalCompositeOperation == 'source-over';

  /// Whether painting a fill ([stroke] false) or a stroke needs a Dart
  /// extension (not implemented by jsPDF, which ignores them).
  bool _jsNeedsExtension({required bool stroke}) {
    if (_jsDoc == null) return true;
    final Object? paint = stroke ? _ctx.strokePaint : _ctx.fillPaint;
    final double opacity = stroke ? _ctx.strokeOpacity : _ctx.fillOpacity;
    return paint != null ||
        (opacity > 0 && opacity < 1) ||
        (globalAlpha > 0 && globalAlpha < 1) ||
        _hasShadow ||
        !_jsNormalComposite;
  }

  /// Whether [t] is a translation + uniform positive scale (jsPDF arcs are
  /// exact only for those transforms).
  static bool _jsIsTranslateScale(PdfMatrix t) =>
      t.b == 0 && t.c == 0 && t.a > 0 && t.a == t.d;

  /// Whether [t] is a rotation + uniform positive scale + translation (jsPDF
  /// text placement, which uses the rotation angle and `scaleX`, is exact
  /// only for those transforms).
  static bool _jsIsSimilarity(PdfMatrix t) {
    final double size = max(1e-12, t.a.abs() + t.b.abs());
    const double eps = 1e-9;
    return (t.a - t.d).abs() <= eps * size &&
        (t.b + t.c).abs() <= eps * size &&
        t.a * t.d - t.b * t.c > 0;
  }

  // ---- Style setters (jsPDF writes them immediately) ----

  void _jsEmitFillStyle() {
    final JsPdf? doc = _jsDoc;
    if (doc == null) return;
    final RGBAColor rgba = getRGBA(_ctx.fillStyle);
    final Map<String, double> alpha = <String, double>{'a': rgba.a};
    doc
      ..setFillColor(rgba.r, rgba.g, rgba.b, alpha)
      ..setTextColor(rgba.r, rgba.g, rgba.b, alpha);
  }

  void _jsEmitStrokeStyle() {
    final JsPdf? doc = _jsDoc;
    if (doc == null) return;
    final RGBAColor rgba = getRGBA(_ctx.strokeStyle);
    if (rgba.a == 0) {
      doc.setDrawColor(255, 255, 255);
    } else {
      doc.setDrawColor(rgba.r, rgba.g, rgba.b);
    }
  }

  void _jsEmitLineCap() => _jsDoc?.setLineCap(_ctx.lineCap);

  void _jsEmitLineWidth() => _jsDoc?.setLineWidth(_ctx.lineWidth);

  void _jsEmitLineJoin() => _jsDoc?.setLineJoin(_ctx.lineJoin);

  void _jsEmitMiterLimit() => _jsDoc?.setMiterLimit(_ctx.miterLimit);

  /// jsPDF `setLineDash` helper (avoids redundant declarations).
  void _jsEmitLineDash() {
    final JsPdf? doc = _jsDoc;
    if (doc == null) return;
    if (_jsPrevLineDash == null &&
        _ctx.lineDash.isEmpty &&
        _ctx.lineDashOffset == 0) {
      return;
    }
    final String next = jsonEncode(<String, Object>{
      'lineDash': _ctx.lineDash,
      'lineDashOffset': _ctx.lineDashOffset,
    });
    if (_jsPrevLineDash != next) {
      doc.setLineDash(_ctx.lineDash, _ctx.lineDashOffset);
      _jsPrevLineDash = next;
    }
  }

  static final RegExp _jsFontRx = RegExp(
    r'''^\s*(?=(?:(?:[-a-z]+\s*){0,2}(italic|oblique))?)(?=(?:(?:[-a-z]+\s*){0,2}(small-caps))?)(?=(?:(?:[-a-z]+\s*){0,2}(bold(?:er)?|lighter|[1-9]00))?)(?:(?:normal|\1|\2|\3)\s*){0,3}((?:xx?-)?(?:small|large)|medium|smaller|larger|[.\d]+(?:\%|in|[cem]m|ex|p[ctx]))(?:\s*\/\s*(normal|[.\d]+(?:\%|in|[cem]m|ex|p[ctx])))?\s*([-_,\"\'\sa-z0-9]+?)\s*$''',
    caseSensitive: false,
  );

  static final RegExp _jsFontSizeRx =
      RegExp(r'^([.\d]+)((?:%|in|[cem]m|ex|p[ctx]))$', caseSensitive: false);

  /// jsPDF `font` setter: sets the document font size and font.
  void _jsApplyFont(String value) {
    final JsPdf? doc = _jsDoc;
    if (doc == null) return;
    final RegExpMatch? matches = _jsFontRx.firstMatch(value);
    if (matches == null) return;
    final String? fontStyle = matches.group(1);
    final String? fontWeight = matches.group(3);
    final String fontSizeText = matches.group(4)!;
    final String fontFamily = matches.group(6)!;

    // jsPDF convention: `px` and `pt` sizes are document units (`10pt`
    // gives a 10 pt font with `unit: 'pt'`), `em` is relative to the current
    // font size. jsPDF also floors the size (`12.5px` → 12) and reads every
    // other unit as pixels (`1in` → 1); the port keeps fractional sizes and
    // converts the absolute units through points (identical for the integer
    // `px`/`pt` sizes the jsPDF references use).
    final double k = doc.scaleFactor;
    final RegExpMatch? sizeMatch = _jsFontSizeRx.firstMatch(fontSizeText);
    final double fontSize;
    if (sizeMatch == null) {
      // jsPDF throws on keyword sizes (`medium`, ...); use the CSS value.
      fontSize = _parseCssFontSizePx(fontSizeText) * k;
    } else {
      final double amount = _jsParseFloat(sizeMatch.group(1)!);
      final double current = doc.getFontSize();
      switch (sizeMatch.group(2)!.toLowerCase()) {
        case 'em':
          fontSize = amount * current;
        case 'ex':
          fontSize = amount * current / 2;
        case '%':
          fontSize = amount / 100 * current;
        case 'in':
          fontSize = amount * 72 * k;
        case 'cm':
          fontSize = amount * 72 / 2.54 * k;
        case 'mm':
          fontSize = amount * 72 / 25.4 * k;
        case 'pc':
          fontSize = amount * 12 * k;
        default: // px, pt
          fontSize = amount * k;
      }
    }
    doc.setFontSize(fontSize);
    _ctx.fontSize = fontSize;

    final List<String> parts = parseFontFamily(fontFamily);

    final List<dynamic>? faces = fontFaces;
    if (faces != null) {
      final List<FontFace> all = <FontFace>[
        ...fontFacesFromFontList(doc.getFontList()),
        ...faces.whereType<FontFace>(),
      ];
      final List<FontFace> rules = <FontFace>[
        for (final String family in parts)
          FontFace(
              family: family,
              stretch: 'normal',
              weight: fontWeight,
              style: fontStyle),
      ];
      final FontFaceRef? ref =
          resolveFontFace(buildFontFaceMap(all), rules).ref;
      if (ref != null) doc.setFont(ref.name, fontStyle: ref.style);
      return;
    }

    String style = '';
    if (fontWeight == 'bold' ||
        (int.tryParse(fontWeight ?? '') ?? 0) >= 700 ||
        fontStyle == 'bold') {
      style = 'bold';
    }
    if (fontStyle == 'italic') style += 'italic';
    if (style.isEmpty) style = 'normal';

    bool exists(String name, String fontStyle) =>
        doc.getFontKey(name, fontStyle, true) != null;

    String jsPdfFontName = '';
    for (final String part in parts) {
      if (exists(part, style)) {
        jsPdfFontName = part;
        break;
      } else if (style == 'bolditalic' && exists(part, 'bold')) {
        jsPdfFontName = part;
        style = 'bold';
      } else if (exists(part, 'normal')) {
        jsPdfFontName = part;
        style = 'normal';
        break;
      }
    }
    if (jsPdfFontName.isEmpty) {
      for (final String part in parts) {
        final String? fallback = fallbackFonts[part];
        if (fallback != null) {
          jsPdfFontName = fallback;
          break;
        }
      }
    }
    if (jsPdfFontName.isEmpty) jsPdfFontName = 'Times';
    doc.setFont(jsPdfFontName, fontStyle: style);
  }

  /// JavaScript `parseFloat` of a `[.\d]+` string.
  static double _jsParseFloat(String value) {
    final RegExpMatch? m = RegExp(r'^\d*\.?\d*').firstMatch(value);
    final String number = m?.group(0) ?? '';
    return double.tryParse(number) ??
        double.tryParse('${number}0') ??
        double.nan;
  }

  /// Re-applies the styles after a page was added (jsPDF `addPage`).
  void _jsReapplyStyles() {
    _jsEmitFillStyle();
    _jsEmitStrokeStyle();
    _jsApplyFont(_ctx.font);
    _jsEmitLineCap();
    _jsEmitLineWidth();
    _jsEmitLineJoin();
  }

  /// jsPDF `addPage` helper.
  void _jsAddPage() {
    _jsDoc!.addPage();
    _jsReapplyStyles();
  }

  // ---- save / restore ----

  void _jsSave() {
    final JsPdf doc = _jsDoc!;
    final int current = doc.getCurrentPageInfo().pageNumber;
    for (int i = 0; i < doc.getNumberOfPages(); i++) {
      doc.setPage(i + 1);
      doc.internal.out('q');
    }
    doc.setPage(current);
  }

  void _jsRestore() {
    final JsPdf doc = _jsDoc!;
    final int current = doc.getCurrentPageInfo().pageNumber;
    for (int i = 0; i < doc.getNumberOfPages(); i++) {
      doc.setPage(i + 1);
      doc.internal.out('Q');
    }
    doc.setPage(current);
  }

  /// Re-applies the restored styles (jsPDF `restore`).
  void _jsAfterRestore() {
    _jsEmitFillStyle();
    _jsEmitStrokeStyle();
    _jsApplyFont(_ctx.font);
    _jsEmitLineCap();
    _jsEmitLineWidth();
    _jsEmitLineJoin();
    _jsEmitLineDash();
    _jsEmitLineDash();
  }

  // ---- Auto paging ----

  /// jsPDF `getPagesByPath` (adds the missing pages).
  List<int> _jsGetPagesByPath(Map<String, dynamic> element) {
    final double pageWrapY = _currentPageHeightUnits() - margin[0] - margin[2];
    final double yOffset = posY + _ctx.prevPageLastElemOffset;
    int pageOf(double y) => max(1, ((y + yOffset) / pageWrapY).floor() + 1);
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
        final PdfRectangle box = _jsQuadraticCurveBoundary(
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
        final PdfRectangle box = _jsBezierCurveBoundary(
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
        _jsAddPage();
      }
    }
    return result;
  }

  /// jsPDF `pathPositionRedo` (in place).
  static List<Map<String, dynamic>> _jsPathPositionRedo(
      List<Map<String, dynamic>> paths, double x, double y) {
    for (final Map<String, dynamic> p in paths) {
      switch (p['type']) {
        case 'bct':
          p['x2'] = _num(p, 'x2') + x;
          p['y2'] = _num(p, 'y2') + y;
          p['x1'] = _num(p, 'x1') + x;
          p['y1'] = _num(p, 'y1') + y;
          break;
        case 'qct':
          p['x1'] = _num(p, 'x1') + x;
          p['y1'] = _num(p, 'y1') + y;
          break;
      }
      // `x += x` on a missing coordinate gives NaN in JavaScript; elements
      // without coordinates (`begin`, `close`) are left untouched here.
      if (p['x'] is num) p['x'] = _num(p, 'x') + x;
      if (p['y'] is num) p['y'] = _num(p, 'y') + y;
    }
    return paths;
  }

  /// Unique, sorted pages touched by [elements].
  List<int> _jsPagesOf(Iterable<Map<String, dynamic>> elements) {
    final List<int> pages = <int>[];
    for (final Map<String, dynamic> element in elements) {
      for (final int page in _jsGetPagesByPath(element)) {
        if (!pages.contains(page)) pages.add(page);
      }
    }
    return pages..sort();
  }

  /// Offsets of page [k] (`previousPageHeightSum`, `topMargin`).
  ({double previousPageHeightSum, double topMargin}) _jsPageOffsets(int k) {
    final double height = _currentPageHeightUnits();
    final double topMargin = k == 1 ? posY + margin[0] : margin[0];
    final double firstPageHeight = height - posY - margin[0] - margin[2];
    final double pageHeightMinusMargins = height - margin[0] - margin[2];
    final double previousPageHeightSum =
        k == 1 ? 0 : firstPageHeight + (k - 2) * pageHeightMinusMargins;
    return (
      previousPageHeightSum: previousPageHeightSum,
      topMargin: topMargin,
    );
  }

  /// Redraws the clip path on the current page (auto paging).
  void _jsRedrawClipPath(String? rule, double dy) {
    if (_ctx.clipPath.isEmpty) return;
    final List<Map<String, dynamic>> tmpPaths = path;
    path = _jsPathPositionRedo(
        Context2D._copyPath(_ctx.clipPath), posX + margin[3], dy);
    _jsDrawPaths(rule, true, fillRule: _jsClipRule);
    path = tmpPaths;
  }

  String get _jsClipRule =>
      _ctx.clipRegions.isNotEmpty ? _ctx.clipRegions.last.fillRule : 'nonzero';

  void _jsBeginMarginClip() {
    final JsPdf doc = _jsDoc!;
    final double width = _pageWidthUnits();
    final double height = _currentPageHeightUnits();
    doc
      ..saveGraphicsState()
      ..rect(margin[3], margin[0], width - margin[3] - margin[1],
          height - margin[0] - margin[2], '')
      ..clip()
      ..discardPath();
  }

  // ---- Paths ----

  /// jsPDF `pathPreProcess`.
  void _jsPathPreProcess(String? rule, bool isClip,
      {String fillRule = 'nonzero'}) {
    final JsPdf doc = _jsDoc!;
    final double oldLineWidth = lineWidth;
    final double scaledLineWidth = (oldLineWidth * _ctx.transform.scaleX).abs();

    if (_isAutoPaging) {
      final List<Map<String, dynamic>> origPath = Context2D._copyPath(path);
      final List<int> pages = _jsPagesOf(
          origPath.where((Map<String, dynamic> e) => e['x'] != null));
      if (pages.isEmpty) return;
      final int min = pages.first;
      final int max = pages.last;
      for (int k = min; k < max + 1; k++) {
        doc.setPage(k);
        _jsEmitFillStyle();
        _jsEmitStrokeStyle();
        _jsEmitLineCap();
        _ctx.lineWidth = scaledLineWidth;
        _jsEmitLineWidth();
        _jsEmitLineJoin();

        final ({double previousPageHeightSum, double topMargin}) o =
            _jsPageOffsets(k);
        final double dy = -o.previousPageHeightSum +
            o.topMargin +
            _ctx.prevPageLastElemOffset;
        _jsRedrawClipPath(rule, dy);
        path = _jsPathPositionRedo(
            Context2D._copyPath(origPath), posX + margin[3], dy);
        if (!isClip || k == 0) {
          final bool needsClipping = (k > min || k < max) && _hasMargins;
          if (needsClipping) _jsBeginMarginClip();
          _jsDrawPaths(rule, isClip, fillRule: fillRule);
          if (needsClipping) doc.restoreGraphicsState();
        }
        _ctx.lineWidth = oldLineWidth;
        _jsEmitLineWidth();
      }
      path = origPath;
    } else {
      _ctx.lineWidth = scaledLineWidth;
      _jsEmitLineWidth();
      _jsDrawPaths(rule, isClip, fillRule: fillRule);
      _ctx.lineWidth = oldLineWidth;
      _jsEmitLineWidth();
    }
  }

  /// jsPDF `drawPaths`.
  void _jsDrawPaths(String? rule, bool isClip, {String fillRule = 'nonzero'}) {
    if (rule == 'stroke' && !isClip && _isStrokeTransparent) return;
    if (rule != 'stroke' && !isClip && _isFillTransparent) return;

    final List<_JsMove> moves = <_JsMove>[];
    final List<Map<String, dynamic>> xPath = path;
    for (int i = 0; i < xPath.length; i++) {
      final Map<String, dynamic> pt = xPath[i];
      final Map<String, dynamic>? prev = i > 0 ? xPath[i - 1] : null;
      final bool prevHasPoint = prev != null && prev['x'] is num;
      switch (pt['type']) {
        case 'begin':
          moves.add(_JsMove.begin());
          break;
        case 'close':
          moves.add(_JsMove.close());
          break;
        case 'mt':
          moves.add(_JsMove.start(pt));
          break;
        case 'lt':
          if (prevHasPoint) {
            final List<double> delta = <double>[
              _num(pt, 'x') - _num(prev, 'x'),
              _num(pt, 'y') - _num(prev, 'y'),
            ];
            for (int iii = moves.length; iii > 0; iii--) {
              final _JsMove move = moves[iii - 1];
              if (!move.isClose && !move.isBegin) {
                move.deltas.add(delta);
                move.abs.add(pt);
                break;
              }
            }
          }
          break;
        case 'bct':
          if (prevHasPoint && moves.isNotEmpty) {
            final double px = _num(prev, 'x');
            final double py = _num(prev, 'y');
            moves.last.deltas.add(<double>[
              _num(pt, 'x1') - px,
              _num(pt, 'y1') - py,
              _num(pt, 'x2') - px,
              _num(pt, 'y2') - py,
              _num(pt, 'x') - px,
              _num(pt, 'y') - py,
            ]);
          }
          break;
        case 'qct':
          if (prevHasPoint && moves.isNotEmpty) {
            final double px = _num(prev, 'x');
            final double py = _num(prev, 'y');
            final double x1 = px + (2.0 / 3.0) * (_num(pt, 'x1') - px);
            final double y1 = py + (2.0 / 3.0) * (_num(pt, 'y1') - py);
            final double x2 =
                _num(pt, 'x') + (2.0 / 3.0) * (_num(pt, 'x1') - _num(pt, 'x'));
            final double y2 =
                _num(pt, 'y') + (2.0 / 3.0) * (_num(pt, 'y1') - _num(pt, 'y'));
            final double x3 = _num(pt, 'x');
            final double y3 = _num(pt, 'y');
            moves.last.deltas.add(<double>[
              x1 - px,
              y1 - py,
              x2 - px,
              y2 - py,
              x3 - px,
              y3 - py,
            ]);
          }
          break;
        case 'arc':
          moves.add(_JsMove.arc()..abs.add(pt));
          break;
      }
    }

    final String? style =
        isClip ? null : (rule == 'stroke' ? 'stroke' : 'fill');

    bool began = false;
    for (final _JsMove move in moves) {
      if (move.isArc) {
        for (final Map<String, dynamic> arc in move.abs) {
          if (arc['type'] == 'arc') {
            _jsDrawArc(
              _num(arc, 'x'),
              _num(arc, 'y'),
              _num(arc, 'radius'),
              _num(arc, 'startAngle'),
              _num(arc, 'endAngle'),
              arc['counterclockwise'] == true,
              isClip: isClip,
              includeMove: !began,
              fillRule: fillRule,
            );
          } else {
            _jsDrawLine(_num(arc, 'x'), _num(arc, 'y'));
          }
          began = true;
        }
      } else if (move.isClose) {
        _jsDoc!.internal.out('h');
        began = false;
      } else if (!move.isBegin) {
        // jsPDF `lines(deltas, x, y, null, null)`: no painting operator
        // (JavaScript `null` is the empty style here).
        _jsDoc!.lines(<List<num>>[...move.deltas], _num(move.start!, 'x'),
            _num(move.start!, 'y'), null, '');
        began = true;
      }
    }

    if (style != null) _jsPutStyle(style, fillRule);
    if (isClip) _jsDoClip(fillRule);
  }

  void _jsPutStyle(String? style, [String fillRule = 'nonzero']) {
    switch (style) {
      case 'stroke':
        _jsDoc!.internal.out('S');
        break;
      case 'fill':
        // Dart extension: `fill('evenodd')` (jsPDF ignores the rule).
        _jsDoc!.internal.out(fillRule == 'evenodd' ? 'f*' : 'f');
        break;
    }
  }

  void _jsDoClip([String fillRule = 'nonzero']) {
    _jsDoc!
      ..clip(fillRule == 'evenodd' ? 'evenodd' : null)
      ..discardPath();
  }

  void _jsDoMove(double x, double y) {
    final JsPdf doc = _jsDoc!;
    doc.internal.out('${doc.getHorizontalCoordinateString(x)} '
        '${doc.getVerticalCoordinateString(y)} m');
  }

  void _jsDrawLine(double x, double y) {
    final JsPdf doc = _jsDoc!;
    doc.internal.out('${doc.getHorizontalCoordinateString(x)} '
        '${doc.getVerticalCoordinateString(y)} l');
  }

  void _jsDrawCurve(double x, double y, double x1, double y1, double x2,
      double y2, double x3, double y3) {
    final JsPdf doc = _jsDoc!;
    doc.internal.out(<String>[
      f2(doc.getHorizontalCoordinate(x1 + x)),
      f2(doc.getVerticalCoordinate(y1 + y)),
      f2(doc.getHorizontalCoordinate(x2 + x)),
      f2(doc.getVerticalCoordinate(y2 + y)),
      f2(doc.getHorizontalCoordinate(x3 + x)),
      f2(doc.getVerticalCoordinate(y3 + y)),
      'c',
    ].join(' '));
  }

  /// jsPDF `drawArc`.
  void _jsDrawArc(
      double x, double y, double r, double a1, double a2, bool counterclockwise,
      {required bool isClip,
      required bool includeMove,
      String fillRule = 'nonzero'}) {
    final List<List<double>> curves = _jsCreateArc(r, a1, a2, counterclockwise);
    for (int i = 0; i < curves.length; i++) {
      final List<double> c = curves[i];
      if (i == 0) {
        if (includeMove) {
          _jsDoMove(c[0] + x, c[1] + y);
        } else {
          _jsDrawLine(c[0] + x, c[1] + y);
        }
      }
      _jsDrawCurve(x, y, c[2], c[3], c[4], c[5], c[6], c[7]);
    }
    if (isClip) _jsDoClip(fillRule);
  }

  /// jsPDF `createArc`: list of `[x1, y1, x2, y2, x3, y3, x4, y4]`.
  static List<List<double>> _jsCreateArc(
      double radius, double startAngle, double endAngle, bool anticlockwise) {
    const double epsilon = 0.00001;
    const double twoPi = pi * 2;
    const double halfPi = pi / 2.0;

    while (startAngle > endAngle) {
      startAngle = startAngle - twoPi;
    }
    double totalAngle = (endAngle - startAngle).abs();
    if (totalAngle < twoPi) {
      if (anticlockwise) totalAngle = twoPi - totalAngle;
    }

    final List<List<double>> curves = <List<double>>[];
    final double sgn = anticlockwise ? -1 : 1;
    double a1 = startAngle;
    while (totalAngle > epsilon) {
      final double remain = sgn * min(totalAngle, halfPi);
      final double a2 = a1 + remain;
      curves.add(_jsCreateSmallArc(radius, a1, a2));
      totalAngle -= (a2 - a1).abs();
      a1 = a2;
    }
    return curves;
  }

  /// jsPDF `createSmallArc`.
  static List<double> _jsCreateSmallArc(double r, double a1, double a2) {
    final double a = (a2 - a1) / 2.0;

    final double x4 = r * cos(a);
    final double y4 = r * sin(a);
    final double x1 = x4;
    final double y1 = -y4;

    final double q1 = x1 * x1 + y1 * y1;
    final double q2 = q1 + x1 * x4 + y1 * y4;
    final double k2 =
        ((4 / 3) * (sqrt(2 * q1 * q2) - q2)) / (x1 * y4 - y1 * x4);

    final double x2 = x1 - k2 * y1;
    final double y2 = y1 + k2 * x1;
    final double x3 = x2;
    final double y3 = -y2;

    final double ar = a + a1;
    final double cosAr = cos(ar);
    final double sinAr = sin(ar);

    return <double>[
      r * cos(a1),
      r * sin(a1),
      x2 * cosAr - y2 * sinAr,
      x2 * sinAr + y2 * cosAr,
      x3 * cosAr - y3 * sinAr,
      x3 * sinAr + y3 * cosAr,
      r * cos(a2),
      r * sin(a2),
    ];
  }

  // ---- Text ----

  /// jsPDF `getBaseline`.
  double _jsGetBaseline(double y) {
    final JsPdf doc = _jsDoc!;
    final double height = doc.getFontSize() / doc.scaleFactor;
    final double descent = height * (doc.getLineHeightFactor() - 1);
    switch (_ctx.textBaseline) {
      case 'bottom':
        return y - descent;
      case 'top':
        return y + height - descent;
      case 'hanging':
        return y + height - 2 * descent;
      case 'middle':
        return y + height / 2 - descent;
      case 'ideographic':
      case 'alphabetic':
      default:
        return y;
    }
  }

  /// jsPDF `getTextBottom`.
  double _jsGetTextBottom(double yBaseLine) {
    final JsPdf doc = _jsDoc!;
    final double height = doc.getFontSize() / doc.scaleFactor;
    final double descent = height * (doc.getLineHeightFactor() - 1);
    return yBaseLine + descent;
  }

  /// jsPDF `fillText` / `strokeText` (`putText`).
  void _jsPutText(String text, double x, double y, double? maxWidth,
      {required bool stroke}) {
    final JsPdf doc = _jsDoc!;
    final PdfMatrix transform = _ctx.transform;
    final double angle = rad2deg(transform.rotation);
    final double scale = transform.scaleX;
    final String? renderingMode = stroke ? 'stroke' : null;

    String textAlign;
    switch (_ctx.textAlign) {
      case 'right':
      case 'end':
        textAlign = 'right';
        break;
      case 'center':
        textAlign = 'center';
        break;
      case 'left':
      case 'start':
      default:
        textAlign = 'left';
        break;
    }

    final TextDimensions textDimensions = doc.getTextDimensions(text);
    final double yBaseLine = _jsGetBaseline(y);
    final double yBottom = _jsGetTextBottom(yBaseLine);
    final double yTop = yBottom - textDimensions.h;

    final PdfPoint pt = transform.applyToPoint(PdfPoint(x, yBaseLine));

    if (_isAutoPaging) {
      final MatrixDecomposition decomposed = transform.decompose();
      final PdfMatrix matrix = PdfMatrix()
          .multiply(decomposed.translate)
          .multiply(decomposed.skew)
          .multiply(decomposed.scale);

      final PdfRectangle baselineRect = transform.applyToRectangle(
          PdfRectangle(x, yBaseLine, textDimensions.w, textDimensions.h));
      final PdfRectangle textBounds = matrix.applyToRectangle(
          PdfRectangle(x, yTop, textDimensions.w, textDimensions.h));
      final List<int> pages = _jsPagesOf(<Map<String, dynamic>>[
        _jsRectElement(textBounds),
      ]);
      if (pages.isEmpty) return;
      final int min = pages.first;
      final int max = pages.last;
      for (int i = min; i < max + 1; i++) {
        doc.setPage(i);

        final double height = _currentPageHeightUnits();
        final double width = _pageWidthUnits();
        final ({double previousPageHeightSum, double topMargin}) o =
            _jsPageOffsets(i);
        final double topMargin = o.topMargin;
        final double pageHeightMinusBottomMargin = height - margin[2];
        final double pageWidthMinusRightMargin = width - margin[1];

        _jsRedrawClipPath('fill', -o.previousPageHeightSum + topMargin);
        final Map<String, dynamic> textBoundsOnPage = _jsPathPositionRedo(
          <Map<String, dynamic>>[_jsRectElement(textBounds)],
          posX + margin[3],
          -o.previousPageHeightSum + topMargin + _ctx.prevPageLastElemOffset,
        )[0];

        double? oldSize;
        double? oldLineWidth;
        if (scale >= 0.01) {
          oldSize = doc.getFontSize();
          doc.setFontSize(oldSize * scale);
          oldLineWidth = lineWidth;
          _ctx.lineWidth = oldLineWidth * scale;
          _jsEmitLineWidth();
        }

        final bool doSlice = autoPaging != 'text';
        final double boundsX = _num(textBoundsOnPage, 'x');
        final double boundsY = _num(textBoundsOnPage, 'y');
        final double boundsH = _num(textBoundsOnPage, 'h');

        if (doSlice || boundsY + boundsH <= pageHeightMinusBottomMargin) {
          if (doSlice ||
              (boundsY >= topMargin && boundsX <= pageWidthMinusRightMargin)) {
            final dynamic croppedText = doSlice
                ? text
                : doc.splitTextToSize(
                    text, maxWidth ?? pageWidthMinusRightMargin - boundsX)[0];
            final Map<String, dynamic> baseLineRectOnPage = _jsPathPositionRedo(
              <Map<String, dynamic>>[_jsRectElement(baselineRect)],
              posX + margin[3],
              -o.previousPageHeightSum +
                  topMargin +
                  _ctx.prevPageLastElemOffset,
            )[0];

            final bool needsClipping =
                doSlice && (i > min || i < max) && _hasMargins;
            if (needsClipping) _jsBeginMarginClip();
            doc.text(
              croppedText,
              _num(baseLineRectOnPage, 'x'),
              _num(baseLineRectOnPage, 'y'),
              angle: angle,
              align: textAlign,
              renderingMode: renderingMode,
            );
            if (needsClipping) doc.restoreGraphicsState();
          }
        } else {
          // The text is cut by the bottom margin: it is rendered on the next
          // page and every following element is shifted accordingly.
          if (boundsY < pageHeightMinusBottomMargin) {
            _ctx.prevPageLastElemOffset +=
                pageHeightMinusBottomMargin - boundsY;
          }
        }

        if (scale >= 0.01) {
          doc.setFontSize(oldSize!);
          _ctx.lineWidth = oldLineWidth!;
          _jsEmitLineWidth();
        }
      }
    } else {
      double? oldSize;
      double? oldLineWidth;
      if (scale >= 0.01) {
        oldSize = doc.getFontSize();
        doc.setFontSize(oldSize * scale);
        oldLineWidth = lineWidth;
        _ctx.lineWidth = oldLineWidth * scale;
        _jsEmitLineWidth();
      }
      doc.text(
        text,
        pt.x + posX,
        pt.y + posY,
        angle: angle,
        align: textAlign,
        renderingMode: renderingMode,
        maxWidth: maxWidth,
      );
      if (scale >= 0.01) {
        doc.setFontSize(oldSize!);
        _ctx.lineWidth = oldLineWidth!;
        _jsEmitLineWidth();
      }
    }
  }

  /// jsPDF `getQuadraticCurveBoundary`.
  static PdfRectangle _jsQuadraticCurveBoundary(
      double sx, double sy, double cpx, double cpy, double ex, double ey) {
    final double midX1 = sx + (cpx - sx) * 0.5;
    final double midY1 = sy + (cpy - sy) * 0.5;
    final double midX2 = ex + (cpx - ex) * 0.5;
    final double midY2 = ey + (cpy - ey) * 0.5;
    final double resultX1 = <double>[sx, ex, midX1, midX2].reduce(min);
    final double resultX2 = <double>[sx, ex, midX1, midX2].reduce(max);
    final double resultY1 = <double>[sy, ey, midY1, midY2].reduce(min);
    final double resultY2 = <double>[sy, ey, midY1, midY2].reduce(max);
    return PdfRectangle(
        resultX1, resultY1, resultX2 - resultX1, resultY2 - resultY1);
  }

  /// jsPDF `getBezierCurveBoundary` (De Casteljau, rounded).
  static PdfRectangle _jsBezierCurveBoundary(double ax, double ay, double bx,
      double by, double cx, double cy, double dx, double dy) {
    final double tobx = bx - ax;
    final double toby = by - ay;
    final double tocx = cx - bx;
    final double tocy = cy - by;
    final double todx = dx - cx;
    final double tody = dy - cy;
    const int precision = 40;
    double minx = 0;
    double miny = 0;
    double maxx = 0;
    double maxy = 0;
    for (int i = 0; i < precision + 1; i++) {
      final double d = i / precision;
      final double px = ax + d * tobx;
      final double py = ay + d * toby;
      final double qx = bx + d * tocx;
      final double qy = by + d * tocy;
      final double rx = cx + d * todx;
      final double ry = cy + d * tody;
      final double toqx = qx - px;
      final double toqy = qy - py;
      final double torx = rx - qx;
      final double tory = ry - qy;

      final double sx = px + d * toqx;
      final double sy = py + d * toqy;
      final double tx = qx + d * torx;
      final double ty = qy + d * tory;
      final double totx = tx - sx;
      final double toty = ty - sy;

      final double x = sx + d * totx;
      final double y = sy + d * toty;
      if (i == 0) {
        minx = x;
        miny = y;
        maxx = x;
        maxy = y;
      } else {
        minx = min(minx, x);
        miny = min(miny, y);
        maxx = max(maxx, x);
        maxy = max(maxy, y);
      }
    }
    return PdfRectangle(_jsRound(minx), _jsRound(miny), _jsRound(maxx - minx),
        _jsRound(maxy - miny));
  }

  /// JavaScript `Math.round` (halves round up).
  static double _jsRound(double v) => (v + 0.5).floorToDouble();

  static Map<String, dynamic> _jsRectElement(PdfRectangle r) =>
      <String, dynamic>{'type': 'rect', 'x': r.x, 'y': r.y, 'w': r.w, 'h': r.h};

  // ---- Images ----

  /// jsPDF `drawImage(img, x, y, width, height)`.
  void _jsDrawImage(
      dynamic img, double x, double y, double width, double height) {
    final JsPdf doc = _jsDoc!;
    final MatrixDecomposition decomposed = _ctx.transform.decompose();
    final double angle = rad2deg(decomposed.rotate.shx);
    final PdfMatrix matrix = PdfMatrix()
        .multiply(decomposed.translate)
        .multiply(decomposed.skew)
        .multiply(decomposed.scale);
    final PdfRectangle xRect =
        matrix.applyToRectangle(PdfRectangle(x, y, width, height));

    if (_isAutoPaging) {
      final List<int> pages =
          _jsPagesOf(<Map<String, dynamic>>[_jsRectElement(xRect)]);
      if (pages.isEmpty) return;
      final int min = pages.first;
      final int max = pages.last;
      for (int i = min; i < max + 1; i++) {
        doc.setPage(i);
        final ({double previousPageHeightSum, double topMargin}) o =
            _jsPageOffsets(i);
        final double dy = -o.previousPageHeightSum +
            o.topMargin +
            _ctx.prevPageLastElemOffset;
        _jsRedrawClipPath('fill', dy);
        final Map<String, dynamic> rect = _jsPathPositionRedo(
            <Map<String, dynamic>>[_jsRectElement(xRect)],
            posX + margin[3],
            dy)[0];
        final bool needsClipping = (i > min || i < max) && _hasMargins;
        if (needsClipping) _jsBeginMarginClip();
        doc.addImage(img, 'JPEG', _num(rect, 'x'), _num(rect, 'y'),
            _num(rect, 'w'), _num(rect, 'h'), null, null, angle);
        if (needsClipping) doc.restoreGraphicsState();
      }
    } else {
      doc.addImage(
          img, 'JPEG', xRect.x, xRect.y, xRect.w, xRect.h, null, null, angle);
    }
  }
}

/// A subpath of jsPDF `drawPaths` (`moves`).
class _JsMove {
  final bool isBegin;
  final bool isClose;
  final bool isArc;
  final Map<String, dynamic>? start;
  final List<List<double>> deltas = <List<double>>[];
  final List<Map<String, dynamic>> abs = <Map<String, dynamic>>[];

  _JsMove.begin()
      : isBegin = true,
        isClose = false,
        isArc = false,
        start = null;

  _JsMove.close()
      : isBegin = false,
        isClose = true,
        isArc = false,
        start = null;

  _JsMove.start(this.start)
      : isBegin = false,
        isClose = false,
        isArc = false;

  _JsMove.arc()
      : isBegin = false,
        isClose = false,
        isArc = true,
        start = null;
}
