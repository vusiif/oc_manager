/// Escapes SQLite `LIKE` wildcard characters (`\`, `%`, `_`) so user search
/// queries match literal characters when paired with `ESCAPE '\'`.
String escapeSqlLike(String input) {
  return input
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');
}

/// Builds a `%escaped%` SQLite LIKE pattern safe for `ESCAPE '\'`.
String buildContainsLikePattern(String keyword) {
  return '%${escapeSqlLike(keyword)}%';
}
