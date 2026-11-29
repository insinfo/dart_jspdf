import 'package:jspdf/src/libs/font_face.dart';
import 'package:test/test.dart';

void main() {
  group('parseFontFamily', () {
    test('parses quoted and unquoted families', () {
      expect(parseFontFamily('"Open Sans", Arial, sans-serif'),
          equals(<String>['Open Sans', 'Arial', 'sans-serif']));
      expect(parseFontFamily("'Times New Roman' ,serif"),
          equals(<String>['Times New Roman', 'serif']));
    });

    test('falls back to times on invalid input or empty', () {
      expect(parseFontFamily(''), equals(<String>['times']));
      expect(parseFontFamily('"unterminated'), equals(<String>['times']));
      expect(parseFontFamily('Arial Black'), equals(<String>['times']));
      expect(parseFontFamily('12px'), equals(<String>['times']));
    });

    test('maps system fonts', () {
      expect(parseFontFamily('caption'), equals(<String>['times']));
      expect(parseFontFamily('status-bar'), equals(<String>['times']));
    });
  });

  group('normalizeFontFace', () {
    test('normalizes family, weight, style and stretch', () {
      final NormalizedFontFace face = normalizeFontFace(const FontFace(
        family: '"Roboto"',
        weight: 'bold',
        style: 'italic',
        stretch: 'condensed',
      ));
      expect(face.family, 'roboto');
      expect(face.weight, 700);
      expect(face.style, 'italic');
      expect(face.stretch, 'condensed');
      expect(face.ref,
          const FontFaceRef(name: 'roboto', style: 'condensed italic 700'));
    });

    test('invalid values fall back to defaults', () {
      final NormalizedFontFace face = normalizeFontFace(const FontFace(
          family: 'X', weight: 450, style: 'slanted', stretch: 'huge'));
      expect(face.weight, 400);
      expect(face.style, 'normal');
      expect(face.stretch, 'normal');
      expect(
          normalizeFontFace(const FontFace(family: 'X', weight: '600')).weight,
          600);
      expect(normalizeFontFace(const FontFace(family: 'X', weight: 300)).weight,
          300);
    });

    test('keeps explicit ref and src', () {
      final NormalizedFontFace face = normalizeFontFace(const FontFace(
        family: 'Roboto',
        src: <FontFaceSrc>[FontFaceSrc(url: 'roboto.ttf')],
        ref: FontFaceRef(name: 'R', style: 'normal'),
      ));
      expect(face.ref!.name, 'R');
      expect(face.src.single.url, 'roboto.ttf');
    });
  });

  group('resolveFontFace', () {
    final List<FontFace> faces = <FontFace>[
      const FontFace(family: 'Roboto'),
      const FontFace(family: 'Roboto', weight: 700),
      const FontFace(family: 'Roboto', weight: 300),
      const FontFace(family: 'Roboto', style: 'italic'),
      const FontFace(family: 'Roboto', stretch: 'condensed'),
      const FontFace(family: 'times'),
      const FontFace(family: 'helvetica'),
      const FontFace(family: 'helvetica', weight: 'bold'),
    ];
    final FontFaceMap map = buildFontFaceMap(faces);

    NormalizedFontFace resolve(List<FontFace> rules) =>
        resolveFontFace(map, rules);

    test('builds nested map', () {
      expect(map['roboto']!['normal']!['normal']!.keys,
          containsAll(<int>[400, 700, 300]));
      expect(map['roboto']!['condensed']!['normal']![400], isNotNull);
    });

    test('exact match', () {
      expect(
          resolve(const <FontFace>[FontFace(family: 'Roboto', weight: 700)])
              .weight,
          700);
      expect(
          resolve(const <FontFace>[FontFace(family: 'Roboto', style: 'italic')])
              .style,
          'italic');
    });

    test('weight fallback follows CSS rules', () {
      // 500 -> 400 when available.
      expect(
          resolve(const <FontFace>[FontFace(family: 'Roboto', weight: 500)])
              .weight,
          400);
      // 600 -> search upwards first -> 700.
      expect(
          resolve(const <FontFace>[FontFace(family: 'Roboto', weight: 600)])
              .weight,
          700);
      // 200 -> search downwards first (100 missing) then upwards -> 300.
      expect(
          resolve(const <FontFace>[FontFace(family: 'Roboto', weight: 200)])
              .weight,
          300);
      // 900 -> upwards missing, downwards -> 700.
      expect(
          resolve(const <FontFace>[FontFace(family: 'Roboto', weight: 900)])
              .weight,
          700);
    });

    test('style fallback: oblique -> italic', () {
      expect(
          resolve(const <FontFace>[
            FontFace(family: 'Roboto', style: 'oblique')
          ]).style,
          'italic');
    });

    test('stretch fallback', () {
      expect(
          resolve(const <FontFace>[
            FontFace(family: 'Roboto', stretch: 'extra-condensed')
          ]).stretch,
          'condensed');
      expect(
          resolve(const <FontFace>[
            FontFace(family: 'Roboto', stretch: 'expanded')
          ]).stretch,
          'normal');
    });

    test('first known family wins; generic families are mapped', () {
      expect(
          resolve(const <FontFace>[
            FontFace(family: 'Unknown'),
            FontFace(family: 'sans-serif', weight: 'bold'),
          ]).ref,
          const FontFaceRef(name: 'helvetica', style: 'normal normal 700'));
    });

    test('falls back to default family', () {
      expect(
          resolve(const <FontFace>[FontFace(family: 'Nope')]).family, 'times');
      expect(
          () => resolveFontFace(buildFontFaceMap(const <FontFace>[]),
              const <FontFace>[FontFace(family: 'x')]),
          throwsStateError);
    });

    test('toStyleName', () {
      expect(
          toStyleName(
              normalizeFontFace(const FontFace(family: 'a', weight: 'bold'))),
          '700 normal normal');
    });
  });

  group('fontFacesFromFontList / resolveCssFont', () {
    final Map<String, List<String>> fontList = <String, List<String>>{
      'helvetica': <String>['normal', 'bold', 'italic', 'bolditalic'],
      'times': <String>['normal', 'bold'],
      'custom': <String>['normal normal 400'],
    };

    test('converts jsPDF font list', () {
      final List<FontFace> faces = fontFacesFromFontList(fontList);
      expect(faces.length, 6);
      expect(faces.map((FontFace f) => f.ref!.style),
          containsAll(<String>['normal', 'bold', 'italic', 'bolditalic']));
    });

    test('resolves a CSS font to a registered jsPDF font', () {
      expect(
          resolveCssFont(
              fontFamily: 'Arial, sans-serif',
              fontWeight: 'bold',
              fontStyle: 'italic',
              fontList: fontList),
          const FontFaceRef(name: 'helvetica', style: 'bolditalic'));
      expect(
          resolveCssFont(
              fontFamily: '"My Font", serif',
              fontWeight: 400,
              fontList: fontList),
          const FontFaceRef(name: 'times', style: 'normal'));
      expect(
          resolveCssFont(
              fontFamily: 'My Font',
              fontList: fontList,
              fontFaces: const <FontFace>[
                FontFace(
                    family: 'My Font',
                    ref: FontFaceRef(
                        name: 'custom', style: 'normal normal 400')),
              ]).name,
          'times',
          reason: 'unquoted multi-word family is invalid CSS -> times');
    });
  });
}
