// Browser-only cases of jsPDF test/specs/init.spec.js (the VM-runnable ones
// live in test/upstream/init_test.dart).
@TestOn('browser')
library;

import 'dart:html';
import 'dart:js_util' as js_util;

import 'package:jspdf/jspdf.dart';
import 'package:jspdf/src/platform/browser_platform.dart' as platform;
import 'package:test/test.dart';

/// Upstream `createPopupWindow`: a fake window whose document is an inert
/// HTML document (nothing is fetched or executed in it).
Object _createPopupWindow() {
  final Object popup = js_util.newObject<Object>();
  js_util.setProperty(
      popup, 'document', document.implementation!.createHtmlDocument(''));
  return popup;
}

HtmlDocument _documentOf(Object popup) =>
    js_util.getProperty<Object?>(popup, 'document') as HtmlDocument;

/// Upstream `spyOn(global, "open").and.returnValue(popup)`.
void _stubWindowOpen(Object popup) {
  final Object? Function() previous = platform.pdfWindowOpener;
  platform.pdfWindowOpener = () => popup;
  addTearDown(() => platform.pdfWindowOpener = previous);
}

/// A `jasmine.createSpy` stand-in: records the arguments of every call.
class _Spy {
  final List<List<Object?>> calls = <List<Object?>>[];

  Object get function => js_util
      .allowInterop(([Object? a, Object? b]) => calls.add(<Object?>[a, b]));
}

Object _jsObject(Map<String, Object?> properties) {
  final Object object = js_util.newObject<Object>();
  properties.forEach((String k, Object? v) {
    js_util.setProperty(object, k, v);
  });
  return object;
}

void main() {
  group('Core: Initialization Options', () {
    test('should return a Blob', () {
      final JsPdf doc = JsPdf();
      expect(doc.output('blob'), isA<Blob>());
    });

    test('should return a bloburl', () {
      final JsPdf doc = JsPdf();
      expect(doc.output('bloburl'), contains('blob:'));
      expect(doc.output('bloburi'), contains('blob:'));
    });

    test(
        'should safely render dataurlnewwindow content with attacker '
        'controlled filenames', () {
      final JsPdf doc = JsPdf();
      final Object popupWindow = _createPopupWindow();
      const String payload = '"></iframe><script>window.__xss = true</script>';

      _stubWindowOpen(popupWindow);

      expect(
          doc.output(
              'dataurlnewwindow', <String, Object?>{'filename': payload}),
          same(popupWindow));

      final HtmlDocument popupDocument = _documentOf(popupWindow);
      expect(popupDocument.title, payload);
      expect(popupDocument.querySelectorAll('script').length, 0);
      expect(popupDocument.querySelectorAll('iframe').length, 1);
    });

    test(
        'should safely render pdfjsnewwindow content with attacker '
        'controlled filenames', () {
      final JsPdf doc = JsPdf();
      final Object popupWindow = _createPopupWindow();
      const String payload = '"></iframe><script>window.__xss = true</script>';
      final _Spy open = _Spy();

      _stubWindowOpen(popupWindow);

      doc.output('pdfjsnewwindow',
          <String, Object?>{'filename': payload, 'pdfJsUrl': 'viewer.html'});

      final HtmlDocument popupDocument = _documentOf(popupWindow);
      final IFrameElement viewerFrame =
          popupDocument.querySelector('#pdfViewer')! as IFrameElement;
      // Object.defineProperty(viewerFrame, "contentWindow", {value: ...})
      js_util.callMethod<Object?>(
          js_util.getProperty<Object>(js_util.globalThis, 'Object'),
          'defineProperty', <Object?>[
        viewerFrame,
        'contentWindow',
        _jsObject(<String, Object?>{
          'value': _jsObject(<String, Object?>{
            'PDFViewerApplication':
                _jsObject(<String, Object?>{'open': open.function}),
          }),
        }),
      ]);

      // viewerFrame.onload()
      viewerFrame.dispatchEvent(Event('load'));

      expect(popupDocument.title, payload);
      expect(popupDocument.querySelectorAll('script').length, 0);
      expect(viewerFrame.src, contains(Uri.encodeComponent(payload)));
      expect(open.calls, hasLength(1));
      expect(open.calls.single.first, startsWith('blob:'));
    });

    test(
        'should safely render pdfobjectnewwindow content with attacker '
        'controlled options', () {
      final JsPdf doc = JsPdf();
      final Object popupWindow = _createPopupWindow();
      const String payload = '</script><script>window.__xss = true</script>';
      final _Spy embed = _Spy();

      js_util.setProperty(popupWindow, 'PDFObject',
          _jsObject(<String, Object?>{'embed': embed.function}));

      _stubWindowOpen(popupWindow);

      doc.output('pdfobjectnewwindow', <String, Object?>{
        'filename': payload,
        'pdfObjectUrl': 'https://example.com/pdfobject.js',
        'customOption': payload,
      });

      final HtmlDocument popupDocument = _documentOf(popupWindow);
      final Element loaderScript = popupDocument.querySelector('script')!;
      // loaderScript.onload()
      loaderScript.dispatchEvent(Event('load'));

      expect(popupDocument.querySelectorAll('script').length, 1);
      expect(embed.calls, hasLength(1));
      final List<Object?> args = embed.calls.single;
      expect(args[0], isA<String>());
      expect(js_util.getProperty<Object?>(args[1]!, 'filename'), payload);
      expect(js_util.getProperty<Object?>(args[1]!, 'customOption'), payload);
    });

    test('should set SRI attributes when using default pdfobject URL', () {
      final JsPdf doc = JsPdf();
      final Object popupWindow = _createPopupWindow();
      final _Spy embed = _Spy();

      js_util.setProperty(popupWindow, 'PDFObject',
          _jsObject(<String, Object?>{'embed': embed.function}));
      _stubWindowOpen(popupWindow);

      doc.output(
          'pdfobjectnewwindow', <String, Object?>{'filename': 'test.pdf'});
      final ScriptElement loaderScript =
          _documentOf(popupWindow).querySelector('script')! as ScriptElement;
      expect(loaderScript.integrity, isNotEmpty);
      expect(loaderScript.crossOrigin, 'anonymous');
    });

    test('should omit SRI attributes when using custom pdfobject URL', () {
      final JsPdf doc = JsPdf();
      final Object popupWindow = _createPopupWindow();
      final _Spy embed = _Spy();

      js_util.setProperty(popupWindow, 'PDFObject',
          _jsObject(<String, Object?>{'embed': embed.function}));
      _stubWindowOpen(popupWindow);

      doc.output('pdfobjectnewwindow', <String, Object?>{
        'filename': 'test.pdf',
        'pdfObjectUrl': 'https://example.com/pdfobject.js',
      });
      final ScriptElement loaderScript =
          _documentOf(popupWindow).querySelector('script')! as ScriptElement;
      // JS `expect(loaderScript.integrity).toBeFalsy()`.
      expect(loaderScript.integrity ?? '', isEmpty);
      expect(loaderScript.src, contains('example.com'));
    });

    test('should safely handle pdfjsnewwindow with malicious pdfJsUrl', () {
      final JsPdf doc = JsPdf();
      final Object popupWindow = _createPopupWindow();
      const String maliciousUrl = '" onload="alert(1)" data-x="';

      _stubWindowOpen(popupWindow);

      doc.output('pdfjsnewwindow',
          <String, Object?>{'filename': 'test.pdf', 'pdfJsUrl': maliciousUrl});

      final HtmlDocument popupDocument = _documentOf(popupWindow);
      final Element? iframe = popupDocument.querySelector('#pdfViewer');
      // DOM API sets src safely - no attribute injection possible
      expect(iframe, isNotNull);
      expect(iframe!.getAttribute('onload'), isNull);
      expect(popupDocument.querySelectorAll('script').length, 0);
      // The iframe count should be exactly 1 (no injected elements)
      expect(popupDocument.querySelectorAll('iframe').length, 1);
    });
  });
}
