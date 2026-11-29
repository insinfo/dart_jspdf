// Port of html2canvas
// src/css/property-descriptors/__tests__/background-tests.ts.
//
// The mocked `Context` (whose `cache.addImage` is a jest spy) is a
// [Html2CanvasContext] with a [MapResourceCache], which records every
// `addImage` call in `requested`.
library;

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:test/test.dart';

import 'js_shape.dart';

Object? backgroundImageParse(Html2CanvasContext context, String value) =>
    js(parseBackgroundImage(Parser.parseValues(value), context));

List<String> addImageCalls(Html2CanvasContext context) =>
    (context.cache as MapResourceCache).requested;

void main() {
  group('property-descriptors', () {
    late Html2CanvasContext context;
    setUp(() {
      context = createContext();
    });
    group('background-image', () {
      test('none', () {
        expect(backgroundImageParse(context, 'none'), <Object>[]);
        expect(addImageCalls(context), isEmpty);
      });

      test('url(test.jpg), url(test2.jpg)', () {
        expect(
          backgroundImageParse(
            context,
            'url(http://example.com/test.jpg), url(http://example.com/test2.jpg)',
          ),
          <Object>[
            <String, Object>{
              'url': 'http://example.com/test.jpg',
              'type': CssImageType.url,
            },
            <String, Object>{
              'url': 'http://example.com/test2.jpg',
              'type': CssImageType.url,
            },
          ],
        );
        expect(addImageCalls(context), contains('http://example.com/test.jpg'));
        expect(
          addImageCalls(context),
          contains('http://example.com/test2.jpg'),
        );
      });

      test(
          "linear-gradient(to bottom, rgba(255,255,0,0.5), rgba(0,0,255,0.5)), url('https://html2canvas.hertzen.com')",
          () {
        expect(
          backgroundImageParse(
            context,
            "linear-gradient(to bottom, rgba(255,255,0,0.5), rgba(0,0,255,0.5)), url('https://html2canvas.hertzen.com')",
          ),
          <Object>[
            <String, Object?>{
              'angle': deg(180),
              'type': CssImageType.linearGradient,
              'stops': <Object>[
                <String, Object?>{
                  'color': pack(255, 255, 0, 0.5),
                  'stop': null
                },
                <String, Object?>{'color': pack(0, 0, 255, 0.5), 'stop': null},
              ],
            },
            <String, Object>{
              'url': 'https://html2canvas.hertzen.com',
              'type': CssImageType.url,
            },
          ],
        );
      });
    });
  });
}
