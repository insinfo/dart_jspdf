/// Fallback `fileloading` implementation for runtimes without `dart:io` or
/// `dart:html`. Every request yields `null`.
library;

/// Whether synchronous loading is supported on this runtime.
bool get supportsSyncFileLoading => false;

/// Name of the active implementation (for diagnostics/tests).
String get fileLoadingPlatform => 'stub';

/// Synchronously loads [url] as a binary (latin1) string. Always `null` here.
String? platformLoadFileSync(String url, {List<String>? allowFsRead}) => null;

/// Asynchronously loads [url] as a binary (latin1) string. Always `null` here.
Future<String?> platformLoadFileAsync(String url,
        {List<String>? allowFsRead}) =>
    Future<String?>.value(null);
