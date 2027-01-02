import 'dart:ui';

import 'avatar_look.dart';

/// Colours of hair, eyes and skin that a profile states in words, such as
/// "银发红瞳". What it does not mention is left out.
class AvatarColoring {
  final Map<AvatarTint, Color> colors;

  const AvatarColoring([this.colors = const {}]);

  /// [fields] are pairs of name and value; one named "发色" may just say "银".
  /// Everything else, [texts] included, has to name what is coloured. Earlier
  /// entries win.
  factory AvatarColoring.read({
    Iterable<(String, String)> fields = const [],
    Iterable<String> texts = const [],
  }) {
    final found = <AvatarTint, Color>{};
    void add(Map<AvatarTint, Color?> colors) {
      for (final MapEntry(:key, :value) in colors.entries) {
        if (value != null) found.putIfAbsent(key, () => value);
      }
    }

    /// The eyes belong together: a second colour from another sentence would
    /// turn them odd by accident.
    void addEyes((Color, Color?)? eyes) {
      if (eyes == null || found.containsKey(AvatarTint.eye)) return;
      add({AvatarTint.eye: eyes.$1, AvatarTint.otherEye: eyes.$2});
    }

    for (final (name, value) in fields) {
      final isHair = _hairField.hasMatch(name);
      final isEye = _eyeField.hasMatch(name);
      final isSkin = name.contains('肤');
      // "发色与瞳色" says too little about which is which.
      if ([isHair, isEye, isSkin].where((named) => named).length != 1) continue;
      if (isHair) {
        final rest = value.replaceAll(_streak, '，');
        add({
          AvatarTint.streak: _streakIn(value),
          AvatarTint.hair: _hairIn(rest) ?? _bare(rest, AvatarTint.hair),
        });
      } else if (isEye) {
        addEyes(
          _eyesIn(value) ??
              _sides(value, _bareSides) ??
              switch (_bare(value, AvatarTint.eye)) {
                final color? => (color, null),
                null => null,
              },
        );
      } else {
        add({AvatarTint.skin: _skinIn(value) ?? _bareSkin(value)});
      }
    }
    for (final text in [for (final (_, value) in fields) value, ...texts]) {
      final rest = text.replaceAll(_streak, '，');
      add({
        AvatarTint.streak: _streakIn(text),
        AvatarTint.hair: _hairIn(rest),
        AvatarTint.skin: _skinIn(text),
      });
      addEyes(_eyesIn(text));
    }
    return AvatarColoring(Map.unmodifiable(found));
  }

  AvatarLook applyTo(AvatarLook look) {
    var result = look;
    for (final MapEntry(:key, :value) in colors.entries) {
      result = result.withColor(key, value);
    }
    return colors.containsKey(AvatarTint.streak)
        ? result.withStreak(true)
        : result;
  }

  /// What a finished avatar looks like, in words that [AvatarColoring.read]
  /// understands.
  static Map<String, String> describe(AvatarLook look) {
    String name(AvatarTint tint) => _nameOf(tint, look.color(tint));
    return {
      '发色': name(AvatarTint.hair),
      '瞳色': look.hasOddEyes
          ? '左眼${name(AvatarTint.otherEye)}，右眼${name(AvatarTint.eye)}'
          : name(AvatarTint.eye),
    };
  }

  /// The closest colour that has a name.
  static String _nameOf(AvatarTint tint, Color color) {
    var best = '';
    var distance = double.infinity;
    for (final (value, label) in [
      ...tint.presets,
      for (final MapEntry(:key, value: (hair, eye)) in _words.entries)
        (tint == AvatarTint.hair ? hair : eye, key),
    ]) {
      final other = Color(value);
      final (r, g, b) = (
        other.r - color.r,
        other.g - color.g,
        other.b - color.b,
      );
      final d = r * r + g * g + b * b;
      // The first one wins: presets before words, common words before rare.
      if (d < distance - 1e-9) (best, distance) = (label, d);
    }
    return best.length == 1 ? '$best色' : best;
  }

  /// Colours to show next to [value] in a profile. Nothing for details that
  /// are not about hair, eyes or skin.
  static List<Color> swatches(String name, String value) {
    final colors = AvatarColoring.read(fields: [(name, value)]).colors;
    return [
      if (_hairField.hasMatch(name)) ...[
        ?colors[AvatarTint.hair],
        ?colors[AvatarTint.streak],
      ] else if (_eyeField.hasMatch(name)) ...[
        ?colors[AvatarTint.otherEye],
        ?colors[AvatarTint.eye],
      ] else if (name.contains('肤'))
        ?colors[AvatarTint.skin],
    ];
  }

  static final _hairField = RegExp('发色|头发|发型|毛色');
  static final _eyeField = RegExp('瞳|眸|眼(?!镜|罩)');

  /// Names of colours, for hair and for eyes.
  static const _words = <String, (int, int)>{
    '黑': (0xFF1E2126, 0xFF2A2A33),
    '墨': (0xFF1E2126, 0xFF2A2A33),
    '棕': (0xFF8A5A3A, 0xFF6B4528),
    '褐': (0xFF8A5A3A, 0xFF6B4528),
    '茶': (0xFF8A5A3A, 0xFF7A5230),
    '栗': (0xFF6E4630, 0xFF6B4528),
    '咖啡': (0xFF6E4630, 0xFF4A3222),
    '亚麻': (0xFFC9A77A, 0xFF9C7A4A),
    '红棕': (0xFFB4472E, 0xFF8A3B24),
    '酒红': (0xFF7A2E3A, 0xFF7A2436),
    '红': (0xFFB5303A, 0xFFA3263B),
    '赤': (0xFFB5303A, 0xFFA3263B),
    '绯': (0xFFB5303A, 0xFFA3263B),
    '血红': (0xFF8E1F2D, 0xFF8E1F2D),
    '血色': (0xFF8E1F2D, 0xFF8E1F2D),
    '橙': (0xFFE08A3C, 0xFFC26A1E),
    '橘': (0xFFE08A3C, 0xFFC26A1E),
    '琥珀': (0xFFB4783A, 0xFFB07A12),
    '金': (0xFFE0B45C, 0xFFC8941A),
    '黄': (0xFFE0B45C, 0xFFC8941A),
    '白金': (0xFFE9DDB8, 0xFFC8A860),
    '铂金': (0xFFE9DDB8, 0xFFC8A860),
    '银': (0xFFE9E6EE, 0xFF8E99AD),
    '白': (0xFFE9E6EE, 0xFFB4BDCB),
    '银灰': (0xFFB9BECA, 0xFF8E99AD),
    '灰': (0xFF8E97A6, 0xFF6B7280),
    '蓝': (0xFF3F6FB8, 0xFF2F78B8),
    '天蓝': (0xFF7DB9E0, 0xFF3E8FC9),
    '冰蓝': (0xFFA9D3EA, 0xFF6DB7E3),
    '水蓝': (0xFF7DB9E0, 0xFF3E8FC9),
    '藏青': (0xFF33406B, 0xFF22305C),
    '青': (0xFF3F8C7A, 0xFF2F8A80),
    '碧': (0xFF3F8C7A, 0xFF2F8A80),
    '绿': (0xFF4F9A5F, 0xFF2F7D57),
    '翠': (0xFF4F9A5F, 0xFF2F7D57),
    '墨绿': (0xFF2F5D50, 0xFF24543F),
    '紫': (0xFF7A4FB5, 0xFF6A3FA8),
    '粉': (0xFFD77A9A, 0xFFC9648A),
    '樱': (0xFFEBA9BD, 0xFFC9648A),
  };

  /// A colour word with its shade: "深蓝", "乌黑", "银白色". The last word
  /// counts, as in "银白" or "粉紫", unless both together have a name.
  static final _color = () {
    final words = _words.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return '(?:深|暗|浅|淡|亮|乌|漆|雪|火|鲜|纯|苍)?(?:${words.join('|')}){1,2}色?';
  }();

  static Color _parse(String text, AvatarTint tint) {
    var (name, color) = ('', const Color(0xFF000000));
    // "红棕" has a name of its own; in "粉紫" the last word decides.
    for (final MapEntry(:key, value: (hair, eye)) in _words.entries) {
      final end = text.lastIndexOf(key) + key.length;
      if (!text.contains(key)) continue;
      final best = name.isEmpty ? -1 : text.lastIndexOf(name) + name.length;
      if (end > best || end == best && key.length > name.length) {
        name = key;
        color = Color(tint == AvatarTint.eye ? eye : hair);
      }
    }
    if (const ['黑', '白', '银'].contains(name)) return color;
    if (text.startsWith(RegExp('深|暗'))) return mixAvatarColor(color, 0, .35);
    if (text.startsWith(RegExp('浅|淡'))) {
      return mixAvatarColor(color, 255, .35);
    }
    return color;
  }

  /// A colour after its noun: "是黑色", or the colour alone when nothing else
  /// it could belong to follows, as in "短发红衣".
  static final _named =
      '(?:(?:是|为|呈|：|:)($_color)|($_color)(?=\$|[，。；、,;.\\s左右而]))';

  static const _hairKinds =
      '(?:的|及腰|及肩|齐腰|齐肩|披肩|中长|长|短|微|卷|直|双|单|高|低|侧|碎|秀|头'
      '|蓬松|柔顺|凌乱|大波浪|波浪)*';

  /// Not "发现", nor "发带" and other things worn in the hair.
  static const _hairNoun =
      '(?:发(?![现生出动卡带夹饰圈簪箍绳冠送射布明光起财呆怒抖烫霉誓言烧作热病疯放给展行掘售育])|马尾|辫|刘海'
      '|丸子头|长直|毛(?![衣巾笔球绒线毯皮驴狐犬狼兔猫狗虎茸丫]))';
  static final _hair = RegExp(
    '($_color)$_hairKinds$_hairNoun'
    '|(?:头发|发色|长发|短发|发丝)(?:颜色)?$_named',
  );

  static final _streak = RegExp(
    '挑染(?:成|了|着|的|为|：|:)*(?:一[缕撮抹])?($_color)|($_color)的?挑染(?!(?:成|了|着|的|为|：|:)*$_color)',
  );

  static const _eyeNoun =
      '(?:瞳(?:孔|仁|色)?|眸子?|眼(?:睛|眸|瞳|珠)|眼(?![镜影线罩泪圈神角眶袋病屎皮睑]))';
  static const _eyeKinds = '(?:的|一双|双|大|圆|竖|猫|狐|狭长|细长|明亮|清澈|桃花|丹凤|杏|凤)*';
  static final _eyes = RegExp(
    '($_color)$_eyeKinds$_eyeNoun'
    '|(?:眼睛|眼眸|眼瞳|瞳孔|瞳色|双眼|双眸|双瞳|眸色)(?:颜色)?$_named',
  );

  /// "翻白眼" and "青眼有加" are not about colours.
  static final _figurative = RegExp(r'^(?:白|青)眼$');
  static final _oddPair = RegExp(
    '($_color)[和与、/]?($_color)的?(?:异色?|鸳鸯)(?:瞳|眼|眸)',
  );
  static final _clearSides = (
    RegExp('左(?:眼|瞳|眸)(?:睛|孔)?的?$_named'),
    RegExp('右(?:眼|瞳|眸)(?:睛|孔)?的?$_named'),
  );
  static final _bareSides = (
    RegExp('左[眼瞳眸边]?(?:是|为|：|:)?($_color)'),
    RegExp('右[眼瞳眸边]?(?:是|为|：|:)?($_color)'),
  );

  /// Things near hair or eyes that have a colour of their own.
  static final _worn = RegExp(
    '$_color的?(?:框|边|细框|圆框|发[卡带夹饰圈簪箍绳冠]|丝带|头绳|蝴蝶结|眼镜|眼罩|眼影|眼线)',
  );

  static final _skinNoun = RegExp('皮肤|肌肤|肤色|肤');
  static final _skin = RegExp(
    '($_skinWords)色?的?(?:皮肤|肌肤|肤)'
    '|(?:皮肤|肌肤|肤色|肤)(?:颜色)?(?:很|偏|较|是|为|呈|：|:)*($_skinWords)'
    '|(黑)皮(?![鞋衣靴革手包带书裤夹箱本质猫狗])',
  );
  static final _skinWords = [..._skins.keys].reduce((a, b) => '$a|$b');
  static const _skins = <String, int>{
    '雪白': 0xFFFBE6D8,
    '苍白': 0xFFFBE6D8,
    '惨白': 0xFFFBE6D8,
    '白皙': 0xFFFBE6D8,
    '白嫩': 0xFFFBE6D8,
    '冷白': 0xFFFBE6D8,
    '小麦': 0xFFCF9C78,
    '麦': 0xFFCF9C78,
    '蜜': 0xFFCF9C78,
    '古铜': 0xFFA8734F,
    '浅棕': 0xFFCF9C78,
    '深棕': 0xFF75492F,
    '棕': 0xFFA8734F,
    '褐': 0xFFA8734F,
    '黝黑': 0xFF75492F,
    '黑': 0xFF75492F,
    '雪': 0xFFFBE6D8,
    '白': 0xFFFBE6D8,
    '淡绿': 0xFFC9D8C0,
    '绿': 0xFFC9D8C0,
    '淡蓝': 0xFFC5CDE8,
    '蓝': 0xFFC5CDE8,
    '淡紫': 0xFFD9C2E0,
    '紫': 0xFFD9C2E0,
  };

  /// "讨厌银发" and "银发的哥哥" are about somebody else.
  static final _notBefore = RegExp(
    '(?:不是|并非|没有|讨厌|厌恶|害怕|喜欢|羡慕|爱上了?|寻找|那个|遇见|遇到)(?:了|着|过|的|一个|一名|一位)*\$',
  );
  static final _notAfter = RegExp(
    '^的?(?:哥哥|姐姐|弟弟|妹妹|父亲|母亲|爸爸|妈妈|师父|师傅|老师|朋友|恋人|敌人|仇人)',
  );

  /// The first match that is about this person, as the colour it names.
  static String? _first(RegExp pattern, String text, {RegExp? except}) {
    for (final match in pattern.allMatches(text)) {
      if (except != null && except.hasMatch(match[0]!)) continue;
      if (_notBefore.hasMatch(text.substring(0, match.start))) continue;
      if (_notAfter.hasMatch(text.substring(match.end))) continue;
      for (var i = 1; i <= match.groupCount; i++) {
        if (match[i] case final color?) return color;
      }
    }
    return null;
  }

  static Color? _hairIn(String text) => switch (_first(_hair, text)) {
    final word? => _parse(word, AvatarTint.hair),
    null => null,
  };

  static Color? _streakIn(String text) => switch (_first(_streak, text)) {
    final word? => _parse(word, AvatarTint.streak),
    null => null,
  };

  /// The right eye of the person, on the left of the picture, comes first.
  static (Color, Color?)? _eyesIn(String text) {
    final sides = _sides(text, _clearSides);
    if (sides != null) return sides;
    for (final match in _oddPair.allMatches(text)) {
      if (_notBefore.hasMatch(text.substring(0, match.start))) continue;
      return (
        _parse(match[2]!, AvatarTint.eye),
        _parse(match[1]!, AvatarTint.eye),
      );
    }
    final word = _first(_eyes, text, except: _figurative);
    return word == null ? null : (_parse(word, AvatarTint.eye), null);
  }

  /// "左眼金色，右眼蓝色", or one of them and the usual colour for the other.
  static (Color, Color?)? _sides(String text, (RegExp, RegExp) patterns) {
    final left = _first(patterns.$1, text), right = _first(patterns.$2, text);
    if (left == null && right == null) return null;
    final rest = text.replaceAll(patterns.$1, '，').replaceAll(patterns.$2, '，');
    final usual = _first(_eyes, rest, except: _figurative) ?? left ?? right!;
    final rightEye = _parse(right ?? usual, AvatarTint.eye);
    final leftEye = _parse(left ?? usual, AvatarTint.eye);
    return (rightEye, leftEye == rightEye ? null : leftEye);
  }

  /// The only thing a field is about needs no name.
  static Color? _bare(String text, AvatarTint tint) {
    if (parseAvatarHex(text) case final color?) return color;
    final word = _first(RegExp('($_color)'), text.replaceAll(_worn, '，'));
    return word == null ? null : _parse(word, tint);
  }

  static Color? _skinIn(String text) => switch (_first(_skin, text)) {
    final word? => Color(_skins[word]!),
    null => null,
  };

  static Color? _bareSkin(String text) {
    if (parseAvatarHex(text) case final color?) return color;
    final word = _first(
      RegExp('($_skinWords)'),
      text.replaceAll(_skinNoun, ''),
    );
    return word == null ? null : Color(_skins[word]!);
  }
}
