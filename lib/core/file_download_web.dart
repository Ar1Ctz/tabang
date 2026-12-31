import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// How long the temporary anchor and its Blob URL stay alive after the click.
///
/// The browser reads a Blob download asynchronously after `click()` returns.
/// Revoking the object URL in the same tick (or removing the anchor at once)
/// makes embedded browsers — including the desktop preview pane — abort the
/// transfer and keep re-requesting the same file, which shows up as the same
/// download being triggered over and over. A minute is far longer than the
/// hand-off needs and short enough that the memory is released promptly.
const Duration _downloadGrace = Duration(seconds: 60);

/// Triggers a browser download for [bytes] through a temporary anchor and a
/// Blob URL, then releases both once the browser has taken the data.
Future<String> saveBinaryFile({
  required String fileName,
  required Uint8List bytes,
  required String mimeType,
}) async {
  final blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';
  web.document.body?.appendChild(anchor);
  anchor.click();
  Timer(_downloadGrace, () {
    anchor.remove();
    web.URL.revokeObjectURL(url);
  });
  return fileName;
}
