import 'dart:convert';

/// Lore tags are stored as comma-separated text.
///
/// Up to 2.3.0, restoring an old version stored them as a JSON array instead,
/// so that form is still understood here.
List<String> parseLoreTags(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return const [];
  if (text.startsWith('[')) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is List) {
        return [
          for (final e in decoded)
            if (e != null && e.toString().trim().isNotEmpty)
              e.toString().trim(),
        ];
      }
    } on FormatException {
      // Not JSON: an ordinary tag that happens to start with a bracket.
    }
  }
  return text
      .split(RegExp(r'[,，、\r\n]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

String formatLoreTags(Iterable<String> tags) =>
    tags.map((e) => e.trim()).where((e) => e.isNotEmpty).join(',');
