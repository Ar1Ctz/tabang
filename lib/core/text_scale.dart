import 'package:flutter/painting.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Checked display choices. The multiplier is in addition to system text size.
enum TextSizeOption {
  standard(1.0, 'Default', 'Use the device text size'),
  large(1.15, 'Large', 'Slightly larger text'),
  extraLarge(1.3, 'Extra large', 'Largest text');

  const TextSizeOption(this.scale, this.label, this.description);
  final double scale;
  final String label;
  final String description;
  String get percentLabel => '${(scale * 100).round()}%';

  static TextSizeOption nearest(double scale) => values.reduce(
    (a, b) => (scale - b.scale).abs() < (scale - a.scale).abs() ? b : a,
  );

  TextScaler applyTo(TextScaler device) =>
      this == standard ? device : _DisplayTextScaler(device, scale);

  // Device-local only. Never send appearance choices to the study store.
  static const _key = 'tabang.display.textSize';
  static Future<TextSizeOption> load() async {
    try {
      final value = (await SharedPreferences.getInstance()).get(_key);
      return values.where((option) => option.name == value).firstOrNull ??
          standard;
    } on Exception {
      return standard; // Storage can be disabled in a private browser window.
    }
  }

  Future<void> save() async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, name);
    } on Exception {
      // The choice still works for this session if storage is unavailable.
    }
  }
}

/// Preserve the platform's scaling curve instead of measuring it at one size.
class _DisplayTextScaler extends TextScaler {
  const _DisplayTextScaler(this.device, this.multiplier);
  final TextScaler device;
  final double multiplier;

  @override
  double scale(double fontSize) => device.scale(fontSize) * multiplier;
  @override
  double get textScaleFactor => scale(14) / 14;
  @override
  bool operator ==(Object other) =>
      other is _DisplayTextScaler &&
      other.device == device &&
      other.multiplier == multiplier;
  @override
  int get hashCode => Object.hash(device, multiplier);
}
