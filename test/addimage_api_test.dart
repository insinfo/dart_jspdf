import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

/// 4x2 red RGB PNG.
const String _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAIAAADwyuo0AAAAEElEQVR4nGP4z8AARwzIHABvqgf5gNwAKAAAAABJRU5ErkJggg==';

String _out(JsPdf pdf) => pdf.output() as String;

/// Content stream lines between the image's `q` and `Q`.
List<String> _imageOps(JsPdf pdf) {
  final List<String> lines = _out(pdf).split('\n');
  final int doIndex = lines.indexWhere((String l) => l.endsWith(' Do'));
  final int start = lines.lastIndexOf('q', doIndex);
  return lines.sublist(start, doIndex + 1);
}

/// Numbers of a `cm` operator line.
List<double> _cm(String line) =>
    line.split(' ').where((String t) => t != 'cm').map(double.parse).toList();

void main() {
  group('addImage (jsPDF signatures)', () {
    test('positional compression and rotation with format', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'))
        ..addImage(_png, 'PNG', 10, 20, 40, 20, 'logo', 'NONE', 90);
      final List<String> ops = _imageOps(pdf);
      // Translate to the bottom-left corner, rotate 90deg, scale.
      expect(_cm(ops[1]).take(5), <double>[1, 0, 0, 1, 10]);
      expect(ops[2], '0.0000 1.0000 -1.0000 0.0000 0 0 cm');
      expect(_cm(ops[3]), <double>[40, 0, 0, 20, 0, 0]);
      expect(_out(pdf), isNot(contains('/FlateDecode /DecodeParms')));
    });

    test('positional compression without format', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'))
        ..addImage(_png, 10, 20, 40, 20, 'logo', 'FAST');
      expect(_out(pdf), contains('/Predictor 11'));
    });

    test('options object (class and map)', () {
      final JsPdf a = JsPdf(const JsPdfOptions(unit: 'pt'))
        ..addImage(const AddImageOptions(
            imageData: _png, x: 5, y: 5, width: 40, height: 20, rotation: 45));
      final JsPdf b = JsPdf(const JsPdfOptions(unit: 'pt'))
        ..addImage(<String, Object>{
          'imageData': _png,
          'x': 5,
          'y': 5,
          'w': 40,
          'h': 20,
          'angle': 45,
        });
      expect(_imageOps(a), _imageOps(b));
      expect(_imageOps(a)[2], '0.7071 0.7071 -0.7071 0.7071 0 0 cm');
    });

    test('width/height 0 keep the aspect ratio, negative is DPI', () {
      // Height from width.
      JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'))
        ..addImage(_png, 'PNG', 0, 0, 40, 0);
      expect(_cm(_imageOps(pdf)[1]).take(5), <double>[40, 0, 0, 20, 0]);
      // Width from height.
      pdf = JsPdf(const JsPdfOptions(unit: 'pt'))
        ..addImage(_png, 'PNG', 0, 0, 0, 10);
      expect(_cm(_imageOps(pdf)[1]).take(5), <double>[20, 0, 0, 10, 0]);
      // Both 0: 96 dpi -> 4px = 3pt.
      pdf = JsPdf(const JsPdfOptions(unit: 'pt'))
        ..addImage(_png, 'PNG', 0, 0, 0, 0);
      expect(_cm(_imageOps(pdf)[1]).take(5), <double>[3, 0, 0, 1.5, 0]);
      // -72 dpi: 1px = 1pt.
      pdf = JsPdf(const JsPdfOptions(unit: 'pt'))
        ..addImage(_png, 'PNG', 0, 0, -72, -72);
      expect(_cm(_imageOps(pdf)[1]).take(5), <double>[4, 0, 0, 2, 0]);
    });

    test('crop extension keeps working', () {
      final JsPdf pdf = JsPdf(const JsPdfOptions(unit: 'pt'))
        ..addImage(_png, 'PNG', 10, 10, 20, 20, 'c', 1, 0, 2, 2);
      final List<String> ops = _imageOps(pdf);
      expect(ops[1], endsWith('re W n'));
      expect(_cm(ops[2]).take(5), <double>[40, 0, 0, 20, 0]);
    });

    test('invalid coordinates throw', () {
      expect(() => JsPdf().addImage(_png, 'PNG', double.nan, 0, 10, 10),
          throwsArgumentError);
    });
  });

  group('getImageProperties', () {
    test('returns the decoded image without adding it', () {
      final JsPdf pdf = JsPdf();
      final PdfImage props = pdf.getImageProperties(_png);
      expect(props.width, 4);
      expect(props.height, 2);
      expect(props.fileType, 'PNG');
      expect(props.colorSpace, 'DeviceRGB');
      expect(props.bitsPerComponent, 8);
      expect(_out(pdf), isNot(contains('/Subtype /Image')));
    });

    test('unsupported data throws', () {
      expect(() => JsPdf().getImageProperties('bm90IGFuIGltYWdl'),
          throwsA(anything));
    });
  });
}
