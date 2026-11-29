// Browser benchmark, Dart side (see README.md).
import 'dart:convert';
import 'dart:html';
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';

const int runs = 5, warmup = 2;

Future<Uint8List> bytes(String u) async => Uint8List.view(
    (await HttpRequest.request(u, responseType: 'arraybuffer')).response
        as ByteBuffer);

Future<void> main() async {
  try {
    final String roboto = base64.encode(await bytes('Roboto-Regular.ttf'));
    final Uint8List png = await bytes('big.png'),
        jpg = await bytes('photo.jpg');
    final String svgText = await HttpRequest.getString('chart.svg');
    final Element svgEl =
        DomParser().parseFromString(svgText, 'image/svg+xml').documentElement!;
    String textDoc(bool compress) {
      final JsPdf d =
          JsPdf(JsPdfOptions(unit: 'mm', format: 'a4', compress: compress));
      for (int p = 0; p < 50; p++) {
        for (int i = 0; i < 60; i++) {
          d.text('Line $i of page $p lorem ipsum dolor sit amet, consectetur',
              10, 10 + i * 4.5);
        }
        if (p < 49) d.addPage();
      }
      return d.output() as String;
    }

    final Map<String, Future<String> Function()> w =
        <String, Future<String> Function()>{
      'text': () async => textDoc(false),
      'textCompressed': () async => textDoc(true),
      'shapes': () async {
        final JsPdf d = JsPdf(const JsPdfOptions(unit: 'mm', format: 'a4'));
        for (int i = 0; i < 20000; i++) {
          if (i % 100 == 0) {
            d.setFillColor(i % 255, (i * 7) % 255, (i * 13) % 255);
          }
          d.rect(((i % 40) * 5).toDouble(), (((i ~/ 40) % 55) * 5).toDouble(),
              4, 4, 'F');
          if (i % 2000 == 1999) d.addPage();
        }
        for (int i = 0; i < 5000; i++) {
          d.line((i % 200).toDouble(), ((i * 3) % 290).toDouble(),
              ((i * 7) % 200).toDouble(), ((i * 11) % 290).toDouble());
        }
        return d.output() as String;
      },
      'ttf': () async {
        final JsPdf d = JsPdf(const JsPdfOptions(unit: 'mm', format: 'a4'))
          ..addFileToVFS('Roboto-Regular.ttf', roboto)
          ..addFont('Roboto-Regular.ttf', 'Roboto')
          ..setFont('Roboto');
        for (int p = 0; p < 20; p++) {
          for (int i = 0; i < 40; i++) {
            d.text('Olá ünïcödé — ação ñ ß Ωμέγα Привет $i', 10, 10 + i * 6.5);
          }
          if (p < 19) d.addPage();
        }
        return d.output() as String;
      },
      'ttfParts': () async {
        final List<double> t = <double>[0, 0, 0];
        for (int r = 0; r < 20; r++) {
          num t0 = window.performance.now();
          final JsPdf d = JsPdf(const JsPdfOptions(unit: 'mm', format: 'a4'))
            ..addFileToVFS('Roboto-Regular.ttf', roboto)
            ..addFont('Roboto-Regular.ttf', 'Roboto')
            ..setFont('Roboto');
          num t1 = window.performance.now();
          for (int p = 0; p < 20; p++) {
            for (int i = 0; i < 40; i++) {
              d.text(
                  'Olá ünïcödé — ação ñ ß Ωμέγα Привет $i', 10, 10 + i * 6.5);
            }
            if (p < 19) d.addPage();
          }
          num t2 = window.performance.now();
          d.output();
          num t3 = window.performance.now();
          t[0] += t1 - t0;
          t[1] += t2 - t1;
          t[2] += t3 - t2;
        }
        print(
            'BENCH parts addFont ${(t[0] / 20).toStringAsFixed(2)} text ${(t[1] / 20).toStringAsFixed(2)} output ${(t[2] / 20).toStringAsFixed(2)}');
        return '';
      },
      'png': () async {
        final JsPdf d = JsPdf(const JsPdfOptions(unit: 'mm', format: 'a4'));
        for (int i = 0; i < 10; i++) {
          d.addImage(png, 'PNG', 10, 10, 160, 120, 'img$i');
          if (i < 9) d.addPage();
        }
        return d.output() as String;
      },
      'jpeg': () async {
        final JsPdf d = JsPdf(const JsPdfOptions(unit: 'mm', format: 'a4'));
        for (int i = 0; i < 10; i++) {
          d.addImage(jpg, 'JPEG', 10, 10, 160, 120, 'img$i');
          if (i < 9) d.addPage();
        }
        return d.output() as String;
      },
      'svg': () async {
        final JsPdf d = JsPdf(const JsPdfOptions(unit: 'mm', format: 'a4'));
        for (int i = 0; i < 10; i++) {
          await d.svg(
              svgEl, const Svg2pdfOptions(x: 0, y: 0, width: 200, height: 100));
          if (i < 9) d.addPage();
        }
        return d.output() as String;
      },
    };
    final String? only =
        Uri.parse(window.location.href).queryParameters['only'];
    for (final MapEntry<String, Future<String> Function()> e in w.entries) {
      if (only != null && only != e.key) continue;
      int size = 0;
      String lastOut = '';
      final List<double> times = <double>[];
      for (int r = 0; r < warmup + runs; r++) {
        final num t0 = window.performance.now();
        final String out = await e.value();
        final double t = (window.performance.now() - t0).toDouble();
        size = out.length;
        lastOut = out;
        if (r >= warmup) times.add(t);
      }
      times.sort();
      print(
          'BENCH dart ${e.key} ${times[runs ~/ 2].toStringAsFixed(1)} ms $size bytes hash ${_hash(lastOut)}');
    }
  } catch (e, s) {
    print('BENCH_ERROR $e $s');
  }
  print('BENCH_DONE');
}

String _hash(String raw) {
  final String s = raw
      .replaceAll(RegExp(r'/CreationDate \([^)]*\)'), '')
      .replaceAll(RegExp(r'/ID \[[^\]]*\]'), '')
      .replaceAll(RegExp(r'\d{10} 00000 n'), '');
  int h = 0x811c9dc5;
  for (int i = 0; i < s.length; i++) {
    h = ((h ^ s.codeUnitAt(i)) * 16777619) & 0xffffffff;
  }
  return h.toRadixString(16);
}
