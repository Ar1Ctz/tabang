import 'dart:typed_data';

Future<String> saveBinaryFile({
  required String fileName,
  required Uint8List bytes,
  required String mimeType,
}) async {
  throw UnsupportedError('File downloads are not available on this platform.');
}
