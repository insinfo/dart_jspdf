import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

/// Verifica se cada entrada da tabela xref aponta para `N 0 obj`.
void expectValidXref(String out) {
  final RegExpMatch? header = RegExp(r'\nxref\n0 (\d+)\n').firstMatch(out);
  expect(header, isNotNull, reason: 'xref table missing');
  final int count = int.parse(header!.group(1)!);
  final List<String> entries =
      out.substring(header.end).split('\n').take(count).toList();
  for (int i = 1; i < count; i++) {
    final int offset = int.parse(entries[i].substring(0, 10));
    expect(out.substring(offset).startsWith('$i 0 obj'), isTrue,
        reason: 'object $i not found at offset $offset');
  }
}

String pageContent(JsPdf pdf, [int page = 1]) =>
    pdf.internal.pages[page].join('\n');

void main() {
  group('path API', () {
    test('moveTo/lineTo/curveTo/close/stroke em pontos PDF', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(
          unit: 'pt', format: <double>[200, 100], orientation: 'l'));
      pdf
        ..moveTo(10, 10)
        ..lineTo(20, 30)
        ..curveTo(1, 2, 3, 4, 5, 6)
        ..close()
        ..stroke();
      final String content = pageContent(pdf);
      expect(content, contains('10. 90. m'));
      expect(content, contains('20. 70. l'));
      expect(content, contains('1. 98. 3. 96. 5. 94. c'));
      expect(content, contains('h\nS'));
    });

    test('fill/fillEvenOdd/fillStroke/fillStrokeEvenOdd/clip/discardPath', () {
      final JsPdf pdf = JsPdf();
      pdf
        ..fill()
        ..fillEvenOdd()
        ..fillStroke()
        ..fillStrokeEvenOdd()
        ..clip()
        ..clipEvenOdd()
        ..discardPath();
      expect(pageContent(pdf), endsWith('f\nf*\nB\nB*\nW\nW*\nn'));
    });

    test('lines com retas e curvas relativas', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(
          unit: 'pt', format: <double>[200, 100], orientation: 'l'));
      pdf.lines(
          <List<num>>[
            <num>[10, 0],
            <num>[0, 0, 5, 5, 10, 10],
          ],
          0,
          0,
          <num>[2, 1],
          'F',
          true);
      final String content = pageContent(pdf);
      expect(content,
          contains('0. 100. m\n20. 100. l\n20. 100. 30. 95. 40. 90. c\nh\nf'));
    });

    test('estilo vazio não pinta (equivale a null do jsPDF)', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'));
      pdf.rect(0, 0, 10, 10, '').clip().discardPath();
      expect(pageContent(pdf), endsWith('re\nW\nn'));
    });

    test('getStyle e setDefaultPathOperation', () {
      final JsPdf pdf = JsPdf();
      expect(pdf.getStyle('F'), 'f');
      expect(pdf.getStyle('DF'), 'B');
      expect(pdf.getStyle('B*'), 'B*');
      expect(pdf.getStyle(null), 'S');
      pdf.setDefaultPathOperation('f');
      expect(pdf.getStyle(null), 'f');
      pdf.setDefaultPathOperation('invalid');
      expect(pdf.getStyle(null), 'f');
      expect(() => pdf.rect(0, 0, 1, 1, 'X'), throwsArgumentError);
    });

    test('line, triangle, roundedRect e circle usam lines/curvas', () {
      final JsPdf pdf =
          JsPdf(const JsPdfOptions(unit: 'pt', format: <double>[100, 100]));
      pdf
        ..line(0, 0, 10, 10)
        ..triangle(0, 0, 10, 0, 5, 5, 'F')
        ..roundedRect(10, 10, 50, 20, 100, 100, 'FD')
        ..circle(50, 50, 10);
      final String content = pageContent(pdf);
      expect(content, contains('0. 100. m\n10. 90. l\nS'));
      expect(content, contains('5. 95. l\n0. 100. l\nh\nf'));
      // raio limitado à metade da largura/altura
      expect(content, contains('35. 90. m'));
      expect(content, contains('60. 50. m'));
    });

    test('path com operações', () {
      final JsPdf pdf =
          JsPdf(const JsPdfOptions(unit: 'pt', format: <double>[100, 100]));
      pdf.path(<Map<String, dynamic>>[
        <String, dynamic>{
          'op': 'm',
          'c': <num>[0, 0]
        },
        <String, dynamic>{
          'op': 'l',
          'c': <num>[10, 0]
        },
        <String, dynamic>{'op': 'h', 'c': <num>[]},
      ]).fill();
      expect(pageContent(pdf), endsWith('0. 100. m\n10. 100. l\nh\nf'));
    });
  });

  group('line/graphics state', () {
    test('setters e getters', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'));
      pdf
        ..setLineWidth(2)
        ..setLineMiterLimit(4)
        ..setMiterLimit(5)
        ..setLineDashPattern(<num>[3, 1], 2)
        ..setLineDash()
        ..setLineCap('round')
        ..setLineJoin('bevel')
        ..setDrawColor(255, 0, 0)
        ..setFillColor('#00ff00')
        ..setTextColor(0, 0, 255);
      expect(pdf.getLineWidth(), 2);
      expect(pdf.getDrawColor(), '#ff0000');
      expect(pdf.getFillColor(), '#00ff00');
      expect(pdf.getTextColor(), '#0000ff');
      final String content = pageContent(pdf);
      expect(content, contains('2. w'));
      expect(content, contains('4. M'));
      expect(content, contains('5. M'));
      expect(content, contains('[3. 1.] 2. d'));
      expect(content, contains('[] 0. d'));
      expect(content, contains('1 J'));
      expect(content, contains('2 j'));
      expect(JsPdf.capJoinStyles['projecting'], 2);
      expect(() => pdf.setLineCap('nope'), throwsArgumentError);
    });

    test('cap/join não padrão são reaplicados em novas páginas', () {
      final JsPdf pdf = JsPdf()
        ..setLineCap(1)
        ..setLineJoin('round')
        ..addPage();
      expect(pageContent(pdf, 2), contains('1 J\n1 j'));
    });

    test('charSpace, lineHeightFactor e lineHeight', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt', fontSize: 10));
      expect(pdf.getCharSpace(), 0);
      expect(pdf.getLineHeightFactor(), 1.15);
      pdf
        ..setCharSpace(2)
        ..setLineHeightFactor(2);
      expect(pdf.getCharSpace(), 2);
      expect(pdf.getLineHeight(), 20);
      pdf.text('a', 10, 10);
      expect(pageContent(pdf), contains('20. TL'));
      expect(pageContent(pdf), contains('2. Tc'));
    });

    test('setGState por apelido e sem repetição', () {
      final JsPdf pdf = JsPdf();
      final String id = pdf.addGState(GState(opacity: 0.5), 'half');
      expect(id, 'GS1');
      pdf
        ..setGState('half')
        ..setGState(GState(opacity: 0.5));
      expect('/GS1 gs'.allMatches(pageContent(pdf)).length, 1);
    });
  });

  group('document metadata', () {
    test('creation date e file id', () {
      final JsPdf pdf = JsPdf()
        ..setCreationDate("D:20240102030405+01'00'")
        ..setFileId('0123456789abcdef0123456789abcdef');
      expect(pdf.getCreationDate(), "D:20240102030405+01'00'");
      final DateTime date = pdf.getCreationDate('jsDate') as DateTime;
      expect(date.year, 2024);
      expect(pdf.getFileId(), '0123456789ABCDEF0123456789ABCDEF');
      final String out = pdf.output() as String;
      expect(out, contains("/CreationDate (D:20240102030405+01'00')"));
      expect(out, contains('/ID [ <0123456789ABCDEF0123456789ABCDEF>'));
      expect(() => pdf.setCreationDate('bad'), throwsArgumentError);
      pdf.setFileId('xyz');
      expect(pdf.getFileId(), hasLength(32));
    });

    test('setPrecision, R2L e comment', () {
      final JsPdf pdf = JsPdf()
        ..setPrecision(4)
        ..setR2L(true)
        ..comment('hello');
      expect(pdf.precision, 4);
      expect(pdf.getR2L(), isTrue);
      // jsPDF `comment` writes `#text` (jspdf.unit.spec.js).
      expect(pageContent(pdf), contains('%hello'));
    });
  });

  group('pages', () {
    test('insertPage, movePage, deletePage e getPageInfo', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'));
      pdf.text('one', 10, 10);
      pdf.addPage(<double>[100, 200]);
      pdf.text('two', 10, 10);
      pdf.insertPage(1);
      expect(pdf.getNumberOfPages(), 3);
      expect(pdf.getCurrentPageInfo().pageNumber, 1);
      expect(pdf.getPageWidth(1), 100);
      expect(pageContent(pdf, 2), contains('(one)'));
      expect(pageContent(pdf, 3), contains('(two)'));

      pdf.movePage(3, 1);
      expect(pageContent(pdf, 1), contains('(two)'));
      pdf.deletePage(1);
      expect(pdf.getNumberOfPages(), 2);
      expect(pageContent(pdf, 2), contains('(one)'));
      expect(pdf.getPageInfo(2).pageNumber, 2);
      expect(() => pdf.getPageInfo(9), throwsArgumentError);

      final String out = pdf.output() as String;
      expectValidXref(out);
      expect(pdf.getPageInfoByObjId(pdf.getPageInfo(2).objId).pageNumber, 2);
    });

    test('setPage atualiza a página ativa e as dimensões', () {
      final JsPdf pdf =
          JsPdf(const JsPdfOptions(unit: 'pt', format: <double>[100, 100]));
      pdf.addPage(<double>[300, 400]);
      pdf.setPage(1);
      expect(pdf.getPageHeight(), 100);
      pdf.addPage();
      expect(pdf.getNumberOfPages(), 3);
      expect(pdf.getCurrentPageInfo().pageNumber, 3);
    });

    test('addPage herda formato e orientação', () {
      final JsPdf pdf =
          JsPdf(const JsPdfOptions(orientation: 'l', format: 'a4'));
      pdf.addPage();
      expect(pdf.getPageWidth(2), greaterThan(pdf.getPageHeight(2)));
      pdf.addPage('a5', 'p');
      expect(pdf.getPageWidth(3), lessThan(pdf.getPageHeight(3)));
    });

    test('setPageWidth/setPageHeight', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'))
        ..setPageWidth(1, 123)
        ..setPageHeight(1, 456);
      expect(pdf.getPageWidth(1), 123);
      expect(pdf.getPageHeight(1), 456);
    });
  });

  group('coordinates and matrices', () {
    test('coordinate strings', () {
      final JsPdf pdf =
          JsPdf(const JsPdfOptions(unit: 'pt', format: <double>[100, 200]));
      expect(pdf.getHorizontalCoordinateString(10), '10.');
      expect(pdf.getVerticalCoordinateString(10), '190.');
    });

    test('matrixMult, unitMatrix e setCurrentTransformationMatrix', () {
      final JsPdf pdf = JsPdf();
      final PdfMatrix m = pdf.matrixMult(
          PdfMatrix(2, 0, 0, 2, 0, 0), PdfMatrix(1, 0, 0, 1, 5, 5));
      expect(m, PdfMatrix(2, 0, 0, 2, 5, 5));
      expect(pdf.unitMatrix.isIdentity, isTrue);
      expect(pdf.identityMatrix.isIdentity, isTrue);
      pdf.setCurrentTransformationMatrix(PdfMatrix(1, 0, 0, 1, 3, 4));
      expect(pageContent(pdf), contains('1. 0. 0. 1. 3. 4. cm'));
    });
  });

  group('advanced API', () {
    test('advancedAPI aplica matriz global e restaura', () {
      final JsPdf pdf =
          JsPdf(const JsPdfOptions(unit: 'pt', format: <double>[100, 100]));
      expect(pdf.isAdvancedAPI(), isFalse);
      pdf.advancedAPI((JsPdf doc) {
        expect(doc.isAdvancedAPI(), isTrue);
        doc.rect(0, 0, 10, 10).fill();
      });
      expect(pdf.isAdvancedAPI(), isFalse);
      final String content = pageContent(pdf);
      expect(content, contains('q\n1. 0. 0. -1. 0. 100. cm'));
      expect(content, contains('0. 0. 10. 10. re\nf\nQ'));
    });

    test('páginas em modo avançado recebem Q de balanceamento', () {
      final JsPdf pdf = JsPdf()..advancedAPI();
      final String out = pdf.output() as String;
      expect(out, contains('\nQ\nendstream'));
    });

    test('trap para APIs exclusivas do modo avançado', () {
      final JsPdf pdf = JsPdf();
      expect(
        () => pdf.addShadingPattern(
          'g',
          ShadingPattern(
              gradientType: 'axial',
              coords: <double>[0, 0, 1, 1],
              colors: <Map<String, dynamic>>[]),
        ),
        throwsStateError,
      );
      expect(
          () => pdf.text('x', 1, 1, transform: PdfMatrix()), throwsStateError);
    });
  });

  group('form objects', () {
    test('begin/end/do/getFormObject', () {
      final JsPdf pdf = JsPdf();
      pdf.advancedAPI((JsPdf doc) {
        doc
          ..beginFormObject(0, 0, 50, 40, PdfMatrix(1, 0, 0, 1, 0, 0))
          ..rect(0, 0, 10, 10, 'F')
          ..endFormObject('box')
          ..doFormObject('box', PdfMatrix(1, 0, 0, 1, 20, 30));
      });
      final FormObjectInfo info = pdf.getFormObject('box');
      expect(info.width, 50);
      expect(info.height, 40);
      expect(pdf.getNumberOfPages(), 1);
      expect(pageContent(pdf), contains('1. 0. 0. 1. 20. 30. cm\n/Xo1 Do\nQ'));
      expect(pageContent(pdf), isNot(contains('0. 0. 10. 10. re')));

      final String out = pdf.output() as String;
      expect(out, contains('/Subtype /Form'));
      expect(out, contains('/BBox [0. 0. 50. 40.]'));
      expect(out, contains('0. 0. 10. 10. re\nf'));
      expect(RegExp(r'/XObject <<\n/Xo1 \d+ 0 R').hasMatch(out), isTrue);
      expectValidXref(out);
    });
  });

  group('patterns', () {
    test('shading pattern com fill(PatternData)', () {
      final JsPdf pdf = JsPdf();
      pdf.advancedAPI((JsPdf doc) {
        doc.addShadingPattern(
          'grad',
          ShadingPattern(
            gradientType: 'axial',
            coords: <double>[0, 0, 100, 0],
            colors: <Map<String, dynamic>>[
              <String, dynamic>{
                'offset': 0.0,
                'color': <int>[255, 0, 0]
              },
              <String, dynamic>{
                'offset': 1.0,
                'color': <int>[0, 0, 255]
              },
            ],
          ),
        );
        doc
          ..rect(0, 0, 100, 50, '')
          ..fill(PatternData(key: 'grad', matrix: doc.unitMatrix));
      });
      expect(pdf.getPatternId('grad'), 'Sh1');
      expect(pageContent(pdf),
          contains('q\nW n\n1. 0. 0. 1. 0. 0. cm\n/Sh1 sh\nQ'));
      final String out = pdf.output() as String;
      expect(out, contains('/ShadingType 2'));
      expect(out, contains('/FunctionType 0'));
      expect(out, contains('/Filter /ASCIIHexDecode'));
      expect(out, contains('ff0000'));
      expect(RegExp(r'/Shading <<\n/Sh1 \d+ 0 R').hasMatch(out), isTrue);
      expectValidXref(out);
    });

    test('tiling pattern com begin/end e uso em fill', () {
      final JsPdf pdf = JsPdf();
      final TilingPattern pattern = TilingPattern(
        boundingBox: <double>[0, 0, 10, 10],
        xStep: 10,
        yStep: 10,
      );
      pdf.advancedAPI((JsPdf doc) {
        doc
          ..beginTilingPattern(pattern)
          ..rect(0, 0, 5, 5, 'F')
          ..endTilingPattern('dots', pattern)
          ..rect(0, 0, 100, 100, '')
          ..fill(const PatternData(key: 'dots'));
      });
      expect(pattern.stream, contains('0. 0. 5. 5. re\nf'));
      expect(pageContent(pdf), contains('/Pattern cs\n/P1 scn\nf\nQ'));
      final String out = pdf.output() as String;
      expect(out, contains('/PatternType 1'));
      expect(out, contains('/XStep 10.'));
      final RegExpMatch? res =
          RegExp(r'/Resources (\d+) 0 R\n').firstMatch(out);
      expect(res, isNotNull);
      expect(out, contains('${res!.group(1)} 0 obj\n<<\n/ProcSet'));
      expect(RegExp(r'/Pattern <<\n/P1 \d+ 0 R').hasMatch(out), isTrue);
      expectValidXref(out);
    });

    test('tiling pattern com matriz cria clone', () {
      final JsPdf pdf = JsPdf();
      final TilingPattern pattern = TilingPattern(
        boundingBox: <double>[0, 0, 10, 10],
        xStep: 10,
        yStep: 10,
      );
      pdf.advancedAPI((JsPdf doc) {
        doc
          ..beginTilingPattern(pattern)
          ..rect(0, 0, 5, 5, 'F')
          ..endTilingPattern('dots', pattern)
          ..fill(PatternData(key: 'dots', matrix: PdfMatrix(2, 0, 0, 2, 0, 0)));
      });
      expect(pageContent(pdf), contains('/P2 scn'));
    });
  });

  group('text', () {
    test('saída básica no formato do jsPDF', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(
          unit: 'pt',
          format: <double>[200, 100],
          orientation: 'l',
          fontSize: 10));
      pdf.text('Hello', 10, 20);
      expect(
        pageContent(pdf),
        contains('BT\n/F1 10 Tf\n11.5 TL\n0 g\n10. 80. Td\n(Hello) Tj\nET'),
      );
    });

    test('quebras de linha e lista usam T*', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'));
      pdf.text('a\nb', 10, 10);
      pdf.text(<String>['c', 'd'], 10, 10);
      final String content = pageContent(pdf);
      expect(content, contains('(a) Tj\nT* (b) Tj'));
      expect(content, contains('(c) Tj\nT* (d) Tj'));
    });

    test('align right/center usam larguras reais', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(
          unit: 'pt',
          format: <double>[200, 100],
          orientation: 'l',
          fontSize: 10))
        ..setFont('courier');
      pdf.text(<String>['abcd', 'ab'], 100, 10, align: 'right');
      pdf.text('abcd', 100, 50, align: 'center');
      final String content = pageContent(pdf);
      // Courier: 0.6 em por caractere → 'abcd' = 24pt
      expect(content, contains('76. 90. Td\n(abcd) Tj\n12. -11.5 Td\n(ab) Tj'));
      expect(content, contains('88. 50. Td\n(abcd) Tj'));
    });

    test('align justify gera Tw por linha', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt', fontSize: 10))
        ..setFont('courier');
      pdf.text(<String>['a b', 'c d'], 10, 10, align: 'justify', maxWidth: 100);
      final String content = pageContent(pdf);
      expect(content, contains('82. Tw\n'));
      expect(content, contains('0 Tw\n0. -11.5 Td\n(c d) Tj'));
      expect(() => pdf.text('x', 1, 1, align: 'weird'), throwsArgumentError);
    });

    test('maxWidth quebra o texto com splitTextToSize', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt', fontSize: 10))
        ..setFont('courier');
      pdf.text('aaaa bbbb cccc', 10, 10, maxWidth: 30);
      final String content = pageContent(pdf);
      expect(content, contains('(aaaa) Tj\nT* (bbbb) Tj\nT* (cccc) Tj'));
    });

    test('angle, horizontalScale, renderingMode, charSpace, baseline', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(
          unit: 'pt', format: <double>[100, 100], fontSize: 10));
      pdf.text('r', 10, 10,
          angle: 90,
          horizontalScale: 0.5,
          renderingMode: 'stroke',
          charSpace: 1.5);
      pdf.text('next', 10, 10, baseline: 'top');
      final String content = pageContent(pdf);
      expect(content, contains('1.5 Tc\n50. Tz\n1 Tr\n'));
      expect(
          RegExp(r'0\.\d+ 1\. -1\. 0\.\d+ 10\. 90\. Tm\n\(r\) Tj')
              .hasMatch(content),
          isTrue);
      // o modo de renderização usado é resetado no texto seguinte
      expect(content, contains('0 Tr\n'));
      // baseline top desloca y em (altura - descida)
      expect(content, contains('10. 81.5 Td\n(next) Tj'));
    });

    test('R2L inverte o texto', () {
      final JsPdf pdf = JsPdf();
      pdf.text('abc', 10, 10, r2l: true);
      expect(pageContent(pdf), contains('(cba) Tj'));
    });

    test('preProcessText/postProcessText recebem payload mutável', () {
      final JsPdf pdf = JsPdf();
      Map<String, dynamic>? pre;
      pdf.events.subscribe('preProcessText', (List<dynamic> args) {
        pre = args[0] as Map<String, dynamic>;
        final List<dynamic> lines = pre!['text'] as List<dynamic>;
        pre!['text'] = lines.map((dynamic l) => '$l!').toList();
      });
      pdf.events.subscribe('postProcessText', (List<dynamic> args) {
        final Map<String, dynamic> payload = args[0] as Map<String, dynamic>;
        expect(
            (payload['mutex'] as Map<String, dynamic>)['activeFontKey'], 'F1');
        payload['text'] = <dynamic>['414243'];
        (payload['mutex'] as Map<String, dynamic>)['isHex'] = true;
      });
      pdf.text('hi', 10, 10, isInputVisual: false, isOutputRtl: true);
      expect(pre, isNotNull);
      final Map<String, dynamic> options =
          pre!['options'] as Map<String, dynamic>;
      expect(options['isInputVisual'], isFalse);
      expect(options['isOutputRtl'], isTrue);
      expect(pageContent(pdf), contains('<414243> Tj'));
    });

    test('options map do jsPDF é aceito', () {
      final JsPdf pdf = JsPdf();
      pdf.text('abc', 10, 10, options: <String, dynamic>{'R2L': true});
      expect(pageContent(pdf), contains('(cba) Tj'));
    });

    test('escapa parênteses e tabs', () {
      final JsPdf pdf = JsPdf();
      pdf.text('a(b)\tc', 10, 10);
      expect(pageContent(pdf), contains(r'(a\(b\)        c) Tj'));
    });
  });

  group('text metrics', () {
    test('getStringUnitWidth usa métricas reais', () {
      final JsPdf pdf = JsPdf();
      expect(pdf.getStringUnitWidth('A'), closeTo(0.667, 0.01));
      pdf.setFont('courier');
      expect(pdf.getStringUnitWidth('abc'), closeTo(1.8, 1e-9));
      pdf.setFont('helvetica');
      // Helvetica tem kerning para o par "LV".
      expect(pdf.getStringUnitWidth('LV'),
          lessThan(pdf.getStringUnitWidth('LV', doKerning: false)));
    });

    test('getTextWidth e getTextDimensions', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt', fontSize: 10))
        ..setFont('courier');
      expect(pdf.getTextWidth('abcd'), closeTo(24, 1e-9));
      final TextDimensions dims = pdf.getTextDimensions(<String>['ab', 'abcd']);
      expect(dims.w, closeTo(24, 1e-9));
      expect(dims.h, closeTo(2 * 10 * 1.15 - 10 * 0.15, 1e-9));
      expect(pdf.getTextDimensions('').h, 0);
      expect(pdf.getTextDimensions(12).w, closeTo(12, 1e-9));
    });

    test('splitTextToSize com métricas reais e quebra de palavra longa', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt', fontSize: 10))
        ..setFont('courier');
      // 6pt por caractere → 30pt cabem 5 caracteres
      expect(pdf.splitTextToSize('ab cd ef', 30), <String>['ab cd', 'ef']);
      expect(pdf.splitTextToSize('abcdefghij', 30),
          <String>['abcd', 'efghi', 'j']);
      expect(pdf.splitTextToSize('a\nb', 30), <String>['a', 'b']);
      expect(
          pdf.splitTextToSize(<String>['a b', 'c'], 30), <String>['a b', 'c']);
    });
  });

  group('annotations', () {
    test('link interno referencia o objeto da página de destino', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(
          unit: 'pt', format: <double>[200, 100], orientation: 'l'));
      pdf.addPage();
      pdf.setPage(1);
      pdf.link(10, 10, 20, 20, const LinkOptions(pageNumber: 2, top: 10));
      final String out = pdf.output() as String;
      final int page2 = pdf.getPageInfo(2).objId;
      expect(out, contains(
          // annotations.js: left/zoom are raw JS numbers.
          '/Rect [10. 90. 30. 70.] /Border [0 0 0] /Dest [$page2 0 R /XYZ 0 90. 0]'));
      expect(page2, isNot(2));
    });

    test('links Fit/FitH/FitV e sem destino', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(
          unit: 'pt', format: <double>[200, 100], orientation: 'l'));
      pdf
        ..link(0, 0, 1, 1, const LinkOptions(pageNumber: 1, magFactor: 'Fit'))
        ..link(0, 0, 1, 1,
            const LinkOptions(pageNumber: 1, magFactor: 'FitH', top: 20))
        ..link(0, 0, 1, 1,
            const LinkOptions(pageNumber: 1, magFactor: 'FitV', left: 5))
        ..link(0, 0, 1, 1, const LinkOptions());
      final String out = pdf.output() as String;
      expect(out, contains('/Fit]'));
      expect(out, contains('/FitH 80.]'));
      expect(out, contains('/FitV 5.]'));
    });

    test('página só com link inválido não emite /Annots', () {
      final JsPdf pdf = JsPdf()..link(0, 0, 1, 1, const LinkOptions());
      expect(pdf.output() as String, isNot(contains('/Annots')));
    });

    test('textWithLink retorna a largura e cria link', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt', fontSize: 10))
        ..setFont('courier');
      final double width = pdf.textWithLink(
          'abcd', 10, 20, const LinkOptions(url: 'https://a.b'));
      expect(width, closeTo(24, 1e-9));
      expect(pdf.output() as String, contains('/URI (https://a.b)'));
    });

    test('createAnnotation text e freetext', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(
          unit: 'pt', format: <double>[200, 100], orientation: 'l'));
      pdf.createAnnotation(PdfAnnotation(
        type: AnnotationType.text,
        bounds: const AnnotationBounds(x: 10, y: 10, w: 20, h: 20),
        contents: 'Nota (1)',
        title: 'Autor',
        open: true,
      ));
      pdf.createAnnotation(PdfAnnotation(
        type: AnnotationType.freetext,
        bounds: const AnnotationBounds(x: 50, y: 10, w: 40, h: 10),
        contents: 'Livre',
        color: 'ff0000',
      ));
      final String out = pdf.output() as String;
      final RegExpMatch? annots = RegExp(
              r'/Annots \[\n(\d+) 0 R (\d+) 0 R\n<</Type /Annot /Subtype /FreeText')
          .firstMatch(out);
      expect(annots, isNotNull);
      final String textId = annots!.group(1)!;
      final String popupId = annots.group(2)!;
      expect(
          out,
          contains(
              '$textId 0 obj\n<</Type /Annot /Subtype /Text /Rect [10. 70. 30. 90.] /Contents (Nota \\(1\\)) /Popup $popupId 0 R /P 3 0 R /T (Autor) >>'));
      expect(
          out,
          contains(
              '$popupId 0 obj\n<</Type /Annot /Subtype /Popup /Rect [40. 70. 60. 90.]  /Parent $textId 0 R /Open true >>'));
      expect(
          out,
          contains(
              '/Subtype /FreeText /Rect [50. 90. 90. 80.] /Contents (Livre)'));
      expect(out, contains('color:#ff0000'));
      expectValidXref(out);
    });
  });

  group('outline', () {
    test('pdf.outline é emitido no catálogo', () {
      final JsPdf pdf = JsPdf()..addPage();
      final OutlineNode chapter = pdf.outline
          .add(null, 'Capítulo 1', options: <String, dynamic>{'pageNumber': 1});
      pdf.outline
          .add(chapter, 'Seção', options: <String, dynamic>{'pageNumber': 2});
      final String out = pdf.output() as String;
      final RegExpMatch? ref = RegExp(r'/Outlines (\d+) 0 R').firstMatch(out);
      expect(ref, isNotNull);
      expect(out, contains('${ref!.group(1)} 0 obj\n<<\n/Type /Outlines'));
      // jsPDF does not add /PageMode /UseOutlines for outlines.
      expect(out, isNot(contains('/PageMode /UseOutlines')));
      expect(
          RegExp('/Dest \\[${pdf.getPageInfo(2).objId} 0 R /XYZ 0 841\\.8\\d* 0\\]')
              .hasMatch(out),
          isTrue);
      expectValidXref(out);
      // build repetido gera o mesmo resultado
      expect(pdf.output() as String, out);
    });

    test('sem itens não há /Outlines', () {
      expect(JsPdf().output() as String, isNot(contains('/Outlines')));
    });

    test('createNamedDestinations', () {
      final JsPdf pdf = JsPdf();
      pdf.outline
        ..createNamedDestinations = true
        ..add(null, 'A', options: <String, dynamic>{'pageNumber': 1});
      final String out = pdf.output() as String;
      expect(out, contains('(page_1)'));
      expect(RegExp(r'/Names \d+ 0 R').hasMatch(out), isTrue);
    });
  });

  group('plugins wired into the document', () {
    test('putTotalPages substitui o placeholder', () {
      final JsPdf pdf = JsPdf();
      pdf.text('Página 1 de {total}', 10, 10);
      pdf.addPage();
      pdf.text('Página 2 de {total}', 10, 10);
      pdf.putTotalPages('{total}');
      final String out = pdf.output() as String;
      expect(out, contains('(Página 1 de 2) Tj'));
      expect(out, contains('(Página 2 de 2) Tj'));
    });

    test('viewerPreferences é emitido no catálogo', () {
      final JsPdf pdf = JsPdf()
        ..viewerPreferences(
            <String, dynamic>{'FitWindow': true, 'Direction': 'R2L'});
      final String out = pdf.output() as String;
      expect(out, contains('/ViewerPreferences\n<<\n'));
      expect(out, contains('/FitWindow true'));
      expect(out, contains('/Direction /R2L'));
      pdf.viewerPreferences('reset');
      expect(pdf.output() as String, isNot(contains('/ViewerPreferences')));
    });

    test('table e cell desenham no documento', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'));
      pdf.table(10, 10, <Map<String, dynamic>>[
        <String, dynamic>{'id': '1', 'name': 'Alice'},
        <String, dynamic>{'id': '2', 'name': 'Bob'},
      ], <dynamic>[
        'id',
        'name'
      ]);
      final String content = pageContent(pdf);
      expect(content, contains('(Alice) Tj'));
      expect(content, contains('(Bob) Tj'));
      expect(content, contains('(name) Tj'));
      expect(content, contains('re\nB'));
      expect(content, contains('re\nS'));
    });

    test('table com TableColumn e quebra de página', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(
          unit: 'pt', format: <double>[300, 120], orientation: 'l'));
      pdf.table(
        10,
        10,
        List<Map<String, dynamic>>.generate(
            8, (int i) => <String, dynamic>{'n': 'row $i'}),
        <dynamic>[
          const TableColumn(
              name: 'n', prompt: 'Name', width: 100, align: CellAlign.right)
        ],
      );
      expect(pdf.getNumberOfPages(), greaterThan(1));
      expect(pageContent(pdf, 2), contains('(Name) Tj'));
    });
  });
}
