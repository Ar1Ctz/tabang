import 'package:flutter/services.dart';

/// Keeps a weight field numeric: digits with an optional decimal point and at
/// most one decimal place, up to three whole kilograms (so "65", "65.5" and
/// "300" are typed normally).
///
/// Rejected keystrokes or pasted letters keep the previous value instead of
/// wiping the field, so a stray key never clears a weight that was already
/// entered. Range checks (20–300 kg, 50 kg minimum to donate) still run when
/// the form is submitted.
final TextInputFormatter weightKgFormatter = TextInputFormatter.withFunction((
  oldValue,
  newValue,
) {
  final text = newValue.text;
  if (RegExp(r'^\d{0,3}(\.\d?)?$').hasMatch(text)) return newValue;
  return oldValue;
});
