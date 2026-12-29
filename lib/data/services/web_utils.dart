import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

/// Web helper utilities built on `package:web` and `dart:js_interop`
/// so the app stays compatible with both `dart2js` and `dart2wasm`.
class WebUtils {
  /// Resizes and JPEG-compresses [sourceBytes] in the browser using an HTML5 Canvas.
  /// Falls back to [sourceBytes] if decoding or canvas encoding fails.
  static Future<Uint8List> createThumbnail(
    Uint8List sourceBytes, {
    int maxDimension = 480,
    double quality = 0.74,
  }) async {
    try {
      final blob = web.Blob([sourceBytes.toJS].toJS);
      final objectUrl = web.URL.createObjectURL(blob);

      try {
        final img = web.HTMLImageElement();
        final loadCompleter = Completer<void>();

        img.onLoad.first.then((_) {
          if (!loadCompleter.isCompleted) loadCompleter.complete();
        });
        img.onError.first.then((_) {
          if (!loadCompleter.isCompleted) {
            loadCompleter.completeError(Exception('Failed to decode image'));
          }
        });

        img.src = objectUrl;
        await loadCompleter.future;

        final origW = img.naturalWidth;
        final origH = img.naturalHeight;
        if (origW <= 0 || origH <= 0) return sourceBytes;

        int targetW = origW;
        int targetH = origH;
        if (origW > maxDimension || origH > maxDimension) {
          if (origW >= origH) {
            targetW = maxDimension;
            targetH = ((origH * maxDimension) / origW).round().clamp(1, maxDimension);
          } else {
            targetH = maxDimension;
            targetW = ((origW * maxDimension) / origH).round().clamp(1, maxDimension);
          }
        }

        final canvas = web.HTMLCanvasElement()
          ..width = targetW
          ..height = targetH;
        final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
        if (ctx == null) return sourceBytes;

        ctx.drawImage(img, 0, 0, targetW, targetH);

        final blobCompleter = Completer<web.Blob?>();
        canvas.toBlob(
          ((web.Blob? result) {
            if (!blobCompleter.isCompleted) blobCompleter.complete(result);
          }).toJS,
          'image/jpeg',
          quality.toJS,
        );

        final outBlob = await blobCompleter.future;
        if (outBlob == null) return sourceBytes;

        final arrayBuffer = await outBlob.arrayBuffer().toDart;
        final bytes = arrayBuffer.toDart.asUint8List();
        return bytes.isNotEmpty ? bytes : sourceBytes;
      } finally {
        web.URL.revokeObjectURL(objectUrl);
      }
    } catch (_) {
      return sourceBytes;
    }
  }

  /// Opens an external URL in a new tab.
  static void openUrl(String url) {
    web.window.open(url, '_blank');
  }

  /// Triggers a file download in the browser.
  static void downloadBytes(
    Uint8List bytes, {
    required String filename,
    required String mimeType,
  }) {
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: mimeType),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = filename;
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    web.URL.revokeObjectURL(url);
  }

  /// Shares an image file via Web Share API, or downloads it as fallback.
  /// Returns `true` if shared natively, `false` if downloaded via fallback.
  static Future<bool> shareOrDownloadImage(
    Uint8List bytes, {
    required String filename,
  }) async {
    try {
      final blob = web.Blob(
        [bytes.toJS].toJS,
        web.BlobPropertyBag(type: 'image/jpeg'),
      );
      final file = web.File(
        [blob].toJS,
        filename,
        web.FilePropertyBag(type: 'image/jpeg'),
      );
      final shareData = web.ShareData(
        files: [file].toJS,
        title: 'Spara bild',
      );
      await web.window.navigator.share(shareData).toDart;
      return true;
    } catch (_) {
      // Fall back to direct download below
    }

    downloadBytes(bytes, filename: filename, mimeType: 'image/jpeg');
    return false;
  }

  /// Opens a file picker for text files (e.g. `.json`) and passes the contents to [onLoaded].
  static void pickTextFile({
    required String accept,
    required void Function(String text) onLoaded,
  }) {
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = accept;
    input.onChange.listen((_) {
      final files = input.files;
      if (files == null || files.length == 0) return;
      final file = files.item(0);
      if (file == null) return;

      final reader = web.FileReader();
      reader.onLoadEnd.listen((_) {
        final result = reader.result;
        if (result != null && result.isA<JSString>()) {
          onLoaded((result as JSString).toDart);
        }
      });
      reader.readAsText(file);
    });
    input.click();
  }

  /// Requests current browser geolocation (lat, lng) if supported.
  static Future<({double lat, double lng})?> getCurrentPosition() async {
    final completer = Completer<({double lat, double lng})?>();
    try {
      web.window.navigator.geolocation.getCurrentPosition(
        ((web.GeolocationPosition pos) {
          final coords = pos.coords;
          if (!completer.isCompleted) {
            completer.complete((lat: coords.latitude, lng: coords.longitude));
          }
        }).toJS,
        ((web.GeolocationPositionError _) {
          if (!completer.isCompleted) completer.complete(null);
        }).toJS,
      );
    } catch (_) {
      if (!completer.isCompleted) completer.complete(null);
    }
    return completer.future;
  }

  /// Unregisters service workers, clears storage, and reloads from origin.
  static Future<void> forceReloadApp() async {
    try {
      final swContainer = web.window.navigator.serviceWorker;
      final regs = await swContainer.getRegistrations().toDart;
      for (var i = 0; i < regs.length; i++) {
        await regs.toDart[i].unregister().toDart;
      }
    } catch (_) {}
    try {
      web.window.localStorage.clear();
      web.window.sessionStorage.clear();
    } catch (_) {}
    await Future.delayed(const Duration(milliseconds: 300));
    web.window.location.href = web.window.location.origin;
  }
}
