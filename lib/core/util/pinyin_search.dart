import 'dart:typed_data';

import 'pinyin_table.dart';

/// Result of matching a pinyin query against a name or title.
///
/// Ranking order (lower is better):
/// 1. [wholeName] matches before partial-name matches
/// 2. [fromStart] matches before mid-name matches
/// 3. [syllableTier]: full syllables (0) < mixed full + initials (1) < initials only (2)
/// 4. [startIndex]: earlier character position first
class PinyinMatch implements Comparable<PinyinMatch> {
  final bool wholeName;
  final bool fromStart;

  /// `0` = all matched CJK chars used full syllables;
  /// `1` = mix of full syllables and initials;
  /// `2` = all matched CJK chars used initials only.
  final int syllableTier;
  final int startIndex;

  const PinyinMatch({
    required this.wholeName,
    required this.fromStart,
    required this.syllableTier,
    required this.startIndex,
  });

  @override
  int compareTo(PinyinMatch other) {
    if (wholeName != other.wholeName) return wholeName ? -1 : 1;
    if (fromStart != other.fromStart) return fromStart ? -1 : 1;
    if (syllableTier != other.syllableTier) {
      return syllableTier.compareTo(other.syllableTier);
    }
    return startIndex.compareTo(other.startIndex);
  }
}

/// Normalizes [raw] for pinyin search: strips whitespace and apostrophes,
/// lowercases ASCII, and returns `null` unless the result consists solely of
/// at least 2 ASCII Latin letters/digits.
String? normalizePinyinQuery(String raw) {
  if (raw.isEmpty) return null;
  final buf = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    final u = raw.codeUnitAt(i);
    // Ignore whitespace and ASCII/curly apostrophes.
    if (u == 0x20 ||
        u == 0x09 ||
        u == 0x0A ||
        u == 0x0D ||
        u == 0x3000 ||
        u == 0x27 ||
        u == 0x2019 ||
        u == 0x2018) {
      continue;
    }
    if (u >= 0x41 && u <= 0x5A) {
      buf.writeCharCode(u + 32); // A-Z -> a-z
    } else if ((u >= 0x61 && u <= 0x7A) || (u >= 0x30 && u <= 0x39)) {
      buf.writeCharCode(u);
    } else {
      return null;
    }
  }
  if (buf.length < 2) return null;
  return buf.toString();
}

bool _isAsciiAlphaNum(int u) =>
    (u >= 0x61 && u <= 0x7A) ||
    (u >= 0x41 && u <= 0x5A) ||
    (u >= 0x30 && u <= 0x39);

int _toLowerAscii(int u) => (u >= 0x41 && u <= 0x5A) ? u + 32 : u;

/// Matches [normalizedQuery] (from [normalizePinyinQuery]) against [name] by
/// pinyin (full, initials, or mixed), starting at any character of [name].
///
/// Latin letters and digits inside [name] match themselves literally.
/// Returns `null` if [name] has no CJK match (pure Latin names are already
/// handled by literal search) or if no contiguous sequence of tokens matches.
PinyinMatch? matchPinyinName(String name, String normalizedQuery) {
  if (name.isEmpty || normalizedQuery.length < 2) return null;

  final qLen = normalizedQuery.length;
  final q0 = normalizedQuery.codeUnitAt(0);

  // Quick scan: collect tokens (CJK readings or single ASCII alnum char) and
  // remember candidate starting positions where the first query char can match.
  List<List<String>?>? cjkReadings;
  List<int>? asciiUnits;
  List<int>? startCandidates;
  var hasCjk = false;
  var tokenCount = 0;

  for (var i = 0; i < name.length; i++) {
    final u = name.codeUnitAt(i);
    if (u >= kPinyinRangeStart && u <= kPinyinRangeEnd) {
      final readings = pinyinReadingsForCodePoint(u);
      if (readings.isEmpty) continue;
      hasCjk = true;
      cjkReadings ??= <List<String>?>[];
      asciiUnits ??= <int>[];
      cjkReadings.add(readings);
      asciiUnits.add(0);
      for (var r = 0; r < readings.length; r++) {
        if (readings[r].codeUnitAt(0) == q0) {
          (startCandidates ??= <int>[]).add(tokenCount);
          break;
        }
      }
      tokenCount++;
    } else if (_isAsciiAlphaNum(u)) {
      final lower = _toLowerAscii(u);
      cjkReadings ??= <List<String>?>[];
      asciiUnits ??= <int>[];
      cjkReadings.add(null);
      asciiUnits.add(lower);
      if (lower == q0) {
        (startCandidates ??= <int>[]).add(tokenCount);
      }
      tokenCount++;
    }
  }

  if (!hasCjk || startCandidates == null || cjkReadings == null) return null;

  PinyinMatch? best;
  final stride = qLen + 1;

  for (final startIdx in startCandidates) {
    // Early prune: if we already have a best match strictly better than
    // anything possible from this startIdx, stop.
    final currentBest = best;
    if (currentBest != null &&
        currentBest.wholeName &&
        currentBest.syllableTier == 0) {
      break;
    }
    if (currentBest != null && currentBest.fromStart && startIdx > 0) break;

    final seen = Uint8List((tokenCount - startIdx + 1) * stride);

    // Bitmask of match quality: bit 0 = usedFullCjk, bit 1 = usedInitCjk, bit 2 = matchedAnyCjk.
    void dfs(int tIdx, int qPos, int flags) {
      if (qPos == qLen) {
        // Require at least one CJK character matched so pure-Latin substrings
        // across punctuation don't produce false pinyin hits.
        if ((flags & 4) == 0) return;
        final usedFull = (flags & 1) != 0;
        final usedInit = (flags & 2) != 0;
        final tier = !usedInit ? 0 : (usedFull ? 1 : 2);
        final candidate = PinyinMatch(
          wholeName: startIdx == 0 && tIdx == tokenCount,
          fromStart: startIdx == 0,
          syllableTier: tier,
          startIndex: startIdx,
        );
        if (best == null || candidate.compareTo(best!) < 0) {
          best = candidate;
        }
        return;
      }
      if (tIdx >= tokenCount) return;

      final stateKey = (tIdx - startIdx) * stride + qPos;
      final bit = 1 << flags;
      if ((seen[stateKey] & bit) != 0) return;
      seen[stateKey] |= bit;

      final readings = cjkReadings![tIdx];
      if (readings == null) {
        if (asciiUnits![tIdx] == normalizedQuery.codeUnitAt(qPos)) {
          dfs(tIdx + 1, qPos + 1, flags);
        }
        return;
      }

      final qChar = normalizedQuery.codeUnitAt(qPos);
      var triedInitial = false;
      for (var r = 0; r < readings.length; r++) {
        final syl = readings[r];
        if (syl.codeUnitAt(0) != qChar) continue;
        final sylLen = syl.length;
        // Full syllable match (including 1-letter syllables like 'a', 'e', 'o').
        if (qPos + sylLen <= qLen && normalizedQuery.startsWith(syl, qPos)) {
          dfs(tIdx + 1, qPos + sylLen, flags | 1 | 4);
        }
        // Initial-only match (only meaningful when syllable has > 1 letter).
        if (sylLen > 1 && !triedInitial) {
          triedInitial = true;
          dfs(tIdx + 1, qPos + 1, flags | 2 | 4);
        }
      }
    }

    dfs(startIdx, 0, 0);
  }

  return best;
}
