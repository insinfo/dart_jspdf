// Helpers shared by the html2canvas unit test ports.
//
// html2canvas' tests compare plain JavaScript objects with `deepEqual` /
// `deepStrictEqual`. [js] converts the Dart port's typed values (tokens,
// images, color stops, shadows) into the same plain shape (maps keyed like
// the TypeScript interfaces), so expectations can be written as in upstream.
library;

import 'package:jspdf/src/html2canvas/html2canvas.dart';

/// `{} as Context` / `new Context(...)` (with the mocked `cache.addImage`)
/// of the upstream tests.
Html2CanvasContext createContext() =>
    Html2CanvasContext(cache: MapResourceCache());

/// Converts a Dart value of the html2canvas port to its upstream shape.
Object? js(Object? value) {
  if (value is List) {
    return value.map(js).toList();
  }
  if (value is DimensionToken) {
    return <String, Object?>{
      'type': value.type,
      'number': value.number,
      'flags': value.flags,
      'unit': value.unit,
    };
  }
  if (value is NumberValueToken) {
    return <String, Object?>{
      'type': value.type,
      'number': value.number,
      'flags': value.flags,
    };
  }
  if (value is HashToken) {
    return <String, Object?>{
      'type': value.type,
      'flags': value.flags,
      'value': value.value,
    };
  }
  if (value is StringValueToken) {
    return <String, Object?>{'type': value.type, 'value': value.value};
  }
  if (value is UnicodeRangeToken) {
    return <String, Object?>{
      'type': value.type,
      'start': value.start,
      'end': value.end,
    };
  }
  if (value is CssToken) {
    return <String, Object?>{'type': value.type};
  }
  if (value is CssFunction) {
    return <String, Object?>{
      'type': value.type,
      'name': value.name,
      'values': js(value.values),
    };
  }
  if (value is CssUrlImage) {
    return <String, Object?>{'url': value.url, 'type': value.type};
  }
  if (value is CssLinearGradientImage) {
    return <String, Object?>{
      'angle': js(value.angle),
      'type': value.type,
      'stops': js(value.stops),
    };
  }
  if (value is CssRadialGradientImage) {
    return <String, Object?>{
      'type': value.type,
      'shape': value.shape,
      // Upstream `size` is either a CSSRadialExtent or a LengthPercentage[].
      'size': value.extent ?? js(value.sizeLengths),
      'position': js(value.position),
      'stops': js(value.stops),
    };
  }
  if (value is UnprocessedGradientColorStop) {
    return <String, Object?>{'color': value.color, 'stop': js(value.stop)};
  }
  if (value is TextShadowItem) {
    return <String, Object?>{
      'color': value.color,
      'offsetX': js(value.offsetX),
      'offsetY': js(value.offsetY),
      'blur': js(value.blur),
    };
  }
  return value;
}
