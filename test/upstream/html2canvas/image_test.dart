// Port of html2canvas src/css/types/__tests__/image-tests.ts.
//
// The mocked `Context` is a [Html2CanvasContext] with a [MapResourceCache].
library;

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:test/test.dart';

import 'js_shape.dart';

Object? parse(Html2CanvasContext context, String value) =>
    js(parseImage(Parser.parseValue(value), context));
Color colorParse(Html2CanvasContext context, String value) =>
    parseColorValue(Parser.parseValue(value));

Map<String, Object?> stop(Color color, [Map<String, Object>? stop]) =>
    <String, Object?>{'color': color, 'stop': stop};

Map<String, Object> percentage(double number) => <String, Object>{
      'type': TokenType.percentageToken,
      'number': number,
      'flags': flagInteger,
    };

Map<String, Object> px(double number) => <String, Object>{
      'type': TokenType.dimensionToken,
      'number': number,
      'flags': flagInteger,
      'unit': 'px',
    };

void main() {
  group('types', () {
    late Html2CanvasContext context;
    setUp(() {
      context = createContext();
    });

    group('<image>', () {
      group('parsing', () {
        group('url', () {
          test('url(test.jpg)', () {
            expect(
                parse(context, 'url(http://example.com/test.jpg)'),
                <String, Object>{
                  'url': 'http://example.com/test.jpg',
                  'type': CssImageType.url,
                });
          });
          test('url("test.jpg")', () {
            expect(
                parse(context, 'url("http://example.com/test.jpg")'),
                <String, Object>{
                  'url': 'http://example.com/test.jpg',
                  'type': CssImageType.url,
                });
          });
        });
        group('linear-gradient', () {
          test('linear-gradient(#f69d3c, #3f87a6)', () {
            expect(
                parse(context, 'linear-gradient(#f69d3c, #3f87a6)'),
                <String, Object?>{
                  'angle': deg(180),
                  'type': CssImageType.linearGradient,
                  'stops': <Object>[
                    stop(pack(0xf6, 0x9d, 0x3c, 1)),
                    stop(pack(0x3f, 0x87, 0xa6, 1)),
                  ],
                });
          });
          test('linear-gradient(yellow, blue)', () {
            expect(
                parse(context, 'linear-gradient(yellow, blue)'),
                <String, Object?>{
                  'angle': deg(180),
                  'type': CssImageType.linearGradient,
                  'stops': <Object>[
                    stop(colorParse(context, 'yellow')),
                    stop(colorParse(context, 'blue')),
                  ],
                });
          });
          test('linear-gradient(to bottom, yellow, blue)', () {
            expect(
                parse(context, 'linear-gradient(to bottom, yellow, blue)'),
                <String, Object?>{
                  'angle': deg(180),
                  'type': CssImageType.linearGradient,
                  'stops': <Object>[
                    stop(colorParse(context, 'yellow')),
                    stop(colorParse(context, 'blue')),
                  ],
                });
          });
          test('linear-gradient(180deg, yellow, blue)', () {
            expect(
                parse(context, 'linear-gradient(180deg, yellow, blue)'),
                <String, Object?>{
                  'angle': deg(180),
                  'type': CssImageType.linearGradient,
                  'stops': <Object>[
                    stop(colorParse(context, 'yellow')),
                    stop(colorParse(context, 'blue')),
                  ],
                });
          });
          test('linear-gradient(to top, blue, yellow)', () {
            expect(
                parse(context, 'linear-gradient(to top, blue, yellow)'),
                <String, Object?>{
                  'angle': 0,
                  'type': CssImageType.linearGradient,
                  'stops': <Object>[
                    stop(colorParse(context, 'blue')),
                    stop(colorParse(context, 'yellow')),
                  ],
                });
          });
          test('linear-gradient(to top right, blue, yellow)', () {
            expect(
                parse(context, 'linear-gradient(to top right, blue, yellow)'),
                <String, Object?>{
                  'angle': <Object>[
                    <String, Object>{
                      'type': TokenType.percentageToken,
                      'number': 100,
                      'flags': 4,
                    },
                    <String, Object>{
                      'type': TokenType.numberToken,
                      'number': 0,
                      'flags': 4,
                    },
                  ],
                  'type': CssImageType.linearGradient,
                  'stops': <Object>[
                    stop(colorParse(context, 'blue')),
                    stop(colorParse(context, 'yellow')),
                  ],
                });
          });
          test('linear-gradient(to bottom, yellow 0%, blue 100%)', () {
            expect(
                parse(context,
                    'linear-gradient(to bottom, yellow 0%, blue 100%)'),
                <String, Object?>{
                  'angle': deg(180),
                  'type': CssImageType.linearGradient,
                  'stops': <Object>[
                    stop(colorParse(context, 'yellow'), percentage(0)),
                    stop(colorParse(context, 'blue'), percentage(100)),
                  ],
                });
          });
          test(
              'linear-gradient(to top left, lightpink, lightpink 5px, white 5px, white 10px)',
              () {
            expect(
                parse(context,
                    'linear-gradient(to top left, lightpink, lightpink 5px, white 5px, white 10px)'),
                <String, Object?>{
                  'angle': <Object>[
                    <String, Object>{
                      'type': TokenType.percentageToken,
                      'number': 100,
                      'flags': 4,
                    },
                    <String, Object>{
                      'type': TokenType.percentageToken,
                      'number': 100,
                      'flags': 4,
                    },
                  ],
                  'type': CssImageType.linearGradient,
                  'stops': <Object>[
                    stop(colorParse(context, 'lightpink')),
                    stop(colorParse(context, 'lightpink'), px(5)),
                    stop(colorParse(context, 'white'), px(5)),
                    stop(colorParse(context, 'white'), px(10)),
                  ],
                });
          });
        });
        group('-prefix-linear-gradient', () {
          test(
              '-webkit-linear-gradient(left, #cedbe9 0%, #aac5de 17%, #3a8bc2 84%, #26558b 100%)',
              () {
            expect(
                parse(context,
                    '-webkit-linear-gradient(left, #cedbe9 0%, #aac5de 17%, #3a8bc2 84%, #26558b 100%)'),
                <String, Object?>{
                  'angle': deg(90),
                  'type': CssImageType.linearGradient,
                  'stops': <Object>[
                    stop(colorParse(context, '#cedbe9'), percentage(0)),
                    stop(colorParse(context, '#aac5de'), percentage(17)),
                    stop(colorParse(context, '#3a8bc2'), percentage(84)),
                    stop(colorParse(context, '#26558b'), percentage(100)),
                  ],
                });
          });
          test('-moz-linear-gradient(top, #cce5f4 0%, #00263c 100%)', () {
            expect(
                parse(context,
                    '-moz-linear-gradient(top, #cce5f4 0%, #00263c 100%)'),
                <String, Object?>{
                  'angle': deg(180),
                  'type': CssImageType.linearGradient,
                  'stops': <Object>[
                    stop(colorParse(context, '#cce5f4'), percentage(0)),
                    stop(colorParse(context, '#00263c'), percentage(100)),
                  ],
                });
          });
        });
      });
    });
  });
}
