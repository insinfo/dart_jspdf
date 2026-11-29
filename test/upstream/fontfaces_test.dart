// Port of jsPDF test/specs/fontfaces.spec.mjs (src/libs/fontFace.js, ported
// to lib/src/libs/font_face.dart).
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

FontFace fontFace(
        {String family = 'TestFont',
        String? style,
        Object? weight,
        String? stretch}) =>
    FontFace(family: family, style: style, weight: weight, stretch: stretch);

/// JS `Object.assign({}, ...args)`: later defined properties win.
FontFace merge(List<FontFace> faces) {
  String family = 'TestFont';
  String? style;
  Object? weight;
  String? stretch;
  for (final FontFace f in faces) {
    family = f.family;
    style = f.style ?? style;
    weight = f.weight ?? weight;
    stretch = f.stretch ?? stretch;
  }
  return fontFace(
      family: family, style: style, weight: weight, stretch: stretch);
}

/// Jasmine `toEqual` on the plain normalized objects.
Map<String, Object?> _plain(NormalizedFontFace f) => <String, Object?>{
      'family': f.family,
      'style': f.style,
      'weight': f.weight,
      'stretch': f.stretch,
      'src': f.src.map((FontFaceSrc s) => '${s.url}|${s.format}').toList(),
      'ref': <String, String>{'name': f.fontRef.name, 'style': f.fontRef.style},
    };

void expectFace(NormalizedFontFace result, FontFace expected) =>
    expect(_plain(result), _plain(normalizeFontFace(expected)));

final FontFace ultraCondensed = fontFace(stretch: 'ultra-condensed');
final FontFace semiCondensed = fontFace(stretch: 'semi-condensed');
final FontFace condensed = fontFace(stretch: 'condensed');
final FontFace expanded = fontFace(stretch: 'ultra-expanded');
final FontFace semiExpanded = fontFace(stretch: 'semi-expanded');
final FontFace ultraExpanded = fontFace(stretch: 'ultra-expanded');

final FontFace italic = fontFace(style: 'italic');
final FontFace oblique = fontFace(style: 'oblique');
final FontFace normal = fontFace(style: 'normal');

final FontFace w100 = fontFace(weight: 100);
final FontFace w200 = fontFace(weight: 200);
final FontFace w300 = fontFace(weight: 300);
final FontFace w400 = fontFace(weight: 400);
final FontFace w500 = fontFace(weight: 500);
final FontFace w600 = fontFace(weight: 600);
final FontFace w700 = fontFace(weight: 700);
final FontFace w800 = fontFace(weight: 800);
final FontFace w900 = fontFace(weight: 900);
final FontFace wnormal = fontFace(weight: 'normal');
final FontFace wbold = fontFace(weight: 'bold');

void main() {
  group('font-face', () {
    group('stretch', () {
      group('condensed', () {
        test('should pick exact match', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[condensed, expanded, ultraCondensed]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[condensed]);
          expectFace(result, condensed);
        });

        test('should pick more condensed font if exact match not available',
            () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[ultraCondensed, semiExpanded]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[semiCondensed]);
          expectFace(result, ultraCondensed);
        });

        test('should pick expanded font if more condensed font does not exist',
            () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[ultraExpanded]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[semiCondensed]);
          expectFace(result, ultraExpanded);
        });
      });

      group('expanded', () {
        test('should pick exact match', () {
          final FontFaceMap fontFaces = buildFontFaceMap(
              <FontFace>[expanded, ultraExpanded, ultraCondensed]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[expanded]);
          expectFace(result, expanded);
        });

        test('should pick more expanded font if exact match not available', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[ultraExpanded]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[semiExpanded]);
          expectFace(result, ultraExpanded);
        });

        test('should pick condensed font if more condensed does not exist', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[ultraCondensed]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[semiExpanded]);
          expectFace(result, ultraCondensed);
        });
      });

      group('precedence', () {
        test('should prefer matching stretch over matching style and weight',
            () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[condensed, italic, wbold]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[
            merge(<FontFace>[condensed, italic, wbold])
          ]);
          expectFace(result, condensed);
        });
      });
    });

    group('style', () {
      group('italic', () {
        test('should pick italic when exact match is available', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[oblique, italic, normal]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[italic]);
          expectFace(result, italic);
        });

        test('should prefer oblique over normal', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[oblique, normal]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[italic]);
          expectFace(result, oblique);
        });

        test('should use normal when neither italic or oblique is available',
            () {
          final FontFaceMap fontFaces = buildFontFaceMap(<FontFace>[normal]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[italic]);
          expectFace(result, normal);
        });
      });

      group('oblique', () {
        test('should pick oblique when exact match is available', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[italic, oblique, normal]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[oblique]);
          expectFace(result, oblique);
        });

        test('should prefer italic over normal', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[italic, normal]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[oblique]);
          expectFace(result, italic);
        });

        test('should use normal when neither italic or oblique is available',
            () {
          final FontFaceMap fontFaces = buildFontFaceMap(<FontFace>[normal]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[oblique]);
          expectFace(result, normal);
        });
      });

      group('normal', () {
        test('should pick normal when exact match is available', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[italic, oblique, normal]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[normal]);
          expectFace(result, normal);
        });

        test('should prefer oblique over italic', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[italic, oblique]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[normal]);
          expectFace(result, oblique);
        });

        test('should use italic when neither normal or oblique is available',
            () {
          final FontFaceMap fontFaces = buildFontFaceMap(<FontFace>[italic]);
          final NormalizedFontFace result =
              resolveFontFace(fontFaces, <FontFace>[normal]);
          expectFace(result, italic);
        });
      });
    });

    group('font weight', () {
      group('400 and 500', () {
        test('should match exact weight when 400', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[w300, w400, w500]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w400]), w400);
        });

        test('should match exact weight when 500', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[w300, w400, w500]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w500]), w500);
        });

        test(
            'should try font-weight 500 first when desired weight 400 is not '
            'available', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[w300, w500]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w400]), w500);
        });

        test(
            'should pick smaller font-weight when desired weight is 400 and '
            '500 is not available', () {
          final FontFaceMap fontFaces = buildFontFaceMap(<FontFace>[w100]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w400]), w100);
        });

        test('should pick larger font-weight when no smaller is available', () {
          final FontFaceMap fontFaces = buildFontFaceMap(<FontFace>[w900]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w400]), w900);
        });

        test(
            'should try font-weight 400 first when desired weight 500 is not '
            'available', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[w600, w400]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w500]), w400);
        });

        test(
            'should pick larger font-weight when desired weight is 500 and '
            '400 is not available', () {
          final FontFaceMap fontFaces = buildFontFaceMap(<FontFace>[w900]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w500]), w900);
        });

        test('should pick smaller font-weight when no larger is available', () {
          final FontFaceMap fontFaces = buildFontFaceMap(<FontFace>[w100]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w500]), w100);
        });
      });

      group('bold and normal', () {
        test('should resolve normal to font-weight 400', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[w300, w400, w700]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[wnormal]), w400);
        });

        test('should resolve bold to font-weight 700', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[w300, w400, w700]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[wbold]), w700);
        });
      });

      group('weights below 400', () {
        test('should resolve to exact font weight', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[w100, w300]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w300]), w300);
        });

        test(
            'should pick a smaller font-weight when exact match is not '
            'available', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[w700, w200]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w300]), w200);
        });

        test(
            'should pick a larger font-weight when no smaller value is '
            'available', () {
          final FontFaceMap fontFaces = buildFontFaceMap(<FontFace>[w400]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w300]), w400);
        });
      });

      group('weights above 400', () {
        test('should resolve to exact font weight', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[w600, w800]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w600]), w600);
        });

        test(
            'should pick a larger font-weight when exact match is not '
            'available', () {
          final FontFaceMap fontFaces =
              buildFontFaceMap(<FontFace>[w700, w200]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w600]), w700);
        });

        test(
            'should pick a smaller font-weight when no larger value is '
            'available', () {
          final FontFaceMap fontFaces = buildFontFaceMap(<FontFace>[w500]);
          expectFace(resolveFontFace(fontFaces, <FontFace>[w600]), w500);
        });
      });
    });

    group('generic font-faces', () {
      test('should use a default font when there is no match', () {
        final FontFaceMap fontFaces = buildFontFaceMap(<FontFace>[
          fontFace(family: 'first'),
          fontFace(family: 'second'),
          fontFace(family: 'third'),
          fontFace(family: 'times'),
        ]);

        final NormalizedFontFace result = resolveFontFace(
            fontFaces, <FontFace>[fontFace(family: 'nope')],
            defaultFontFamily: 'third');

        expectFace(result, fontFace(family: 'third'));
      });

      const Map<String, String> genericFontFamilies = <String, String>{
        'sans-serif': 'actual-sans-serif',
        'fixed': 'actual-fixed',
        'monospace': 'actual-monospace',
        'terminal': 'actual-terminal',
        'cursive': 'actual-cursive',
        'fantasy': 'actual-fantasy',
        'serif': 'actual-serif',
      };

      for (final String family in genericFontFamilies.keys) {
        test("should match generic '$family' font family", () {
          final FontFaceMap fontFaces = buildFontFaceMap(<FontFace>[
            fontFace(family: 'decoy'),
            fontFace(family: 'actual-$family'),
          ]);

          final NormalizedFontFace result = resolveFontFace(
              fontFaces, <FontFace>[fontFace(family: family)],
              genericFontFamilies: genericFontFamilies);

          expectFace(result, fontFace(family: 'actual-$family'));
        });
      }
    });

    group('font family parser', () {
      const List<String> defaultFont = <String>['times'];

      test('should return default font family on empty input', () {
        expect(parseFontFamily('    '), defaultFont);
      });

      test('should return default font family on non-sensical input', () {
        expect(parseFontFamily(r'@£$∞$§∞|$§∞©£@•$'), defaultFont);
      });

      test(
          'should return default font family when font family contains '
          'illegal characters', () {
        const List<String> invalidStrs = <String>[
          '--no-double-hyphen',
          '-3no-digit-after-hypen',
          '0digits',
          '#£no-illegal-characters',
        ];
        expect(invalidStrs.map(parseFontFamily).toList(),
            invalidStrs.map((_) => defaultFont).toList());
      });

      // If the user has specified a system font, then it's up to the
      // user-agent to pick one.
      test('should return default font if it is a system font', () {
        const List<String> systemFonts = <String>[
          'caption',
          'icon',
          'menu',
          'message-box',
          'small-caption',
          'status-bar',
        ];
        expect(systemFonts.map(parseFontFamily).toList(),
            systemFonts.map((_) => defaultFont).toList());
      });

      test('should return all font families', () {
        final List<String> result = parseFontFamily(
            " 'roboto sans' , \"SourceCode Pro\", Co-mP_l3x   , arial, "
            'sans-serif   ');
        expect(result, <String>[
          'roboto sans',
          'SourceCode Pro',
          'Co-mP_l3x',
          'arial',
          'sans-serif',
        ]);
      });

      test('should allow commas in font name', () {
        expect(parseFontFamily("before, 'name,with,commas', after"),
            <String>['before', 'name,with,commas', 'after']);
      });

      test('should return default on mismatching quotes', () {
        expect(<List<String>>[
          parseFontFamily("'I am not closed"),
          parseFontFamily('"I am not closed either'),
        ], <List<String>>[
          defaultFont,
          defaultFont
        ]);
      });
    });
  });
}
