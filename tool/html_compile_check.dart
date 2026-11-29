/// Compile check for the html()/html2canvas/fileloading/fontFace ports.
///
/// Must compile with both `dart compile exe` (VM: DOM stubs + dart:io file
/// loading) and `dart compile js` (Web: dart:html implementations).
library;

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:jspdf/src/jspdf.dart';
import 'package:jspdf/src/libs/font_face.dart';
import 'package:jspdf/src/modules/fileloading.dart';
import 'package:jspdf/src/modules/html.dart';

Future<void> main() async {
  final JsPdf doc = JsPdf();
  doc.allowFsRead = <String>['./*'];
  await doc.html('<h1>Compile check</h1><p>html() fallback or DOM</p>',
      const HtmlToPdfOptions(width: 190, windowWidth: 800));

  final FontFaceRef ref = resolveCssFont(
      fontFamily: 'Arial, sans-serif',
      fontWeight: 'bold',
      fontList: doc.getFontList());
  final Color color = parseColor('rebeccapurple');
  final String output = doc.output() as String;
  if (!output.contains('%PDF-') || ref.name.isEmpty || color == 0) {
    throw StateError('compile check failed');
  }
  // ignore: avoid_print
  print('ok: $fileLoadingImplementation dom=$isDomAvailable font=$ref');
}
