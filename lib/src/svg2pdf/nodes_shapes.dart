part of 'svg2pdf.dart';

/// Base class of the basic shapes and paths (svg2pdf.js `GeometryNode`).
abstract class GeometryNode extends GraphicsNode {
  final bool _hasMarkers;
  SvgPath? _cachedPath;

  /// Creates the node; [hasMarkers] enables `marker-*` handling.
  GeometryNode(bool hasMarkers, super.element, super.children)
      : _hasMarkers = hasMarkers;

  @override
  void renderCore(Context context) {
    final SvgPath? cached = _getCachedPath(context);
    if (cached == null || cached.segments.isEmpty) return;
    SvgPath path = cached;
    if (context.withinClipPath) {
      // svg2pdf.js transforms the cached path in place, which accumulates
      // when a clip path is applied more than once; work on a copy.
      path = cached.copy()..transform(context.transform);
    } else {
      context.pdf.setCurrentTransformationMatrix(context.transform);
    }
    final Fill? fill = context.attributeState.fill;
    if (!context.withinClipPath &&
        fill is GradientFill &&
        fill.gradient.hasVaryingStopOpacity(context.styleSheets)) {
      // Dart-only: exact stop opacities through a soft mask.
      final PatternData data = fill.getFillData(this, context)!;
      final List<double> box = getBoundingBox(context);
      final double margin = math.max(1, math.max(box[2], box[3]) * 0.05);
      final SvgPath drawn = path;
      _StopOpacityMask.fill(
          context,
          fill,
          data,
          <double>[
            box[0] - margin,
            box[1] - margin,
            box[2] + 2 * margin,
            box[3] + 2 * margin
          ],
          () => drawn.draw(context),
          evenOdd: getAttribute(element, context.styleSheets, 'fill-rule') ==
              'evenodd');
      _strokeOnly(context, path);
    } else {
      path.draw(context);
      fillOrStroke(context);
    }
    if (_hasMarkers) _drawMarkers(context, path);
  }

  /// Strokes [path] (after a soft-masked gradient fill).
  void _strokeOnly(Context context, SvgPath path) {
    final AttributeState state = context.attributeState;
    final Fill? strokePaint = state.stroke;
    if (strokePaint == null || state.strokeWidth == 0) return;
    path.draw(context);
    if (strokePaint is GradientFill) {
      _GradientStroke.apply(this, strokePaint, context);
    } else if (strokePaint is PatternFill) {
      _TilingStroke.apply(this, strokePaint, context);
    }
    context.pdf.stroke();
  }

  /// The geometry, or `null` when nothing is drawn.
  SvgPath? getPath(Context context);

  SvgPath? _getCachedPath(Context context) =>
      _cachedPath ?? (_cachedPath = getPath(context));

  void _drawMarkers(Context context, SvgPath path) {
    final MarkerList markers = getMarkers(path, context);
    markers.draw(context.clone(transform: context.pdf.unitMatrix));
  }

  /// Paints the current path with the fill/stroke of [context].
  void fillOrStroke(Context context) {
    if (context.withinClipPath) return;
    final JsPdf pdf = context.pdf;
    final Fill? fill = context.attributeState.fill;
    final bool stroke = context.attributeState.stroke != null &&
        context.attributeState.strokeWidth != 0;
    final PatternData? fillData = fill?.getFillData(this, context);
    final bool isNodeFillRuleEvenOdd =
        getAttribute(element, context.styleSheets, 'fill-rule') == 'evenodd';

    final Fill? strokePaint = context.attributeState.stroke;
    if (stroke && strokePaint is GradientFill) {
      _GradientStroke.apply(this, strokePaint, context);
    } else if (stroke && strokePaint is PatternFill) {
      _TilingStroke.apply(this, strokePaint, context);
    }

    // This is a workaround for symbols that are used multiple times with
    // different fill/stroke attributes. All paths within symbols are both
    // filled and stroked and we set the fill/stroke to transparent if the
    // use element has fill/stroke="none".
    if ((fill != null && stroke) || context.withinUse) {
      if (isNodeFillRuleEvenOdd) {
        pdf.fillStrokeEvenOdd(fillData);
      } else {
        pdf.fillStroke(fillData);
      }
    } else if (fill != null) {
      if (isNodeFillRuleEvenOdd) {
        pdf.fillEvenOdd(fillData);
      } else {
        pdf.fill(fillData);
      }
    } else if (stroke) {
      pdf.stroke();
    } else {
      pdf.discardPath();
    }
  }

  @override
  List<double> getBoundingBoxCore(Context context) {
    final SvgPath? path = _getCachedPath(context);
    if (path == null || path.segments.isEmpty) return <double>[0, 0, 0, 0];
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;
    double x = 0, y = 0;
    for (final PathSegment seg in path.segments) {
      if (seg is MoveTo) {
        x = seg.x;
        y = seg.y;
      } else if (seg is LineTo) {
        x = seg.x;
        y = seg.y;
      }
      if (seg is CurveTo) {
        minX = <double>[minX, x, seg.x1, seg.x2, seg.x].reduce(math.min);
        maxX = <double>[maxX, x, seg.x1, seg.x2, seg.x].reduce(math.max);
        minY = <double>[minY, y, seg.y1, seg.y2, seg.y].reduce(math.min);
        maxY = <double>[maxY, y, seg.y1, seg.y2, seg.y].reduce(math.max);
        x = seg.x;
        y = seg.y;
      } else {
        minX = math.min(minX, x);
        maxX = math.max(maxX, x);
        minY = math.min(minY, y);
        maxY = math.max(maxY, y);
      }
    }
    return <double>[minX, minY, maxX - minX, maxY - minY];
  }

  /// Computes the markers of [path] (svg2pdf.js `getMarkers`).
  MarkerList getMarkers(SvgPath path, Context context) {
    String? markerStart =
        getAttribute(element, context.styleSheets, 'marker-start');
    String? markerMid =
        getAttribute(element, context.styleSheets, 'marker-mid');
    String? markerEnd =
        getAttribute(element, context.styleSheets, 'marker-end');
    final String? marker = getAttribute(element, context.styleSheets, 'marker');
    if (marker != null) {
      markerStart ??= marker;
      markerMid ??= marker;
      markerEnd ??= marker;
    }

    final MarkerList markers = MarkerList();
    if (markerStart == null && markerMid == null && markerEnd == null) {
      return markers;
    }
    final String? startId = iriReferenceId(markerStart);
    final String? midId = iriReferenceId(markerMid);
    final String? endId = iriReferenceId(markerEnd);

    final List<PathSegment> list = path.segments;
    List<double> prevAngle = <double>[1, 0];
    List<double> curAngle;
    MoveTo? first;
    List<double> firstAngle = <double>[1, 0];
    PathSegment? last;
    List<double> xy(PathSegment s) {
      if (s is MoveTo) return <double>[s.x, s.y];
      if (s is LineTo) return <double>[s.x, s.y];
      if (s is CurveTo) return <double>[s.x, s.y];
      return <double>[0, 0];
    }

    bool isPoint(PathSegment? s) => s is MoveTo || s is LineTo || s is CurveTo;

    for (int i = 0; i < list.length; i++) {
      final PathSegment curr = list[i];

      final bool hasStartMarker = startId != null &&
          (i == 1 || (curr is! MoveTo && i > 0 && list[i - 1] is MoveTo));
      if (hasStartMarker) {
        for (int index = 0; index < list.length; index++) {
          if (last == null && list[index] is Close && index > i) {
            final PathSegment tmp = list[index - 1];
            last = isPoint(tmp) ? tmp : null;
          }
        }
      }
      final bool hasEndMarker = endId != null &&
          (i == list.length - 1 ||
              (curr is! MoveTo &&
                  i + 1 < list.length &&
                  list[i + 1] is MoveTo));
      final bool hasMidMarker =
          midId != null && i > 0 && !(i == 1 && list[i - 1] is MoveTo);

      final PathSegment? prev = i > 0 ? list[i - 1] : null;
      if (isPoint(prev)) {
        final List<double> prevXY = xy(prev!);
        if (curr is CurveTo) {
          if (hasStartMarker) {
            markers.addMarker(Marker(
                startId,
                prevXY,
                getAngle(last != null ? xy(last) : prevXY,
                    <double>[curr.x1, curr.y1]),
                isStart: true));
          }
          if (hasEndMarker) {
            markers.addMarker(Marker(
                endId,
                <double>[curr.x, curr.y],
                getAngle(
                    <double>[curr.x2, curr.y2], <double>[curr.x, curr.y])));
          }
          if (hasMidMarker) {
            curAngle = getDirectionVector(prevXY, <double>[curr.x1, curr.y1]);
            curAngle = prev is MoveTo
                ? curAngle
                : normalizeVector(addVectors(prevAngle, curAngle));
            markers.addMarker(
                Marker(midId, prevXY, math.atan2(curAngle[1], curAngle[0])));
          }
          prevAngle = getDirectionVector(
              <double>[curr.x2, curr.y2], <double>[curr.x, curr.y]);
        } else if (curr is MoveTo || curr is LineTo) {
          final List<double> currXY = xy(curr);
          curAngle = getDirectionVector(prevXY, currXY);
          if (hasStartMarker) {
            final List<double> angle =
                last != null ? getDirectionVector(xy(last), currXY) : curAngle;
            markers.addMarker(Marker(
                startId, prevXY, math.atan2(angle[1], angle[0]),
                isStart: true));
          }
          if (hasEndMarker) {
            markers.addMarker(
                Marker(endId, currXY, math.atan2(curAngle[1], curAngle[0])));
          }
          if (hasMidMarker) {
            final List<double> angle = curr is MoveTo
                ? prevAngle
                : prev is MoveTo
                    ? curAngle
                    : normalizeVector(addVectors(prevAngle, curAngle));
            markers.addMarker(
                Marker(midId, prevXY, math.atan2(angle[1], angle[0])));
          }
          prevAngle = curAngle;
        } else if (curr is Close) {
          final List<double> firstXY =
              first == null ? <double>[0, 0] : <double>[first.x, first.y];
          curAngle = getDirectionVector(prevXY, firstXY);
          if (hasMidMarker) {
            final List<double> angle = prev is MoveTo
                ? curAngle
                : normalizeVector(addVectors(prevAngle, curAngle));
            markers.addMarker(
                Marker(midId, prevXY, math.atan2(angle[1], angle[0])));
          }
          if (hasEndMarker) {
            final List<double> angle =
                normalizeVector(addVectors(curAngle, firstAngle));
            markers.addMarker(
                Marker(endId, firstXY, math.atan2(angle[1], angle[0])));
          }
          prevAngle = curAngle;
        }
      } else {
        first = curr is MoveTo ? curr : null;
        final PathSegment? next = i + 1 < list.length ? list[i + 1] : null;
        if (first != null && isPoint(next)) {
          firstAngle =
              getDirectionVector(<double>[first.x, first.y], xy(next!));
        }
      }
    }
    return markers;
  }
}

/// `<path>`.
class PathNode extends GeometryNode {
  /// Creates the node.
  PathNode(SvgXmlElement node, List<SvgNode> children)
      : super(true, node, children);

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeIsVisible(this, parentVisible, context);

  @override
  SvgPath? getPath(Context context) =>
      SvgPath.fromPathData(getAttribute(element, context.styleSheets, 'd'));
}

/// `<rect>`.
class Rect extends GeometryNode {
  /// Creates the node.
  Rect(SvgXmlElement element, List<SvgNode> children)
      : super(false, element, children);

  @override
  SvgPath? getPath(Context context) {
    String? a(String name) => getAttribute(element, context.styleSheets, name);
    final Viewport vp = context.viewport;
    final double fs = context.attributeState.fontSize;
    final double w =
        _lengthOr0(a('width'), percentBase: vp.width, fontSize: fs);
    final double h =
        _lengthOr0(a('height'), percentBase: vp.height, fontSize: fs);
    if (!w.isFinite || w <= 0 || !h.isFinite || h <= 0) return null;

    final String? rxAttr = a('rx');
    final String? ryAttr = a('ry');
    double rx = math.min(
        _lengthOr0(_orStr(rxAttr, () => ryAttr),
            percentBase: rxAttr != null ? vp.width : vp.height, fontSize: fs),
        w * 0.5);
    double ry = math.min(
        _lengthOr0(_orStr(ryAttr, () => rxAttr),
            percentBase: ryAttr != null ? vp.height : vp.width, fontSize: fs),
        h * 0.5);
    if (rx.isNaN || rx < 0) rx = 0;
    if (ry.isNaN || ry < 0) ry = 0;

    double x = _lengthOr0(a('x'), percentBase: vp.width, fontSize: fs);
    double y = _lengthOr0(a('y'), percentBase: vp.height, fontSize: fs);

    const double arc = 4 / 3 * (math.sqrt2 - 1);
    if (rx == 0 && ry == 0) {
      return SvgPath()
          .moveTo(x, y)
          .lineTo(x + w, y)
          .lineTo(x + w, y + h)
          .lineTo(x, y + h)
          .close();
    }
    final SvgPath path = SvgPath();
    path.moveTo(x += rx, y);
    path.lineTo(x += w - 2 * rx, y);
    path.curveTo(
        x + rx * arc, y, x + rx, y + (ry - ry * arc), x += rx, y += ry);
    path.lineTo(x, y += h - 2 * ry);
    path.curveTo(x, y + ry * arc, x - rx * arc, y + ry, x -= rx, y += ry);
    path.lineTo(x += -w + 2 * rx, y);
    path.curveTo(x - rx * arc, y, x - rx, y - ry * arc, x -= rx, y -= ry);
    path.lineTo(x, y += -h + 2 * ry);
    path.curveTo(x, y - ry * arc, x + rx * arc, y - ry, x += rx, y -= ry);
    path.close();
    return path;
  }

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeIsVisible(this, parentVisible, context);
}

/// Common base of `<circle>` and `<ellipse>`.
abstract class EllipseBase extends GeometryNode {
  /// Creates the node.
  EllipseBase(SvgXmlElement element, List<SvgNode> children)
      : super(false, element, children);

  /// Horizontal radius.
  double getRx(Context context);

  /// Vertical radius.
  double getRy(Context context);

  @override
  SvgPath? getPath(Context context) {
    final double rx = getRx(context);
    final double ry = getRy(context);
    if (!rx.isFinite || rx <= 0 || !ry.isFinite || ry <= 0) return null;

    final Viewport vp = context.viewport;
    final double fs = context.attributeState.fontSize;
    final double x = _lengthOr0(
        getAttribute(element, context.styleSheets, 'cx'),
        percentBase: vp.width,
        fontSize: fs);
    final double y = _lengthOr0(
        getAttribute(element, context.styleSheets, 'cy'),
        percentBase: vp.height,
        fontSize: fs);

    final double lx = 4 / 3 * (math.sqrt2 - 1) * rx;
    final double ly = 4 / 3 * (math.sqrt2 - 1) * ry;
    return SvgPath()
        .moveTo(x + rx, y)
        .curveTo(x + rx, y - ly, x + lx, y - ry, x, y - ry)
        .curveTo(x - lx, y - ry, x - rx, y - ly, x - rx, y)
        .curveTo(x - rx, y + ly, x - lx, y + ry, x, y + ry)
        .curveTo(x + lx, y + ry, x + rx, y + ly, x + rx, y);
  }

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeIsVisible(this, parentVisible, context);
}

/// `<circle>`.
class Circle extends EllipseBase {
  /// Creates the node.
  Circle(super.element, super.children);

  double _r(Context context) =>
      _lengthOr0(getAttribute(element, context.styleSheets, 'r'),
          percentBase: _diagonal(context.viewport),
          fontSize: context.attributeState.fontSize);

  @override
  double getRx(Context context) => _r(context);

  @override
  double getRy(Context context) => _r(context);
}

/// `<ellipse>`.
class Ellipse extends EllipseBase {
  /// Creates the node.
  Ellipse(super.element, super.children);

  @override
  double getRx(Context context) =>
      _lengthOr0(getAttribute(element, context.styleSheets, 'rx'),
          percentBase: context.viewport.width,
          fontSize: context.attributeState.fontSize);

  @override
  double getRy(Context context) =>
      _lengthOr0(getAttribute(element, context.styleSheets, 'ry'),
          percentBase: context.viewport.height,
          fontSize: context.attributeState.fontSize);
}

/// `<line>`.
class Line extends GeometryNode {
  /// Creates the node.
  Line(SvgXmlElement node, List<SvgNode> children)
      : super(true, node, children);

  @override
  SvgPath? getPath(Context context) {
    if (context.withinClipPath || context.attributeState.stroke == null) {
      return null;
    }
    final Viewport vp = context.viewport;
    double l(String name, double base) =>
        _lengthOr0(_attr(element, name), percentBase: base);
    final double x1 = l('x1', vp.width), y1 = l('y1', vp.height);
    final double x2 = l('x2', vp.width), y2 = l('y2', vp.height);
    if (!(_truthy(x1) || _truthy(x2) || _truthy(y1) || _truthy(y2))) {
      return null;
    }
    return SvgPath().moveTo(x1, y1).lineTo(x2, y2);
  }

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeIsVisible(this, parentVisible, context);

  @override
  void fillOrStroke(Context context) {
    context.attributeState.fill = null;
    super.fillOrStroke(context);
  }
}

/// Common base of `<polyline>` and `<polygon>` (svg2pdf.js `Traverse`).
abstract class Traverse extends GeometryNode {
  final bool _closed;

  /// Creates the node.
  Traverse(bool closed, SvgXmlElement node, List<SvgNode> children)
      : _closed = closed,
        super(true, node, children);

  @override
  SvgPath? getPath(Context context) {
    final String? pointsAttr = _attr(element, 'points');
    if (pointsAttr == null || pointsAttr.isEmpty) return null;
    final List<List<double>> points = parsePointsString(pointsAttr);
    final SvgPath path = SvgPath();
    if (points.isEmpty) return path;
    path.moveTo(points[0][0], points[0][1]);
    for (int i = 1; i < points.length; i++) {
      path.lineTo(points[i][0], points[i][1]);
    }
    if (_closed) path.close();
    return path;
  }

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeIsVisible(this, parentVisible, context);

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;

  /// Parses a `points` attribute into coordinate pairs.
  static List<List<double>> parsePointsString(String string) {
    final List<double> floats = parseFloats(string);
    final List<List<double>> result = <List<double>>[];
    for (int i = 0; i < floats.length - 1; i += 2) {
      result.add(<double>[floats[i], floats[i + 1]]);
    }
    return result;
  }
}

/// `<polygon>`.
class Polygon extends Traverse {
  /// Creates the node.
  Polygon(SvgXmlElement node, List<SvgNode> children)
      : super(true, node, children);
}

/// `<polyline>`.
class Polyline extends Traverse {
  /// Creates the node.
  Polyline(SvgXmlElement node, List<SvgNode> children)
      : super(false, node, children);
}

// ===========================================================================
// Markers (svg2pdf.js markerlist.ts)
// ===========================================================================

/// A marker instance at a path vertex.
class Marker {
  /// Marker id.
  final String id;

  /// Vertex.
  final List<double> anchor;

  /// Path direction at the vertex (radians).
  final double angle;

  /// Whether this is a `marker-start` instance (for `auto-start-reverse`).
  final bool isStart;

  /// Creates a marker instance.
  Marker(this.id, this.anchor, this.angle, {this.isStart = false});
}

/// Markers of one path (svg2pdf.js `MarkerList`).
class MarkerList {
  /// The markers.
  final List<Marker> markers = <Marker>[];

  /// Adds [marker].
  void addMarker(Marker marker) => markers.add(marker);

  /// Draws all markers as form XObjects.
  void draw(Context context) {
    for (final Marker marker in markers) {
      final SvgNode? node = context.refsHandler.get(marker.id);
      if (node is! MarkerNode) continue;
      double angle = marker.angle;
      // Dart-only: honour `orient` (svg2pdf.js always uses `auto`).
      final String orient = (_attr(node.element, 'orient') ?? '0').trim();
      if (orient == 'auto-start-reverse') {
        if (marker.isStart) angle += math.pi;
      } else if (orient != 'auto') {
        final double degrees = jsParseFloat(orient);
        angle = degrees.isNaN ? 0 : degrees * math.pi / 180;
        if (orient.endsWith('rad')) angle = degrees;
        if (orient.endsWith('grad')) angle = degrees * math.pi / 200;
        if (orient.endsWith('turn')) angle = degrees * 2 * math.pi;
      }
      final double cos = math.cos(angle);
      final double sin = math.sin(angle);
      // position at and rotate around anchor
      PdfMatrix tf =
          PdfMatrix(cos, sin, -sin, cos, marker.anchor[0], marker.anchor[1]);
      // scale with stroke-width (unless markerUnits="userSpaceOnUse")
      final bool userSpace =
          _attr(node.element, 'markerUnits') == 'userSpaceOnUse';
      final double sw = userSpace ? 1 : context.attributeState.strokeWidth;
      tf = context.pdf.matrixMult(PdfMatrix(sw, 0, 0, sw, 0, 0), tf);
      tf = context.pdf.matrixMult(tf, context.transform);

      // as the marker is already scaled by the current line width we must
      // not apply the line width twice!
      context.pdf.saveGraphicsState();
      context.refsHandler.getRendered(marker.id, null, (SvgNode n) {
        (n as MarkerNode).apply(context);
      });
      context.pdf.doFormObject(context.refsHandler.resourceKey(marker.id), tf);
      context.pdf.restoreGraphicsState();
    }
  }
}
