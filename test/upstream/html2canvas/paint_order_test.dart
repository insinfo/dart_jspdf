// Port of html2canvas src/css/property-descriptors/__tests__/paint-order.ts.
library;

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:test/test.dart';

List<PaintOrderLayer> paintOrderParse(String value) =>
    parsePaintOrder(Parser.parseValues(value));

void main() {
  group('property-descriptors', () {
    group('paint-order', () {
      test(
          'none',
          () => expect(paintOrderParse('none'), <PaintOrderLayer>[
                PaintOrderLayer.fill,
                PaintOrderLayer.stroke,
                PaintOrderLayer.markers,
              ]));

      test(
          'EMPTY',
          () => expect(paintOrderParse(''), <PaintOrderLayer>[
                PaintOrderLayer.fill,
                PaintOrderLayer.stroke,
                PaintOrderLayer.markers,
              ]));

      test(
          'other values',
          () => expect(paintOrderParse('other values'), <PaintOrderLayer>[
                PaintOrderLayer.fill,
                PaintOrderLayer.stroke,
                PaintOrderLayer.markers,
              ]));

      test(
          'normal',
          () => expect(paintOrderParse('normal'), <PaintOrderLayer>[
                PaintOrderLayer.fill,
                PaintOrderLayer.stroke,
                PaintOrderLayer.markers,
              ]));

      test(
          'stroke',
          () => expect(paintOrderParse('stroke'), <PaintOrderLayer>[
                PaintOrderLayer.stroke,
                PaintOrderLayer.fill,
                PaintOrderLayer.markers,
              ]));

      test(
          'fill',
          () => expect(paintOrderParse('fill'), <PaintOrderLayer>[
                PaintOrderLayer.fill,
                PaintOrderLayer.stroke,
                PaintOrderLayer.markers,
              ]));

      test(
          'markers',
          () => expect(paintOrderParse('markers'), <PaintOrderLayer>[
                PaintOrderLayer.markers,
                PaintOrderLayer.fill,
                PaintOrderLayer.stroke,
              ]));

      test(
          'stroke fill',
          () => expect(paintOrderParse('stroke fill'), <PaintOrderLayer>[
                PaintOrderLayer.stroke,
                PaintOrderLayer.fill,
                PaintOrderLayer.markers,
              ]));

      test(
          'markers stroke',
          () => expect(paintOrderParse('markers stroke'), <PaintOrderLayer>[
                PaintOrderLayer.markers,
                PaintOrderLayer.stroke,
                PaintOrderLayer.fill,
              ]));

      test(
          'markers stroke fill',
          () =>
              expect(paintOrderParse('markers stroke fill'), <PaintOrderLayer>[
                PaintOrderLayer.markers,
                PaintOrderLayer.stroke,
                PaintOrderLayer.fill,
              ]));

      test(
          'stroke fill markers',
          () =>
              expect(paintOrderParse('stroke fill markers'), <PaintOrderLayer>[
                PaintOrderLayer.stroke,
                PaintOrderLayer.fill,
                PaintOrderLayer.markers,
              ]));
    });
  });
}
