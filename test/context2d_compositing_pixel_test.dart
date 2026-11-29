@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

/// Renders the PDF output with poppler's `pdftoppm` and checks the pixels of
/// every Porter-Duff operator against the canvas compositing formulas.
///
/// Skipped when `pdftoppm` is not installed.

const List<String> _operations = <String>[
  'source-over',
  'source-in',
  'source-out',
  'source-atop',
  'destination-over',
  'destination-in',
  'destination-out',
  'destination-atop',
  'xor',
  'copy',
  'lighter',
];

/// Canvas Porter-Duff factors (Fa, Fb) for source alpha [a] and
/// destination alpha [b].
(double, double) _factors(String operation, double a, double b) =>
    switch (operation) {
      'source-over' => (1, 1 - a),
      'source-in' => (b, 0),
      'source-out' => (1 - b, 0),
      'source-atop' => (b, 1 - a),
      'destination-over' => (1 - b, 1),
      'destination-in' => (0, a),
      'destination-out' => (0, 1 - a),
      'destination-atop' => (1 - b, a),
      'xor' => (1 - b, 1 - a),
      'copy' => (1, 0),
      'lighter' => (1, 1),
      _ => throw ArgumentError(operation),
    };

const List<double> _red = <double>[1, 0, 0];
const List<double> _blue = <double>[0, 0, 1];
const List<double> _none = <double>[0, 0, 0];

/// Expected 8-bit color (over white paper) of compositing the source
/// ([cs], alpha [a]) onto the destination ([cd], alpha [b]).
List<int> _expected(
    String operation, List<double> cs, double a, List<double> cd, double b) {
  final (double fa, double fb) = _factors(operation, a, b);
  final double alpha = min(1, fa * a + fb * b);
  return <int>[
    for (int i = 0; i < 3; i++)
      ((min(1.0, fa * a * cs[i] + fb * b * cd[i]) + 1 - alpha) * 255).round(),
  ];
}

/// Destination over white.
List<int> _unchanged(List<double> cd, double b) => <int>[
      for (int i = 0; i < 3; i++) ((b * cd[i] + 1 - b) * 255).round(),
    ];

class _Scenario {
  final String name;
  final double sourceAlpha;
  final double destinationAlpha;
  final bool clip;

  const _Scenario(this.name, this.sourceAlpha, this.destinationAlpha,
      {this.clip = false});
}

const List<_Scenario> _scenarios = <_Scenario>[
  _Scenario('opaque', 1, 1),
  _Scenario('globalAlpha on the source', 0.5, 1),
  _Scenario('semi-transparent destination', 1, 0.5),
  _Scenario('clip region', 1, 1, clip: true),
];

/// Sample points (away from antialiased edges): blue square 10..60, red
/// circle at (50, 50) r 30, clip rectangle 0..55 x 0..100.
const Map<String, (int, int)> _points = <String, (int, int)>{
  'both': (45, 45),
  'destination only': (15, 15),
  'source only': (40, 75),
  'neither': (100, 100),
  'destination outside the clip': (57, 15),
};

String _buildPdf(_Scenario scenario) {
  final JsPdf pdf = JsPdf(JsPdfOptions(unit: 'pt', format: <double>[120, 120]));
  for (int i = 0; i < _operations.length; i++) {
    if (i > 0) pdf.addPage();
    final Context2D ctx = pdf.context2d
      ..globalCompositeOperation = 'source-over'
      ..globalAlpha = scenario.destinationAlpha
      ..fillStyle = 'blue'
      ..fillRect(10, 10, 50, 50)
      ..save();
    if (scenario.clip) {
      ctx
        ..beginPath()
        ..rect(0, 0, 55, 100)
        ..clip();
    }
    ctx
      ..globalAlpha = scenario.sourceAlpha
      ..globalCompositeOperation = _operations[i]
      ..fillStyle = 'red'
      ..beginPath()
      ..arc(50, 50, 30, 0, 2 * pi)
      ..fill()
      ..restore();
  }
  return pdf.output() as String;
}

/// Parses a binary PPM (P6) file.
({int width, Uint8List rgb}) _readPpm(Uint8List bytes) {
  int offset = 0;
  String token() {
    while (bytes[offset] == 0x20 ||
        bytes[offset] == 0x0a ||
        bytes[offset] == 0x0d ||
        bytes[offset] == 0x09) {
      offset++;
    }
    final int start = offset;
    while (bytes[offset] > 0x20) {
      offset++;
    }
    return latin1.decode(bytes.sublist(start, offset));
  }

  expect(token(), 'P6');
  final int width = int.parse(token());
  token(); // height
  token(); // max value
  offset++;
  return (width: width, rgb: Uint8List.sublistView(bytes, offset));
}

bool _hasPdftoppm() {
  try {
    Process.runSync('pdftoppm', <String>['-v']);
    return true;
  } on ProcessException {
    return false;
  }
}

void main() {
  final bool available = _hasPdftoppm();
  late Directory temp;

  setUpAll(() {
    if (available) temp = Directory.systemTemp.createTempSync('c2d_pd_');
  });
  tearDownAll(() {
    if (available) temp.deleteSync(recursive: true);
  });

  test('pdftoppm pixels: shadows composite before the shape (nested)', () {
    // Shadow (0.8 green, offset 8) then shape, each composited with the
    // operator (canvas spec). At (70, 70) only the shadow and the shape
    // overlap: both operators give 0.2·red + 0.8·green.
    for (final String operation in <String>[
      'destination-over',
      'destination-atop',
    ]) {
      final JsPdf pdf =
          JsPdf(JsPdfOptions(unit: 'pt', format: <double>[120, 120]));
      pdf.context2d
        ..fillStyle = 'blue'
        ..fillRect(10, 10, 50, 50)
        ..shadowColor = 'rgba(0, 128, 0, 0.8)'
        ..shadowOffsetX = 8
        ..shadowOffsetY = 8
        ..globalCompositeOperation = operation
        ..fillStyle = 'red'
        ..beginPath()
        ..arc(50, 50, 30, 0, 2 * pi)
        ..fill();
      final String file = '${temp.path}/shadow.pdf';
      File(file).writeAsBytesSync(latin1.encode(pdf.output() as String));
      final String prefix = '${temp.path}/shadow';
      Process.runSync(
          'pdftoppm', <String>['-r', '72', '-singlefile', file, prefix]);
      final ({int width, Uint8List rgb}) image =
          _readPpm(File('$prefix.ppm').readAsBytesSync());
      final int index = (70 * image.width + 70) * 3;
      final List<int> actual = image.rgb.sublist(index, index + 3);
      const List<int> expected = <int>[51, 102, 0];
      for (int c = 0; c < 3; c++) {
        expect((actual[c] - expected[c]).abs(), lessThanOrEqualTo(3),
            reason: '$operation: got $actual, expected $expected');
      }
    }
  }, skip: available ? false : 'pdftoppm not installed');

  for (final _Scenario scenario in _scenarios) {
    test('pdftoppm pixels match canvas compositing (${scenario.name})', () {
      final String file = '${temp.path}/${scenario.name.hashCode}.pdf';
      File(file).writeAsBytesSync(latin1.encode(_buildPdf(scenario)));
      for (int i = 0; i < _operations.length; i++) {
        final String operation = _operations[i];
        final String prefix = '${temp.path}/page$i';
        final ProcessResult result = Process.runSync('pdftoppm', <String>[
          '-r',
          '72',
          '-f',
          '${i + 1}',
          '-l',
          '${i + 1}',
          '-singlefile',
          file,
          prefix,
        ]);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        final ({int width, Uint8List rgb}) image =
            _readPpm(File('$prefix.ppm').readAsBytesSync());
        for (final MapEntry<String, (int, int)> point in _points.entries) {
          final (int x, int y) = point.value;
          final bool inD = point.key == 'both' ||
              point.key.startsWith('destination only') ||
              point.key == 'destination outside the clip';
          final bool inS = point.key == 'both' || point.key == 'source only';
          final double a = inS ? scenario.sourceAlpha : 0;
          final double b = inD ? scenario.destinationAlpha : 0;
          final bool outsideClip = scenario.clip && x >= 55;
          final List<int> expected = outsideClip
              ? _unchanged(_blue, b)
              : _expected(operation, _red, a, inD ? _blue : _none, b);
          final int index = (y * image.width + x) * 3;
          final List<int> actual = image.rgb.sublist(index, index + 3);
          for (int c = 0; c < 3; c++) {
            expect((actual[c] - expected[c]).abs(), lessThanOrEqualTo(3),
                reason: '$operation, ${point.key} ($x, $y): '
                    'got $actual, expected $expected');
          }
        }
      }
    }, skip: available ? false : 'pdftoppm not installed');
  }
}
