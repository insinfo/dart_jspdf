import 'dart:math' as math;

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:test/test.dart';

CssParsedDeclaration decl(Map<String, String> props) =>
    CssParsedDeclaration.fromMap(props);

void main() {
  group('Tokenizer / Parser', () {
    test('tokenizes dimensions, percentages, numbers, idents and functions',
        () {
      final List<CssValue> values = Parser.parseValues(
          '12.5px 50% -3 solid rgb(1, 2, 3) #fff url(a.png)');
      final List<CssValue> tokens = values.where(nonWhiteSpace).toList();
      expect(tokens[0], isA<DimensionToken>());
      expect((tokens[0] as DimensionToken).number, 12.5);
      expect((tokens[0] as DimensionToken).unit, 'px');
      expect(tokens[1].type, TokenType.percentageToken);
      expect((tokens[2] as NumberValueToken).number, -3);
      expect(isIdentWithValue(tokens[3], 'solid'), isTrue);
      expect(tokens[4], isA<CssFunction>());
      expect((tokens[4] as CssFunction).name, 'rgb');
      expect(tokens[5], isA<HashToken>());
      expect((tokens[6] as StringValueToken).type, TokenType.urlToken);
      expect((tokens[6] as StringValueToken).value, 'a.png');
    });

    test('strings, escapes, comments and exponent numbers', () {
      final List<CssValue> tokens =
          Parser.parseValues('"a\\"b" /* comment */ \'c\' 1e2 url( "x y.png" )')
              .where(nonWhiteSpace)
              .toList();
      expect((tokens[0] as StringValueToken).value, 'a"b');
      expect((tokens[1] as StringValueToken).value, 'c');
      expect((tokens[2] as NumberValueToken).number, 100);
      expect((tokens[3] as StringValueToken).value, 'x y.png');
    });

    test('parseComponentValue rejects multiple values', () {
      expect(() => Parser.parseValue('a b'), throwsA(isA<CssSyntaxError>()));
      expect(() => Parser.parseValue(''), throwsA(isA<CssSyntaxError>()));
    });

    test('parseFunctionArgs splits on commas', () {
      final CssFunction fn = Parser.parseValue('f(a b, c)') as CssFunction;
      final List<List<CssValue>> args = parseFunctionArgs(fn.values);
      expect(args.length, 2);
      expect(args[0].length, 2);
    });
  });

  group('color', () {
    test('hex, rgb, rgba, hsl and named colors', () {
      expect(parseColor('#f00'), 0xff0000ff);
      expect(parseColor('#00ff0080'), pack(0, 255, 0, 0x80 / 255));
      expect(parseColor('rgb(1, 2, 3)'), 0x010203ff);
      expect(parseColor('rgba(255,0,0,0.5)'), pack(255, 0, 0, 0.5));
      expect(parseColor('rgb(0 0 255 / 50%)'), pack(0, 0, 255, 0.5));
      expect(parseColor('hsl(120, 100%, 50%)'), 0x00ff00ff);
      expect(parseColor('RebeccaPurple'), 0x663399ff);
      expect(parseColor('transparent'), 0);
      expect(parseColor('unknowncolor'), 0);
    });

    test('asString and components', () {
      expect(asString(0xff8000ff), 'rgb(255,128,0)');
      expect(asString(pack(10, 20, 30, 0.5)), startsWith('rgba(10,20,30,0.50'));
      expect(colorRed(0x12345678), 0x12);
      expect(colorGreen(0x12345678), 0x34);
      expect(colorBlue(0x12345678), 0x56);
      expect(colorAlpha(0x12345678), 0x78);
      expect(isTransparent(0xffffff00), isTrue);
    });
  });

  group('lengths', () {
    test('getAbsoluteValue', () {
      expect(getAbsoluteValue(Parser.parseValue('10px') as LengthPercentage, 0),
          10);
      expect(
          getAbsoluteValue(Parser.parseValue('50%') as LengthPercentage, 200),
          100);
      expect(getAbsoluteValue(Parser.parseValue('2em') as LengthPercentage, 0),
          32);
      expect(getAbsoluteValueForTuple(<LengthPercentage>[fiftyPercent], 10, 20),
          <double>[5, 10]);
    });

    test('angles', () {
      expect(
          parseAngle(Parser.parseValue('90deg')), closeTo(math.pi / 2, 1e-9));
      expect(parseAngle(Parser.parseValue('0.5turn')), closeTo(math.pi, 1e-9));
      expect(parseAngle(Parser.parseValue('200grad')), closeTo(math.pi, 1e-9));
    });
  });

  group('CssParsedDeclaration', () {
    test('defaults for an empty declaration', () {
      final CssParsedDeclaration s = decl(<String, String>{});
      expect(s.backgroundColor, 0);
      expect(s.display, Display.inlineBlock);
      expect(s.opacity, 1);
      expect(s.transform, isNull);
      expect(s.zIndex.auto, isTrue);
      expect(s.isVisible(), isTrue);
      expect(s.paintOrder, PaintOrderLayer.values);
    });

    test('borders: widths, styles, colors and radii', () {
      final CssParsedDeclaration s = decl(<String, String>{
        'border-top-width': '2px',
        'border-left-width': '1.5px',
        'border-top-style': 'dashed',
        'border-right-style': 'dotted',
        'border-bottom-style': 'double',
        'border-left-style': 'none',
        'border-top-color': 'rgb(255, 0, 0)',
        'border-top-left-radius': '4px 8px',
        'border-bottom-right-radius': '50%',
      });
      expect(s.borderTopWidth, 2);
      expect(s.borderLeftWidth, 1.5);
      expect(s.borderRightWidth, 0);
      expect(s.borderTopStyle, BorderStyle.dashed);
      expect(s.borderRightStyle, BorderStyle.dotted);
      expect(s.borderBottomStyle, BorderStyle.double);
      expect(s.borderLeftStyle, BorderStyle.none);
      expect(s.borderTopColor, 0xff0000ff);
      expect(s.borderTopLeftRadius.map((LengthPercentage l) => l.number),
          <double>[4, 8]);
      expect(s.borderBottomRightRadius.single.type, TokenType.percentageToken);
    });

    test('padding, display, position, float, overflow, visibility', () {
      final CssParsedDeclaration s = decl(<String, String>{
        'padding-top': '10px',
        'padding-left': '5%',
        'display': 'list-item',
        'position': 'absolute',
        'float': 'left',
        'overflow': 'hidden auto',
        'visibility': 'hidden',
        'z-index': '3',
        'opacity': '0.5',
      });
      expect(s.paddingTop.number, 10);
      expect(s.paddingLeft.type, TokenType.percentageToken);
      expect(containsFlag(s.display, Display.listItem), isTrue);
      expect(s.position, CssPosition.absolute);
      expect(s.float, CssFloat.left);
      expect(s.overflowX, Overflow.hidden);
      expect(s.overflowY, Overflow.auto);
      expect(s.isVisible(), isFalse);
      expect(s.zIndex.order, 3);
      expect(s.isPositionedWithZIndex(), isTrue);
      expect(s.opacity, 0.5);
      expect(decl(<String, String>{'display': 'none'}).isVisible(), isFalse);
      expect(
          decl(<String, String>{'display': 'inline'}).isInlineLevel(), isTrue);
    });

    test('fonts and text', () {
      final CssParsedDeclaration s = decl(<String, String>{
        'font-family': '"Times New Roman", Arial, sans-serif',
        'font-size': '16px',
        'font-weight': '700',
        'font-style': 'italic',
        'font-variant': 'small-caps',
        'letter-spacing': '2px',
        'line-height': '24px',
        'text-align': 'center',
        'text-decoration-line': 'underline line-through',
        'text-decoration-color': 'blue',
        'text-transform': 'uppercase',
        'text-shadow': '1px 2px 3px red',
        'color': '#333',
      });
      expect(
          s.fontFamily, <String>["'Times New Roman'", 'Arial', 'sans-serif']);
      expect(s.fontSize.number, 16);
      expect(s.fontWeight, 700);
      expect(s.fontStyle, FontStyle.italic);
      expect(s.fontVariant, <String>['small-caps']);
      expect(s.letterSpacing, 2);
      expect(computeLineHeight(s.lineHeight, 16), 24);
      expect(computeLineHeight(Parser.parseValue('normal'), 10), 12);
      expect(computeLineHeight(Parser.parseValue('1.5'), 10), 15);
      expect(s.textAlign, TextAlign.center);
      expect(s.textDecorationLine, <TextDecorationLine>[
        TextDecorationLine.underline,
        TextDecorationLine.lineThrough
      ]);
      expect(s.textDecorationColor, 0x0000ffff);
      expect(s.textTransform, TextTransform.uppercase);
      expect(s.textShadow.single.offsetY.number, 2);
      expect(s.textShadow.single.color, 0xff0000ff);
      expect(s.color, 0x333333ff);
    });

    test('text-decoration shorthand fallback and color fallback', () {
      final CssParsedDeclaration s = decl(<String, String>{
        'text-decoration': 'underline solid rgb(1, 2, 3)',
        'color': 'red',
      });
      expect(s.textDecorationLine,
          <TextDecorationLine>[TextDecorationLine.underline]);
      expect(s.textDecorationColor, 0xff0000ff);
    });

    test('background: color, image list, gradients, position, repeat, size',
        () {
      final CssParsedDeclaration s = decl(<String, String>{
        'background-color': 'rgba(0, 0, 0, 0.25)',
        'background-image':
            'url("a.png"), linear-gradient(to right, red, blue 80%), radial-gradient(circle at center, red, blue)',
        'background-position': '10px 50%, 0% 0%',
        'background-repeat': 'no-repeat, repeat-x',
        'background-size': 'cover, 10px auto',
        'background-clip': 'padding-box',
        'background-origin': 'content-box',
      });
      expect(colorAlpha(s.backgroundColor), 64);
      expect(s.backgroundImage.length, 3);
      expect((s.backgroundImage[0] as CssUrlImage).url, 'a.png');
      final CssLinearGradientImage linear =
          s.backgroundImage[1] as CssLinearGradientImage;
      expect(linear.angle, closeTo(math.pi / 2, 1e-9));
      expect(linear.stops.length, 2);
      expect(linear.stops[1].stop!.number, 80);
      final CssRadialGradientImage radial =
          s.backgroundImage[2] as CssRadialGradientImage;
      expect(radial.shape, CssRadialShape.circle);
      expect(radial.position.single.number, 50);
      expect(s.backgroundPosition[0][0].number, 10);
      expect(s.backgroundRepeat, <BackgroundRepeat>[
        BackgroundRepeat.noRepeat,
        BackgroundRepeat.repeatX
      ]);
      expect(isIdentWithValue(s.backgroundSize[0][0], 'cover'), isTrue);
      expect(s.backgroundClip, <BackgroundBox>[BackgroundBox.paddingBox]);
      expect(s.backgroundOrigin, <BackgroundBox>[BackgroundBox.contentBox]);
    });

    test('transform matrix, matrix3d and transform-origin', () {
      final CssParsedDeclaration s = decl(<String, String>{
        'transform': 'matrix(1, 0, 0, 1, 10, 20)',
        'transform-origin': '5px 6px',
      });
      expect(s.transform, <double>[1, 0, 0, 1, 10, 20]);
      expect(s.isTransformed(), isTrue);
      expect(s.transformOrigin.map((LengthPercentage l) => l.number),
          <double>[5, 6]);
      expect(
          decl(<String, String>{
            'transform':
                'matrix3d(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 7, 8, 0, 1)'
          }).transform,
          <double>[1, 0, 0, 1, 7, 8]);
      // Unsupported functions fall back to no transform instead of throwing.
      expect(decl(<String, String>{'transform': 'rotate(45deg)'}).transform,
          isNull);
    });

    test('box-shadow and list styles', () {
      final CssParsedDeclaration s = decl(<String, String>{
        'box-shadow': 'rgb(0, 0, 0) 2px 3px 4px 1px, inset 1px 1px red',
        'list-style-type': 'upper-roman',
        'list-style-position': 'inside',
      });
      expect(s.boxShadow.length, 2);
      expect(s.boxShadow[0].offsetX.number, 2);
      expect(s.boxShadow[0].spread.number, 1);
      expect(s.boxShadow[1].inset, isTrue);
      expect(s.listStyleType, ListStyleType.upperRoman);
      expect(s.listStylePosition, ListStylePosition.inside);
    });
  });

  group('gradients', () {
    test('processColorStops fills gaps and clamps', () {
      final CssLinearGradientImage g = parseImage(
              Parser.parseValue('linear-gradient(red, lime, blue 100px)'))
          as CssLinearGradientImage;
      final List<GradientColorStop> stops = processColorStops(g.stops, 200);
      expect(
          stops.map((GradientColorStop s) => s.stop), <double>[0, 0.25, 0.5]);
    });

    test('calculateGradientDirection for 180deg', () {
      final List<double> d = calculateGradientDirection(math.pi, 100, 50);
      expect(d[0], closeTo(50, 1e-9));
      expect(d[1], closeTo(50, 1e-9));
      expect(d[3], closeTo(0, 1e-9));
      expect(d[4], closeTo(50, 1e-9));
    });

    test('prefixed and webkit gradients', () {
      final CssLinearGradientImage p = parseImage(
              Parser.parseValue('-webkit-linear-gradient(left, red, blue)'))
          as CssLinearGradientImage;
      expect(p.angle, closeTo(math.pi / 2, 1e-9));
      final CssImage w = parseImage(Parser.parseValue(
          '-webkit-gradient(linear, left top, left bottom, from(red), to(blue))'));
      expect((w as CssLinearGradientImage).stops.length, 2);
    });

    test('calculateRadius', () {
      final CssRadialGradientImage r = parseImage(Parser.parseValue(
              'radial-gradient(circle closest-side, red, blue)'))
          as CssRadialGradientImage;
      expect(calculateRadius(r, 50, 25, 100, 50), <double>[25, 25]);
    });
  });

  group('counters', () {
    test('createCounterText', () {
      expect(createCounterText(3, ListStyleType.decimal, true), '3. ');
      expect(createCounterText(123, ListStyleType.decimal, false), '123');
      expect(
          createCounterText(7, ListStyleType.decimalLeadingZero, true), '07. ');
      expect(createCounterText(14, ListStyleType.upperRoman, true), 'XIV. ');
      expect(createCounterText(4, ListStyleType.lowerRoman, false), 'iv');
      expect(createCounterText(1, ListStyleType.lowerAlpha, true), 'a. ');
      expect(createCounterText(27, ListStyleType.upperAlpha, false), 'AA');
      expect(createCounterText(2, ListStyleType.lowerGreek, false), 'β');
      expect(createCounterText(1, ListStyleType.disc, true), '• ');
      expect(createCounterText(11, ListStyleType.cjkIdeographic, false), '一十一');
      expect(createCounterText(5000, ListStyleType.upperRoman, false), '5000');
    });

    test('CounterState', () {
      final CounterState state = CounterState();
      final List<String> reset = state.parse(
          counterIncrement: null,
          counterReset: const <MapEntry<String, int>>[
            MapEntry<String, int>('c', 0)
          ]);
      state.parse(counterIncrement: const <MapEntry<String, int>>[
        MapEntry<String, int>('c', 2)
      ], counterReset: const <MapEntry<String, int>>[]);
      expect(state.getCounterValue('c'), 2);
      state.pop(reset);
      expect(state.getCounterValues('c'), isEmpty);
    });
  });

  group('text helpers', () {
    test('breakWords keeps separators', () {
      final CssParsedDeclaration s = decl(<String, String>{});
      expect(breakWords('Hello  big world', s),
          <String>['Hello', ' ', ' ', 'big', ' ', 'world']);
      expect(breakText('ab', decl(<String, String>{'letter-spacing': '1px'})),
          <String>['a', 'b']);
      expect(segmentGraphemes('éx'), <String>['é', 'x']);
    });

    test('applyTextTransform', () {
      expect(applyTextTransform('hello world-x', TextTransform.capitalize),
          'Hello World-X');
      expect(applyTextTransform('Ab', TextTransform.lowercase), 'ab');
    });
  });
}
