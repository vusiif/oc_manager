#!/usr/bin/env python3
"""Generate lib/core/util/pinyin_table.dart from Windows system ICU.

Uses C:\\Windows\\System32\\icu.dll (utrans_openU / utrans_transUChars) with
the "Han-Latin" transliterator over U+4E00..U+9FA5 (20,902 CJK Unified
Ideographs), preserving ü on l/n as 'v' (matched as both 'v' and 'u' at
runtime) and adding curated alternative readings for common polyphonic
characters (simplified and traditional).

Run from the repository root:
    python tool/generate_pinyin_table.py
"""

from __future__ import annotations

import ctypes
import pathlib
import re
import unicodedata

START_CP = 0x4E00
END_CP = 0x9FA5
ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

# Curated extra readings for common polyphonic characters (surnames, names,
# everyday words, plus their traditional counterparts where distinct).
POLYPHONES: dict[str, list[str]] = {
    "重": ["zhong", "chong"],
    "乐": ["le", "yue"],
    "樂": ["le", "yue"],
    "曾": ["zeng", "ceng"],
    "单": ["dan", "shan", "chan"],
    "單": ["dan", "shan", "chan"],
    "长": ["chang", "zhang"],
    "長": ["chang", "zhang"],
    "行": ["xing", "hang"],
    "沈": ["shen", "chen"],
    "仇": ["chou", "qiu"],
    "解": ["jie", "xie"],
    "朝": ["chao", "zhao"],
    "藏": ["cang", "zang"],
    "觉": ["jue", "jiao"],
    "覺": ["jue", "jiao"],
    "尉": ["wei", "yu"],
    "翟": ["zhai", "di"],
    "盛": ["sheng", "cheng"],
    "查": ["cha", "zha"],
    "区": ["qu", "ou"],
    "區": ["qu", "ou"],
    "任": ["ren"],
    "阿": ["a", "e"],
    "柏": ["bai", "bo"],
    "薄": ["bao", "bo"],
    "秘": ["bi", "mi"],
    "差": ["cha", "chai", "ci"],
    "禅": ["chan", "shan"],
    "禪": ["chan", "shan"],
    "车": ["che", "ju"],
    "車": ["che", "ju"],
    "称": ["cheng", "chen"],
    "稱": ["cheng", "chen"],
    "传": ["chuan", "zhuan"],
    "傳": ["chuan", "zhuan"],
    "处": ["chu"],
    "處": ["chu"],
    "从": ["cong"],
    "從": ["cong"],
    "大": ["da", "dai"],
    "得": ["de", "dei"],
    "的": ["de", "di"],
    "地": ["di", "de"],
    "调": ["tiao", "diao"],
    "調": ["tiao", "diao"],
    "都": ["dou", "du"],
    "度": ["du", "duo"],
    "盖": ["gai", "ge"],
    "蓋": ["gai", "ge"],
    "葛": ["ge"],
    "给": ["gei", "ji"],
    "給": ["gei", "ji"],
    "还": ["hai", "huan"],
    "還": ["hai", "huan"],
    "和": ["he", "huo", "hu"],
    "会": ["hui", "kuai"],
    "會": ["hui", "kuai"],
    "贾": ["jia", "gu"],
    "賈": ["jia", "gu"],
    "将": ["jiang", "qiang"],
    "將": ["jiang", "qiang"],
    "降": ["jiang", "xiang"],
    "角": ["jiao", "jue"],
    "校": ["xiao", "jiao"],
    "劲": ["jin", "jing"],
    "勁": ["jin", "jing"],
    "卡": ["ka", "qia"],
    "了": ["le", "liao"],
    "陆": ["lu", "liu"],
    "陸": ["lu", "liu"],
    "露": ["lu", "lou"],
    "率": ["lv", "shuai"],
    "落": ["luo", "la"],
    "绿": ["lv", "lu"],
    "綠": ["lv", "lu"],
    "模": ["mo", "mu"],
    "缪": ["miao", "mou", "miu"],
    "繆": ["miao", "mou", "miu"],
    "哪": ["na", "ne"],
    "那": ["na", "nei"],
    "难": ["nan"],
    "難": ["nan"],
    "宁": ["ning"],
    "寧": ["ning"],
    "胖": ["pang", "pan"],
    "朴": ["piao", "pu", "po"],
    "樸": ["pu", "piao", "po"],
    "奇": ["qi", "ji"],
    "强": ["qiang", "jiang"],
    "強": ["qiang", "jiang"],
    "塞": ["sai", "se"],
    "参": ["can", "shen"],
    "參": ["can", "shen"],
    "厦": ["sha", "xia"],
    "廈": ["sha", "xia"],
    "折": ["zhe", "she"],
    "省": ["sheng", "xing"],
    "石": ["shi", "dan"],
    "识": ["shi", "zhi"],
    "識": ["shi", "zhi"],
    "数": ["shu", "shuo"],
    "數": ["shu", "shuo"],
    "说": ["shuo", "shui"],
    "說": ["shuo", "shui"],
    "宿": ["su", "xiu"],
    "万": ["wan", "mo"],
    "萬": ["wan", "mo"],
    "蔚": ["wei", "yu"],
    "系": ["xi", "ji"],
    "係": ["xi", "ji"],
    "繫": ["xi", "ji"],
    "削": ["xiao", "xue"],
    "血": ["xue", "xie"],
    "殷": ["yin", "yan"],
    "员": ["yuan", "yun"],
    "員": ["yuan", "yun"],
    "粘": ["zhan", "nian"],
    "着": ["zhe", "zhao", "zhuo"],
    "著": ["zhu", "zhe", "zhao", "zhuo"],
    "爪": ["zhao", "zhua"],
    "仔": ["zi", "zai"],
    "转": ["zhuan"],
    "轉": ["zhuan"],
}


def open_icu_han_latin():
    icu = ctypes.CDLL(r"C:\Windows\System32\icu.dll")
    icu.utrans_openU.argtypes = [
        ctypes.c_wchar_p,
        ctypes.c_int32,
        ctypes.c_int32,
        ctypes.c_wchar_p,
        ctypes.c_int32,
        ctypes.c_void_p,
        ctypes.POINTER(ctypes.c_int32),
    ]
    icu.utrans_openU.restype = ctypes.c_void_p
    icu.utrans_close.argtypes = [ctypes.c_void_p]
    icu.utrans_transUChars.argtypes = [
        ctypes.c_void_p,
        ctypes.c_wchar_p,
        ctypes.POINTER(ctypes.c_int32),
        ctypes.c_int32,
        ctypes.c_int32,
        ctypes.POINTER(ctypes.c_int32),
        ctypes.POINTER(ctypes.c_int32),
    ]
    err = ctypes.c_int32(0)
    tid = "Han-Latin"
    tr = icu.utrans_openU(tid, len(tid), 0, None, 0, None, ctypes.byref(err))
    if err.value > 0 or not tr:
        raise RuntimeError(f"utrans_openU failed with ICU error {err.value}")
    return icu, tr


def normalize_syllable(raw: str) -> str:
    nfd = unicodedata.normalize("NFD", raw.lower())
    # Preserve ü (u + combining diaeresis) as 'v' before stripping tone marks.
    nfd = nfd.replace("u\u0308", "v")
    stripped = "".join(c for c in nfd if unicodedata.category(c) != "Mn")
    parts = re.findall(r"[a-z]+", stripped)
    if not parts:
        return ""
    syl = parts[0]
    # Only l/n keep 'v' (lü/nü/lüe/nüe); j/q/x/y use 'u' in standard pinyin.
    if syl.startswith(("jv", "qv", "xv", "yv")):
        syl = syl[0] + "u" + syl[2:]
    return syl


def encode_b62(n: int) -> str:
    if n < 0 or n >= len(ALPHABET) ** 2:
        raise ValueError(f"index out of range: {n}")
    return ALPHABET[n // 62] + ALPHABET[n % 62]


def main() -> None:
    icu, tr = open_icu_han_latin()
    buf = ctypes.create_unicode_buffer(64)
    raw_readings: list[str] = []
    try:
        for cp in range(START_CP, END_CP + 1):
            ch = chr(cp)
            buf.value = ch
            text_len = ctypes.c_int32(1)
            limit = ctypes.c_int32(1)
            err = ctypes.c_int32(0)
            icu.utrans_transUChars(
                tr,
                buf,
                ctypes.byref(text_len),
                64,
                0,
                ctypes.byref(limit),
                ctypes.byref(err),
            )
            if err.value > 0:
                raw_readings.append("")
            else:
                raw_readings.append(normalize_syllable(buf.value[: text_len.value]))
    finally:
        icu.utrans_close(tr)

    # Ensure primary reading for polyphones puts the preferred first reading when
    # ICU returned a less common one (e.g. 沈 -> chen in ICU vs shen).
    extra_map: dict[int, list[str]] = {}
    for ch, readings in POLYPHONES.items():
        cp = ord(ch)
        if START_CP <= cp <= END_CP:
            idx = cp - START_CP
            base = raw_readings[idx]
            merged: list[str] = []
            for r in [readings[0], base, *readings[1:]]:
                if r and r not in merged:
                    merged.append(r)
            if merged:
                raw_readings[idx] = merged[0]
                if len(merged) > 1:
                    extra_map[cp] = merged[1:]

    syllable_set = sorted({s for s in raw_readings if s})
    syllables = ["", *syllable_set]
    syl_to_idx = {s: i for i, s in enumerate(syllables)}

    encoded = "".join(encode_b62(syl_to_idx[s]) for s in raw_readings)
    assert len(encoded) == (END_CP - START_CP + 1) * 2

    lines: list[str] = []
    lines.append("// GENERATED CODE - DO NOT MODIFY BY HAND.")
    lines.append("// Generated by: python tool/generate_pinyin_table.py")
    lines.append("//")
    lines.append(
        "// Data source: Windows system ICU (icu.dll) \"Han-Latin\" transliterator"
    )
    lines.append(
        "// over U+4E00..U+9FA5 (20,902 basic CJK characters), derived from Unicode"
    )
    lines.append(
        "// CLDR / Unihan data, plus curated common polyphonic readings."
    )
    lines.append("//")
    lines.append(
        "// Unicode data license: Unicode License v3 (https://www.unicode.org/license.txt)"
    )
    lines.append(
        "// Copyright (c) 1991-2026 Unicode, Inc. All rights reserved. Distributed"
    )
    lines.append(
        "// under the Terms of Use in https://www.unicode.org/copyright.html."
    )
    lines.append("")
    lines.append("const int kPinyinRangeStart = 0x4E00;")
    lines.append("const int kPinyinRangeEnd = 0x9FA5;")
    lines.append("")
    lines.append("const List<String> _kPinyinSyllables = [")
    row = "  "
    for s in syllables:
        token = f"'{s}', "
        if len(row) + len(token) > 78:
            lines.append(row.rstrip())
            row = "  " + token
        else:
            row += token
    if row.strip():
        lines.append(row.rstrip())
    lines.append("];")
    lines.append("")
    lines.append(
        "/// Base-62 encoded 2-char syllable indices for U+4E00..U+9FA5 (20,902 chars)."
    )
    lines.append("/// Kept as a single const String so app startup does zero work.")
    lines.append("const String _kPinyinPrimaryEncoded =")
    chunk_size = 76
    for i in range(0, len(encoded), chunk_size):
        chunk = encoded[i : i + chunk_size]
        suffix = ";" if i + chunk_size >= len(encoded) else ""
        lines.append(f"    '{chunk}'{suffix}")
    lines.append("")
    lines.append(
        "/// Alternative readings for common polyphonic characters (keyed by code point)."
    )
    lines.append("const Map<int, List<String>> _kPinyinExtraReadings = {")
    for cp in sorted(extra_map):
        vals = ", ".join(f"'{r}'" for r in extra_map[cp])
        lines.append(f"  0x{cp:04X}: [{vals}], // {chr(cp)}")
    lines.append("};")
    lines.append("")
    lines.append("int _decodeB62(int unit) {")
    lines.append("  if (unit <= 57) return unit - 48; // '0'..'9'")
    lines.append("  if (unit <= 90) return unit - 55; // 'A'..'Z'")
    lines.append("  return unit - 61; // 'a'..'z'")
    lines.append("}")
    lines.append("")
    lines.append("List<List<String>>? _singleReadingCache;")
    lines.append("Map<int, List<String>>? _polyphoneCache;")
    lines.append("")
    lines.append("List<List<String>> _ensureSingleCache() {")
    lines.append("  return _singleReadingCache ??= [")
    lines.append("    for (final s in _kPinyinSyllables)")
    lines.append("      if (s.isEmpty)")
    lines.append("        const <String>[]")
    lines.append("      else if (s.contains('v'))")
    lines.append("        <String>[s, s.replaceAll('v', 'u')]")
    lines.append("      else")
    lines.append("        <String>[s],")
    lines.append("  ];")
    lines.append("}")
    lines.append("")
    lines.append(
        "/// Returns all toneless pinyin readings for [codePoint] (empty if not in table)."
    )
    lines.append(
        "/// Syllables with ü are stored with 'v' and expanded to match both 'v' and 'u'."
    )
    lines.append(
        "/// Lazily initializes tiny lookup caches on first use so startup cost is zero."
    )
    lines.append("List<String> pinyinReadingsForCodePoint(int codePoint) {")
    lines.append(
        "  if (codePoint < kPinyinRangeStart || codePoint > kPinyinRangeEnd) {"
    )
    lines.append("    return const [];")
    lines.append("  }")
    lines.append("  final extras = _kPinyinExtraReadings[codePoint];")
    lines.append("  if (extras != null) {")
    lines.append("    final cache = _polyphoneCache ??= <int, List<String>>{};")
    lines.append("    final cached = cache[codePoint];")
    lines.append("    if (cached != null) return cached;")
    lines.append("    final offset = (codePoint - kPinyinRangeStart) * 2;")
    lines.append(
        "    final idx = _decodeB62(_kPinyinPrimaryEncoded.codeUnitAt(offset)) * 62 +"
    )
    lines.append(
        "        _decodeB62(_kPinyinPrimaryEncoded.codeUnitAt(offset + 1));"
    )
    lines.append("    final primary = _kPinyinSyllables[idx];")
    lines.append("    final out = <String>[];")
    lines.append("    void add(String s) {")
    lines.append("      if (s.isEmpty) return;")
    lines.append("      if (!out.contains(s)) out.add(s);")
    lines.append("      if (s.contains('v')) {")
    lines.append("        final u = s.replaceAll('v', 'u');")
    lines.append("        if (!out.contains(u)) out.add(u);")
    lines.append("      }")
    lines.append("    }")
    lines.append("    add(primary);")
    lines.append("    for (final e in extras) {")
    lines.append("      add(e);")
    lines.append("    }")
    lines.append("    cache[codePoint] = out;")
    lines.append("    return out;")
    lines.append("  }")
    lines.append("  final offset = (codePoint - kPinyinRangeStart) * 2;")
    lines.append(
        "  final idx = _decodeB62(_kPinyinPrimaryEncoded.codeUnitAt(offset)) * 62 +"
    )
    lines.append(
        "      _decodeB62(_kPinyinPrimaryEncoded.codeUnitAt(offset + 1));"
    )
    lines.append("  return _ensureSingleCache()[idx];")
    lines.append("}")
    lines.append("")

    out_path = pathlib.Path("lib/core/util/pinyin_table.dart")
    out_path.write_text("\n".join(lines), encoding="utf-8")
    mapped = sum(1 for s in raw_readings if s)
    v_count = sum(1 for s in raw_readings if "v" in s)
    print(
        f"Wrote {out_path} ({out_path.stat().st_size} bytes): "
        f"{mapped}/{len(raw_readings)} chars mapped, {len(syllables) - 1} syllables, "
        f"{v_count} ü-syllable chars, {len(extra_map)} polyphones."
    )


if __name__ == "__main__":
    main()
