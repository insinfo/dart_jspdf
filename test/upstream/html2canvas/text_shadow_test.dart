// Port of html2canvas src/css/property-descriptors/__tests__/text-shadow.ts.
library;

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:test/test.dart';

import 'js_shape.dart';

Object? textShadowParse(String value) =>
    js(parseTextShadow(Parser.parseValues(value)));
Color colorParse(String value) => parseColorValue(Parser.parseValue(value));
Map<String, Object> dimension(double number, String unit) => <String, Object>{
      'flags': flagInteger,
      'number': number,
      'unit': unit,
      'type': TokenType.dimensionToken,
    };
final Object? zeroLengthShape = js(zeroLength);

void main() {
  group('property-descriptors', () {
    group('text-shadow', () {
      test('none', () => expect(textShadowParse('none'), <Object>[]));

      test(
          '1px 1px 2px pink',
          () => expect(textShadowParse('1px 1px 2px pink'), <Object?>[
                <String, Object?>{
                  'color': colorParse('pink'),
                  'offsetX': dimension(1, 'px'),
                  'offsetY': dimension(1, 'px'),
                  'blur': dimension(2, 'px'),
                },
              ]));

      test(
          '#fc0 1px 0 10px',
          () => expect(textShadowParse('#fc0 1px 0 10px'), <Object?>[
                <String, Object?>{
                  'color': colorParse('#fc0'),
                  'offsetX': dimension(1, 'px'),
                  'offsetY': zeroLengthShape,
                  'blur': dimension(10, 'px'),
                },
              ]));

      test(
          '5px 5px #558abb',
          () => expect(textShadowParse('5px 5px #558abb'), <Object?>[
                <String, Object?>{
                  'color': colorParse('#558abb'),
                  'offsetX': dimension(5, 'px'),
                  'offsetY': dimension(5, 'px'),
                  'blur': zeroLengthShape,
                },
              ]));

      test(
          'white 2px 5px',
          () => expect(textShadowParse('white 2px 5px'), <Object?>[
                <String, Object?>{
                  'color': colorParse('#fff'),
                  'offsetX': dimension(2, 'px'),
                  'offsetY': dimension(5, 'px'),
                  'blur': zeroLengthShape,
                },
              ]));

      // Upstream reuses the name 'white 2px 5px' for this case.
      test(
          'white 2px 5px',
          () => expect(textShadowParse('5px 10px'), <Object?>[
                <String, Object?>{
                  'color': transparentColor,
                  'offsetX': dimension(5, 'px'),
                  'offsetY': dimension(10, 'px'),
                  'blur': zeroLengthShape,
                },
              ]));

      test(
          '1px 1px 2px red, 0 0 1em blue, 0 0 2em blue',
          () => expect(
                  textShadowParse(
                      '1px 1px 2px red, 0 0 1em blue, 0 0 2em blue'),
                  <Object?>[
                    <String, Object?>{
                      'color': colorParse('red'),
                      'offsetX': dimension(1, 'px'),
                      'offsetY': dimension(1, 'px'),
                      'blur': dimension(2, 'px'),
                    },
                    <String, Object?>{
                      'color': colorParse('blue'),
                      'offsetX': zeroLengthShape,
                      'offsetY': zeroLengthShape,
                      'blur': dimension(1, 'em'),
                    },
                    <String, Object?>{
                      'color': colorParse('blue'),
                      'offsetX': zeroLengthShape,
                      'offsetY': zeroLengthShape,
                      'blur': dimension(2, 'em'),
                    },
                  ]));
    });
  });
}
