import 'dart:io';
import 'dart:typed_data';

/// Writes [bytes] to the user's Downloads folder (falling back to the current
/// directory) and returns the saved path. An existing file gets a numeric
/// suffix instead of being overwritten.
Future<String> saveBinaryFile({
  required String fileName,
  required Uint8List bytes,
  required String mimeType,
}) async {
  Directory? target;
  final home =
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    final downloads = Directory('$home${Platform.pathSeparator}Downloads');
    if (await downloads.exists()) target = downloads;
  }
  target ??= Directory.current;
  final separator = Platform.pathSeparator;
  var file = File('${target.path}$separator$fileName');
  if (await file.exists()) {
    final dot = fileName.lastIndexOf('.');
    final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    final extension = dot > 0 ? fileName.substring(dot) : '';
    var copy = 2;
    while (await file.exists()) {
      file = File('${target.path}$separator$stem ($copy)$extension');
      copy++;
    }
  }
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}
