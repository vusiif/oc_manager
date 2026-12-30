import 'package:material_ui/material_ui.dart';

/// Safely parses a 3-, 6-, or 8-char hex color string (with or without `#`),
/// returning [fallback] instead of throwing on corrupt input.
Color parseTagColor(String hex, {Color fallback = const Color(0xFF6B7280)}) {
  var cleaned = hex.trim();
  if (cleaned.startsWith('#')) cleaned = cleaned.substring(1);
  if (cleaned.length == 3) {
    cleaned = cleaned.split('').map((digit) => '$digit$digit').join();
  }
  if (cleaned.length == 6) cleaned = 'FF$cleaned';
  if (!RegExp(r'^[0-9a-fA-F]{8}$').hasMatch(cleaned)) return fallback;
  return Color(int.parse(cleaned, radix: 16));
}
