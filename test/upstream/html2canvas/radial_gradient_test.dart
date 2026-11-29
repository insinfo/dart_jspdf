// Port of html2canvas
// src/css/types/functions/__tests__/radial-gradient.ts.
//
// Upstream calls the internal `radialGradient(context, fn.values)`; the Dart
// port keeps that function private and dispatches to it from [parseImage]
// for `radial-gradient(...)` functions, which is what is called here.
library;

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:test/test.dart';

import 'js_shape.dart';

Object? parse(String value) {
  final CssFunction fn = Parser.parseValues(value)[0] as CssFunction;
  expect(fn.name, 'radial-gradient');
  return js(parseImage(fn, createContext()));
}

Color colorParse(String value) => parseColorValue(Parser.parseValue(value));

void main() {
  group('functions', () {
    group('radial-gradient', () {
      group('parsing', () {
        test(
            'radial-gradient(circle closest-side, #3f87a6, #ebf8e1, #f69d3c)',
            () => expect(
                    parse(
                        'radial-gradient(ellipse closest-side, #3f87a6, #ebf8e1, #f69d3c)'),
                    <String, Object?>{
                      'type': CssImageType.radialGradient,
                      'shape': CssRadialShape.ellipse,
                      'size': CssRadialExtent.closestSide,
                      'position': <Object>[],
                      'stops': <Object>[
                        <String, Object?>{
                          'color': colorParse('#3f87a6'),
                          'stop': null,
                        },
                        <String, Object?>{
                          'color': colorParse('#ebf8e1'),
                          'stop': null,
                        },
                        <String, Object?>{
                          'color': colorParse('#f69d3c'),
                          'stop': null,
                        },
                      ],
                    }));
        test(
            'radial-gradient(circle at center, red 0, blue, green 100%)',
            () => expect(
                    parse(
                        'radial-gradient(circle at center, red 0, blue, green 100%)'),
                    <String, Object?>{
                      'type': CssImageType.radialGradient,
                      'shape': CssRadialShape.circle,
                      'size': CssRadialExtent.farthestCorner,
                      'position': js(<NumberValueToken>[fiftyPercent]),
                      'stops': <Object>[
                        <String, Object?>{
                          'color': colorParse('red'),
                          'stop': <String, Object>{
                            'type': TokenType.numberToken,
                            'number': 0,
                            'flags': 4,
                          },
                        },
                        <String, Object?>{
                          'color': colorParse('blue'),
                          'stop': null,
                        },
                        <String, Object?>{
                          'color': colorParse('green'),
                          'stop': <String, Object>{
                            'type': TokenType.percentageToken,
                            'number': 100,
                            'flags': 4,
                          },
                        },
                      ],
                    }));
        test(
            'radial-gradient(circle at 100%, #333, #333 50%, #eee 75%, #333 75%)',
            () => expect(
                    parse(
                        'radial-gradient(circle at 100%, #333, #333 50%, #eee 75%, #333 75%)'),
                    <String, Object?>{
                      'type': CssImageType.radialGradient,
                      'shape': CssRadialShape.circle,
                      'size': CssRadialExtent.farthestCorner,
                      'position': js(<NumberValueToken>[hundredPercent]),
                      'stops': <Object>[
                        <String, Object?>{
                          'color': colorParse('#333'),
                          'stop': null,
                        },
                        <String, Object?>{
                          'color': colorParse('#333'),
                          'stop': <String, Object>{
                            'type': TokenType.percentageToken,
                            'number': 50,
                            'flags': 4,
                          },
                        },
                        <String, Object?>{
                          'color': colorParse('#eee'),
                          'stop': <String, Object>{
                            'type': TokenType.percentageToken,
                            'number': 75,
                            'flags': 4,
                          },
                        },
                        <String, Object?>{
                          'color': colorParse('#333'),
                          'stop': <String, Object>{
                            'type': TokenType.percentageToken,
                            'number': 75,
                            'flags': 4,
                          },
                        },
                      ],
                    }));
        test(
            'radial-gradient(20px, red, blue)',
            () => expect(
                    parse('radial-gradient(20px, red, blue)'),
                    <String, Object?>{
                      'type': CssImageType.radialGradient,
                      'shape': CssRadialShape.circle,
                      'size': <Object>[
                        <String, Object>{
                          'type': TokenType.dimensionToken,
                          'number': 20,
                          'flags': 4,
                          'unit': 'px',
                        },
                      ],
                      'position': <Object>[],
                      'stops': <Object>[
                        <String, Object?>{
                          'color': colorParse('red'),
                          'stop': null,
                        },
                        <String, Object?>{
                          'color': colorParse('blue'),
                          'stop': null,
                        },
                      ],
                    }));
      });
    });
  });
}
