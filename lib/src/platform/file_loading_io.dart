/// Dart VM implementation of the `fileloading` module (port of
/// `nodeReadFile` from jsPDF's `modules/fileloading.js`).
///
/// Reading from the local file system is disabled unless an `allowFsRead`
/// list is provided. Each entry is either an exact path (absolute or relative
/// to the current directory) or a prefix ending with a single `*` wildcard
/// (`"./fonts/*"`). The requested path is resolved (`realpath`) before being
/// matched. Files are returned as binary (latin1) strings.
library;

import 'dart:convert';
import 'dart:io';

/// Whether synchronous loading is supported on this runtime.
bool get supportsSyncFileLoading => true;

/// Name of the active implementation (for diagnostics/tests).
String get fileLoadingPlatform => 'io';

/// Resolves [path] to a normalized absolute path (like Node's
/// `path.resolve`), resolving symbolic links when the path exists.
String _resolvePath(String path, {bool realpath = true}) {
  final String absolute = File(path).absolute.path;
  String normalized = Uri.file(absolute, windows: Platform.isWindows)
      .normalizePath()
      .toFilePath(windows: Platform.isWindows);
  if (normalized.length > 1 &&
      normalized.endsWith(Platform.pathSeparator) &&
      !path.endsWith('/') &&
      !path.endsWith(Platform.pathSeparator)) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  if (realpath) {
    try {
      final FileSystemEntityType type =
          FileSystemEntity.typeSync(normalized, followLinks: true);
      if (type != FileSystemEntityType.notFound) {
        String resolved = File(normalized).resolveSymbolicLinksSync();
        if (normalized.endsWith(Platform.pathSeparator) &&
            !resolved.endsWith(Platform.pathSeparator)) {
          resolved += Platform.pathSeparator;
        }
        return resolved;
      }
    } catch (_) {
      // Fall back to the lexical resolution.
    }
  }
  return normalized;
}

/// Checks [resolvedUrl] against the [allowFsRead] patterns.
bool _isAllowed(String resolvedUrl, List<String> allowFsRead) {
  return allowFsRead.any((String allowedUrl) {
    final int starIndex = allowedUrl.indexOf('*');
    if (starIndex >= 0) {
      final String fixedPart = allowedUrl.substring(0, starIndex);
      final bool endsWithSep =
          fixedPart.endsWith('/') || fixedPart.endsWith(Platform.pathSeparator);
      String resolved =
          _resolvePath(fixedPart.isEmpty ? '.' : fixedPart, realpath: true);
      if (endsWithSep && !resolved.endsWith(Platform.pathSeparator)) {
        resolved += Platform.pathSeparator;
      }
      return resolvedUrl.startsWith(resolved);
    }
    return resolvedUrl == _resolvePath(allowedUrl);
  });
}

/// Resolves and authorizes [url]. Returns `null` when the file does not
/// exist; throws a [FileSystemException] when access is denied.
String? _authorize(String url, List<String>? allowFsRead) {
  if (allowFsRead == null) {
    throw const FileSystemException(
        'Trying to read a file from local file system. To enable this '
        'feature set the allowFsRead property of the JsPdf document.');
  }

  final String lexical = _resolvePath(url, realpath: false);
  if (FileSystemEntity.typeSync(lexical, followLinks: true) !=
      FileSystemEntityType.file) {
    return null;
  }
  final String resolved = _resolvePath(lexical);
  if (!_isAllowed(resolved, allowFsRead)) {
    throw FileSystemException(
        "Cannot read file '$resolved'. Permission denied.", resolved);
  }
  return resolved;
}

/// Synchronously reads [url] from the file system as a latin1 string.
///
/// Returns `null` if the file does not exist or cannot be read. Throws a
/// [FileSystemException] when [allowFsRead] is `null` or does not permit
/// the path.
String? platformLoadFileSync(String url, {List<String>? allowFsRead}) {
  final String? resolved = _authorize(url, allowFsRead);
  if (resolved == null) return null;
  try {
    return latin1.decode(File(resolved).readAsBytesSync());
  } catch (_) {
    return null;
  }
}

/// Asynchronously reads [url] from the file system as a latin1 string.
///
/// Permission errors are thrown synchronously-in-the-future (the returned
/// future completes with the error), I/O errors complete with `null`.
Future<String?> platformLoadFileAsync(String url,
    {List<String>? allowFsRead}) async {
  final String? resolved = _authorize(url, allowFsRead);
  if (resolved == null) return null;
  try {
    return latin1.decode(await File(resolved).readAsBytes());
  } catch (_) {
    return null;
  }
}
