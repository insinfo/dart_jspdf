// Port of html2canvas src/css/types/__tests__/color-tests.ts.
library;

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:test/test.dart';

Color parse(String value) => parseColorValue(Parser.parseValue(value));

void main() {
  group('types', () {
    group('<color>', () {
      group('parsing', () {
        test('#000', () => expect(parse('#000'), pack(0, 0, 0, 1)));
        test('#0000', () => expect(parse('#0000'), pack(0, 0, 0, 0)));
        test('#000f', () => expect(parse('#000f'), pack(0, 0, 0, 1)));
        test('#fff', () => expect(parse('#fff'), pack(255, 255, 255, 1)));
        test('#000000', () => expect(parse('#000000'), pack(0, 0, 0, 1)));
        test('#00000000', () => expect(parse('#00000000'), pack(0, 0, 0, 0)));
        test('#ffffff', () => expect(parse('#ffffff'), pack(255, 255, 255, 1)));
        test('#ffffffff',
            () => expect(parse('#ffffffff'), pack(255, 255, 255, 1)));
        test('#7FFFD4', () => expect(parse('#7FFFD4'), pack(127, 255, 212, 1)));
        test('#f0ffff', () => expect(parse('#f0ffff'), pack(240, 255, 255, 1)));
        test('transparent',
            () => expect(parse('transparent'), pack(0, 0, 0, 0)));
        test('bisque', () => expect(parse('bisque'), pack(255, 228, 196, 1)));
        test('BLUE', () => expect(parse('BLUE'), pack(0, 0, 255, 1)));
        test('rgb(1, 3, 5)',
            () => expect(parse('rgb(1, 3, 5)'), pack(1, 3, 5, 1)));
        test('rgb(0% 0% 0%)',
            () => expect(parse('rgb(0% 0% 0%)'), pack(0, 0, 0, 1)));
        test('rgb(50% 50% 50%)',
            () => expect(parse('rgb(50% 50% 50%)'), pack(128, 128, 128, 1)));
        test(
            'rgba(50% 50% 50% 50%)',
            () => expect(
                parse('rgba(50% 50% 50% 50%)'), pack(128, 128, 128, 0.5)));
        test('rgb(100% 100% 100%)',
            () => expect(parse('rgb(100% 100% 100%)'), pack(255, 255, 255, 1)));
        test('rgb(222 111 50)',
            () => expect(parse('rgb(222 111 50)'), pack(222, 111, 50, 1)));
        test('rgba(200, 3, 5, 1)',
            () => expect(parse('rgba(200, 3, 5, 1)'), pack(200, 3, 5, 1)));
        test(
            'rgba(222, 111, 50, 0.22)',
            () => expect(
                parse('rgba(222, 111, 50, 0.22)'), pack(222, 111, 50, 0.22)));
        test(
            'rgba(222 111 50 0.123)',
            () => expect(
                parse('rgba(222 111 50 0.123)'), pack(222, 111, 50, 0.123)));
        test('hsl(270,60%,70%)',
            () => expect(parse('hsl(270,60%,70%)'), parse('rgb(178,132,224)')));
        test(
            'hsl(270, 60%, 70%)',
            () =>
                expect(parse('hsl(270, 60%, 70%)'), parse('rgb(178,132,224)')));
        test('hsl(270 60% 70%)',
            () => expect(parse('hsl(270 60% 70%)'), parse('rgb(178,132,224)')));
        test(
            'hsl(270deg, 60%, 70%)',
            () => expect(
                parse('hsl(270deg, 60%, 70%)'), parse('rgb(178,132,224)')));
        test(
            'hsl(4.71239rad, 60%, 70%)',
            () => expect(
                parse('hsl(4.71239rad, 60%, 70%)'), parse('rgb(178,132,224)')));
        test(
            'hsl(.75turn, 60%, 70%)',
            () => expect(
                parse('hsl(.75turn, 60%, 70%)'), parse('rgb(178,132,224)')));
        test(
            'hsla(.75turn, 60%, 70%, 50%)',
            () => expect(parse('hsl(.75turn, 60%, 70%, 50%)'),
                parse('rgba(178,132,224, 0.5)')));
      });
      group('util', () {
        group('isTransparent', () {
          test('transparent',
              () => expect(isTransparent(parse('transparent')), true));
          test('#000', () => expect(isTransparent(parse('#000')), false));
          test('#000f', () => expect(isTransparent(parse('#000f')), false));
          test('#0001', () => expect(isTransparent(parse('#0001')), false));
          test('#0000', () => expect(isTransparent(parse('#0000')), true));
        });

        group('toString', () {
          test('transparent',
              () => expect(asString(parse('transparent')), 'rgba(0,0,0,0)'));
          test('#000', () => expect(asString(parse('#000')), 'rgb(0,0,0)'));
          test('#000f', () => expect(asString(parse('#000f')), 'rgb(0,0,0)'));
          // Upstream names this case '#000f' too (it parses '#000c').
          test('#000f',
              () => expect(asString(parse('#000c')), 'rgba(0,0,0,0.8)'));
          test('#fff',
              () => expect(asString(parse('#fff')), 'rgb(255,255,255)'));
          test('#ffff',
              () => expect(asString(parse('#ffff')), 'rgb(255,255,255)'));
          test('#fffc',
              () => expect(asString(parse('#fffc')), 'rgba(255,255,255,0.8)'));
        });
      });
    });
  });
}
