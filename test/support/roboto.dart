import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// Use the SDK's actual Material font metrics for truncation assertions.
/// Ahem gives every character the width of a square, unlike the release app.
Future<void> loadMaterialTestFont() async {
  final config = File('.dart_tool/package_config.json');
  final packages = jsonDecode(await config.readAsString())['packages'] as List;
  final flutter = packages.firstWhere((p) => p['name'] == 'flutter');
  final package = config.absolute.uri.resolve('${flutter['rootUri']}/');
  final fonts = package.resolve('../../bin/cache/artifacts/material_fonts/');
  final loader = FontLoader('Roboto');
  for (final weight in ['regular', 'medium', 'bold', 'black']) {
    final file = File.fromUri(fonts.resolve('roboto-$weight.ttf'));
    loader.addFont(file.readAsBytes().then(ByteData.sublistView));
  }
  await loader.load();
}
