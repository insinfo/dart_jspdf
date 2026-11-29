// Port of jsPDF test/specs/display-mode.spec.js.
@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';

JsPdf _fourPages() {
  final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
  doc.text('Page 1', 10, 10);
  doc.addPage();
  doc.text('Page 2', 10, 10);
  doc.addPage();
  doc.text('Page 3', 10, 10);
  doc.addPage();
  doc.text('Page 4', 10, 10);
  return doc;
}

void main() {
  group('Core: Display modes', () {
    test('should set zoom mode to full height', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setDisplayMode('fullheight');
      doc.text('This is a test', 10, 10);
      comparePdf(doc.output() as String, 'zoom-full-height.pdf', 'pages');
    });

    test('should set zoom mode to full width', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      doc.setDisplayMode('fullwidth');
      doc.text('This is a test', 10, 10);
      comparePdf(doc.output() as String, 'zoom-full-width.pdf', 'pages');
    });

    test('should set zoom mode to full page', () {
      final JsPdf doc = JsPdf(
          const JsPdfOptions(orientation: 'landscape', floatPrecision: 2));
      doc.setDisplayMode('fullpage');
      doc.text('This is a test', 10, 10);
      comparePdf(doc.output() as String, 'zoom-full-page.pdf', 'pages');
    });

    test('should set zoom mode to original', () {
      final JsPdf doc = JsPdf(
          const JsPdfOptions(orientation: 'landscape', floatPrecision: 2));
      doc.setDisplayMode('original');
      doc.text('This is a test', 10, 10);
      comparePdf(doc.output() as String, 'zoom-original.pdf', 'pages');
    });

    test('should set zoom mode to 2x', () {
      final JsPdf doc = JsPdf(
          const JsPdfOptions(orientation: 'landscape', floatPrecision: 2));
      doc.setDisplayMode(2);
      doc.text('This is a test', 20, 20);
      comparePdf(doc.output() as String, 'zoom-2x.pdf', 'pages');
    });

    test('should set zoom mode to 3x', () {
      final JsPdf doc = JsPdf(
          const JsPdfOptions(orientation: 'landscape', floatPrecision: 2));
      doc.setDisplayMode(3);
      doc.text('This is a test', 20, 20);
      comparePdf(doc.output() as String, 'zoom-3x.pdf', 'pages');
    });

    // Upstream reuses the previous `it` name for the '300%' variant.
    test('should set zoom mode to 3x (300%)', () {
      final JsPdf doc = JsPdf(
          const JsPdfOptions(orientation: 'landscape', floatPrecision: 2));
      doc.setDisplayMode('300%');
      doc.text('This is a test', 20, 20);
      comparePdf(doc.output() as String, 'zoom-3x.pdf', 'pages');
    });

    test('should display in continuous mode', () {
      final JsPdf doc = _fourPages();
      doc.setDisplayMode(null, 'continuous');
      comparePdf(doc.output() as String, 'continuous.pdf', 'pages');
    });

    test('should display in single page mode', () {
      final JsPdf doc = _fourPages();
      doc.setDisplayMode(null, 'single');
      comparePdf(doc.output() as String, 'single.pdf', 'pages');
    });

    test('should display in two column left mode', () {
      final JsPdf doc = _fourPages();
      doc.setDisplayMode(null, 'twoleft');
      comparePdf(doc.output() as String, 'twoleft.pdf', 'pages');
    });

    test('should display in two column left mode with shorter syntax', () {
      final JsPdf doc = _fourPages();
      doc.setDisplayMode(null, 'two');
      comparePdf(doc.output() as String, 'twoleft.pdf', 'pages');
    });

    test('should display in two column right mode', () {
      final JsPdf doc = _fourPages();
      doc.setDisplayMode(null, 'tworight');
      comparePdf(doc.output() as String, 'tworight.pdf', 'pages');
    });

    test('should use outline display mode', () {
      final JsPdf doc = _fourPages();
      doc.setDisplayMode(null, null, 'UseOutlines');
      comparePdf(doc.output() as String, 'outlines.pdf', 'pages');
    });

    test('should use thumbnail display mode', () {
      final JsPdf doc = _fourPages();
      doc.setDisplayMode(null, null, 'UseThumbs');
      comparePdf(doc.output() as String, 'thumbs.pdf', 'pages');
    });

    test('should use fullscreen display mode', () {
      final JsPdf doc = _fourPages();
      doc.setDisplayMode(null, null, 'FullScreen');
      comparePdf(doc.output() as String, 'fullscreen.pdf', 'pages');
    });

    test('should throw an error for invalid page modes', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));
      expect(
          () => doc.setDisplayMode(null, null, 'MadeUp'),
          throwsA(predicate<Object>(
              (Object e) => e.toString().contains(
                  'Page mode must be one of UseNone, UseOutlines, UseThumbs, '
                  'or FullScreen. "MadeUp" is not recognized.'),
              'page mode error')));
    });
  });
}
