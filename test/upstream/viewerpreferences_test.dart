// Port of jsPDF test/specs/viewerpreferences.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

void main() {
  group('Module: ViewerPreferences', () {
    test('HideToolbar', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('This is a test', 10, 10);
      doc.viewerPreferences(<String, dynamic>{'HideToolbar': true});

      comparePdf(
          doc.output() as String, 'HideToolbar.pdf', 'viewerpreferences');
    });
    test('HideMenubar', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('This is a test', 10, 10);
      doc.viewerPreferences(<String, dynamic>{'HideMenubar': true});

      comparePdf(
          doc.output() as String, 'HideMenubar.pdf', 'viewerpreferences');
    });
    test('HideWindowUI', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('This is a test', 10, 10);
      doc.viewerPreferences(<String, dynamic>{'HideWindowUI': true});

      comparePdf(
          doc.output() as String, 'HideWindowUI.pdf', 'viewerpreferences');
    });
    test('FitWindow', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('This is a test', 10, 10);
      doc.viewerPreferences(<String, dynamic>{'FitWindow': true});

      comparePdf(doc.output() as String, 'FitWindow.pdf', 'viewerpreferences');
    });
    test('check if reset works var. 1', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('This is a test', 10, 10);
      doc.viewerPreferences(<String, dynamic>{'HideWindowUI': true});
      doc.viewerPreferences('reset');
      doc.viewerPreferences(<String, dynamic>{'FitWindow': true});

      comparePdf(doc.output() as String, 'FitWindow.pdf', 'viewerpreferences');
    });
    test('check if reset works var. 2', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('This is a test', 10, 10);
      doc.viewerPreferences(<String, dynamic>{'HideWindowUI': true});
      doc.viewerPreferences(<String, dynamic>{'FitWindow': true}, true);

      comparePdf(doc.output() as String, 'FitWindow.pdf', 'viewerpreferences');
    });
    test('ViewArea MediaBox', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('This is a test', 10, 10);
      doc.viewerPreferences(<String, dynamic>{'ViewArea': 'MediaBox'});

      comparePdf(
          doc.output() as String, 'ViewAreaMediaBox.pdf', 'viewerpreferences');
    });
    test('PrintPageRange', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.text('Print This Page', 10, 10);
      doc.addPage();
      doc.text('Print This Page', 10, 10);
      doc.addPage();
      doc.text('Print This Page', 10, 10);
      doc.addPage();
      doc.text('Print Not This Page', 10, 10);
      doc.addPage();
      doc.text('Print This Page', 10, 10);
      doc.addPage();
      doc.text('Print This Page', 10, 10);
      doc.addPage();
      doc.text('Print This Page', 10, 10);
      doc.addPage();
      doc.text('Print This Page', 10, 10);
      doc.addPage();
      doc.text('Print This Page', 10, 10);
      doc.viewerPreferences(<String, dynamic>{
        'PrintPageRange': <List<int>>[
          <int>[1, 3],
          <int>[5, 9],
        ],
      });

      comparePdf(
          doc.output() as String, 'PrintPageRange.pdf', 'viewerpreferences');
    });
    test('ViewArea NumCopies', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.viewerPreferences(<String, dynamic>{'NumCopies': 10});

      comparePdf(doc.output() as String, 'NumCopies.pdf', 'viewerpreferences');
    });
  });
}
