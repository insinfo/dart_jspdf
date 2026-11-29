// Port of html2canvas src/core/__tests__/cache-storage.ts.
//
// Upstream replaces the global `Image` and `XMLHttpRequest` with mocks and
// mocks the window passed to `CacheStorage.setContext`. In the Dart port the
// browser parts of the cache are injected into [Html2CanvasCache]:
// [ImageMock] is created by the `loadImage` hook (`new Image()`) and
// [XMLHttpRequestMock] by the `proxyLoader` hook (`new XMLHttpRequest()`),
// and `CacheStorage.setContext` takes the window `location.href`.
library;

import 'dart:async';

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:test/test.dart';

const String proxy = 'http://example.com/proxy';

/// Missing upstream options keep these defaults; `proxy: undefined` and
/// `proxy: null` are both `null` here.
const Object _default = Object();

Html2CanvasContext createMockContext(
  String origin, {
  bool allowTaint = false,
  bool useCORS = false,
  int imageTimeout = 0,
  Object? proxyUrl = _default,
}) {
  CacheStorage.setContext(origin);

  final Html2CanvasResourceOptions options = Html2CanvasResourceOptions(
    imageTimeout: imageTimeout,
    useCORS: useCORS,
    allowTaint: allowTaint,
    proxy: identical(proxyUrl, _default) ? proxy : proxyUrl as String?,
  );
  return Html2CanvasContext(
    cache: Html2CanvasCache(
      options,
      loadImage: (String src, String? crossOrigin) =>
          ImageMock(src, crossOrigin).completer.future,
      proxyLoader: (String url, String responseType, int timeout) =>
          XMLHttpRequestMock(url, responseType, timeout).completer.future,
    ),
    windowBounds: Bounds.empty,
  );
}

final List<ImageMock> images = <ImageMock>[];
final List<XMLHttpRequestMock> xhr = <XMLHttpRequestMock>[];
Future<void> sleep(int timeout) =>
    Future<void>.delayed(Duration(milliseconds: timeout));

class ImageMock {
  final String? src;
  final String? crossOrigin;
  final Completer<Html2CanvasImage> completer = Completer<Html2CanvasImage>();

  ImageMock(this.src, this.crossOrigin) {
    images.add(this);
  }

  void onload() => completer.complete(Html2CanvasImage(this, 0, 0));
}

class XMLHttpRequestMock {
  int status = 500;
  final String method = 'GET';
  final String url;
  final String responseType;
  final int timeout;
  String? response;
  final Completer<String> completer = Completer<String>();

  XMLHttpRequestMock(this.url, this.responseType, int timeout)
      : timeout = timeout > 0 ? timeout : 5000 {
    xhr.add(this);
  }

  Future<void> load(int status, String response) async {
    this.response = response;
    this.status = status;
    // Cache.proxy's xhr.onload.
    if (status == 200) {
      completer.complete(response);
    } else {
      completer.completeError(StateError('status $status'));
    }
    await sleep(0);
  }

  void ontimeout() =>
      completer.completeError(TimeoutException('Timed out proxying'));
}

void setFeatures({
  bool supportSvgDrawing = true,
  bool supportCorsImages = true,
  bool supportCorsXhr = true,
  bool supportResponseType = false,
}) {
  Html2CanvasFeatures.supportSvgDrawing = supportSvgDrawing;
  Html2CanvasFeatures.supportCorsImages = supportCorsImages;
  Html2CanvasFeatures.supportCorsXhr = supportCorsXhr;
  Html2CanvasFeatures.supportResponseType = supportResponseType;
}

Html2CanvasCache cacheOf(Html2CanvasContext context) =>
    context.cache as Html2CanvasCache;

void main() {
  group('cache-storage', () {
    setUp(() => setFeatures());
    tearDown(() {
      xhr.clear();
      images.clear();
    });
    tearDownAll(() {
      // Back to the defaults of the port.
      setFeatures(supportResponseType: true);
    });

    test('addImage adds images to cache', () async {
      final Html2CanvasCache cache =
          cacheOf(createMockContext('http://example.com', proxyUrl: null));
      await cache.addImage('http://example.com/test.jpg');
      await cache.addImage('http://example.com/test2.jpg');

      expect(images.length, 2);
      expect(images[0].src, 'http://example.com/test.jpg');
      expect(images[1].src, 'http://example.com/test2.jpg');
    });

    test('addImage should not add duplicate entries', () async {
      final Html2CanvasCache cache =
          cacheOf(createMockContext('http://example.com'));
      await cache.addImage('http://example.com/test.jpg');
      await cache.addImage('http://example.com/test.jpg');

      expect(images.length, 1);
      expect(images[0].src, 'http://example.com/test.jpg');
    });

    group('svg', () {
      test('should add svg images correctly', () async {
        final Html2CanvasCache cache =
            cacheOf(createMockContext('http://example.com'));
        await cache.addImage('http://example.com/test.svg');
        await cache.addImage('http://example.com/test2.svg');

        expect(images.length, 2);
        expect(images[0].src, 'http://example.com/test.svg');
        expect(images[1].src, 'http://example.com/test2.svg');
      });

      test('should omit svg images if not supported', () async {
        setFeatures(supportSvgDrawing: false);
        final Html2CanvasCache cache =
            cacheOf(createMockContext('http://example.com'));
        await cache.addImage('http://example.com/test.svg');
        await cache.addImage('http://example.com/test2.svg');

        expect(images.length, 0);
      });
    });

    group('cross-origin', () {
      test('addImage should not add images it cannot load/render', () async {
        final Html2CanvasCache cache =
            cacheOf(createMockContext('http://example.com', proxyUrl: null));
        await cache.addImage('http://html2canvas.hertzen.com/test.jpg');
        expect(images.length, 0);
      });

      test('addImage should add images if tainting enabled', () async {
        final Html2CanvasCache cache = cacheOf(createMockContext(
            'http://example.com',
            allowTaint: true,
            proxyUrl: null));
        await cache.addImage('http://html2canvas.hertzen.com/test.jpg');
        expect(images.length, 1);
        expect(images[0].src, 'http://html2canvas.hertzen.com/test.jpg');
        expect(images[0].crossOrigin, null);
      });

      test('addImage should add images if cors enabled', () async {
        final Html2CanvasCache cache =
            cacheOf(createMockContext('http://example.com', useCORS: true));
        await cache.addImage('http://html2canvas.hertzen.com/test.jpg');
        expect(images.length, 1);
        expect(images[0].src, 'http://html2canvas.hertzen.com/test.jpg');
        expect(images[0].crossOrigin, 'anonymous');
      });

      test('addImage should not add images if cors enabled but not supported',
          () async {
        setFeatures(supportCorsImages: false);

        final Html2CanvasCache cache = cacheOf(createMockContext(
            'http://example.com',
            useCORS: true,
            proxyUrl: null));
        await cache.addImage('http://html2canvas.hertzen.com/test.jpg');
        expect(images.length, 0);
      });

      test('addImage should not add images to proxy if cors enabled', () async {
        final Html2CanvasCache cache =
            cacheOf(createMockContext('http://example.com', useCORS: true));
        await cache.addImage('http://html2canvas.hertzen.com/test.jpg');
        expect(images.length, 1);
        expect(images[0].src, 'http://html2canvas.hertzen.com/test.jpg');
        expect(images[0].crossOrigin, 'anonymous');
      });

      test('addImage should use proxy ', () async {
        final Html2CanvasCache cache =
            cacheOf(createMockContext('http://example.com'));
        await cache.addImage('http://html2canvas.hertzen.com/test.jpg');
        expect(xhr.length, 1);
        expect(
          xhr[0].url,
          '$proxy?url=${Uri.encodeComponent('http://html2canvas.hertzen.com/test.jpg')}&responseType=text',
        );
        await xhr[0].load(200, '<data response>');

        expect(images.length, 1);
        expect(images[0].src, '<data response>');
      });

      test('proxy should respect imageTimeout', () async {
        final Html2CanvasCache cache =
            cacheOf(createMockContext('http://example.com', imageTimeout: 10));
        await cache.addImage('http://html2canvas.hertzen.com/test.jpg');

        expect(xhr.length, 1);
        expect(
          xhr[0].url,
          '$proxy?url=${Uri.encodeComponent('http://html2canvas.hertzen.com/test.jpg')}&responseType=text',
        );
        expect(xhr[0].timeout, 10);
        xhr[0].ontimeout();
        await expectLater(
          cache.match('http://html2canvas.hertzen.com/test.jpg'),
          throwsA(anything),
          reason: 'Expected result to timeout',
        );
      });
    });

    test('match should return cache entry', () async {
      final Html2CanvasCache cache =
          cacheOf(createMockContext('http://example.com'));
      await cache.addImage('http://example.com/test.jpg');

      images[0].onload();

      final Html2CanvasImage? response =
          await cache.match('http://example.com/test.jpg');

      expect(
          (response!.source as ImageMock).src, 'http://example.com/test.jpg');
    });

    test('image should respect imageTimeout', () async {
      final Html2CanvasCache cache =
          cacheOf(createMockContext('http://example.com', imageTimeout: 10));
      unawaited(cache.addImage('http://example.com/test.jpg'));

      await expectLater(
        cache.match('http://example.com/test.jpg'),
        throwsA(anything),
        reason: 'Expected result to timeout',
      );
    });
  });
}
