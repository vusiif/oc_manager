import 'dart:math';
import 'dart:ui';

import 'avatar_gender.dart';
import 'avatar_look.dart';

/// Familiar kinds of characters, ready to use. The first entry of every list
/// makes the look shown at first; the others are for variations, which must
/// still be recognised as the same kind.
enum AvatarTemplate {
  catGirl(
    '猫娘',
    ['猫娘', '猫耳', '猫族', '猫人', '猫又', '猫妖', '猫少女', 'catgirl', 'nekomimi'],
    {
      AvatarSlot.ears: ['cat'],
      AvatarSlot.eyes: ['cat'],
      AvatarSlot.mouth: ['fang', 'smile'],
      AvatarSlot.front: ['straight', 'side', 'choppy'],
      AvatarSlot.rear: ['twin', 'bob', 'long', 'wave'],
      AvatarSlot.clothes: ['sailor', 'hoodie', 'maid'],
      AvatarSlot.background: ['halo', 'stars', 'stripes'],
    },
    extras: ['blush', 'choker'],
    hair: [0xFFD77A9A, 0xFF1E2126, 0xFFE9E6EE, 0xFF8A5A3A, 0xFFE0B45C],
    eyes: [0xFFB07A12, 0xFF2F6D57, 0xFF3E8FC9],
    outfits: [
      (0xFF1F3A5F, 0xFFC8465A, 0xFFC8465A, 0xFFF3CDD3),
      (0xFF2B2233, 0xFFD77A9A, 0xFFD77A9A, 0xFFD9C8E8),
      (0xFFF0EEE8, 0xFF3B66F5, 0xFF1F3A5F, 0xFFC7D7F7),
    ],
  ),
  foxSpirit(
    '狐妖',
    ['狐妖', '狐仙', '狐娘', '狐耳', '狐族', '狐狸精', '妖狐', '天狐', '九尾'],
    {
      AvatarSlot.ears: ['fox'],
      AvatarSlot.eyes: ['phoenix'],
      AvatarSlot.brows: ['thin', 'sharp'],
      AvatarSlot.mouth: ['smirk', 'smile'],
      AvatarSlot.face: ['sharp', 'oval'],
      AvatarSlot.front: ['middle', 'side', 'swept'],
      AvatarSlot.rear: ['long', 'wave'],
      AvatarSlot.clothes: ['hanfu', 'kimono'],
      AvatarSlot.background: ['moon', 'hills'],
    },
    extras: ['paint'],
    hair: [0xFFE9E6EE, 0xFFB4472E, 0xFFE0B45C, 0xFF1E2126],
    eyes: [0xFFB07A12, 0xFFA3263B, 0xFF6A3FA8],
    outfits: [
      (0xFFF0EEE8, 0xFFA3263B, 0xFFA3263B, 0xFFF3CDD3),
      (0xFF8E3A46, 0xFFE8D9BE, 0xFFC8465A, 0xFFF1DDA9),
      (0xFF2B2233, 0xFFD9B25F, 0xFFA3263B, 0xFF5B4A6E),
    ],
  ),
  bunnyGirl(
    '兔耳娘',
    ['兔娘', '兔耳', '兔族', '兔人', '兔妖', '兔女郎', '玉兔'],
    {
      AvatarSlot.ears: ['rabbit'],
      AvatarSlot.eyes: ['big'],
      AvatarSlot.brows: ['soft', 'sad'],
      AvatarSlot.mouth: ['smile', 'oh', 'calm'],
      AvatarSlot.face: ['round'],
      AvatarSlot.front: ['curl', 'straight', 'side'],
      AvatarSlot.rear: ['wave', 'bob', 'puff'],
      AvatarSlot.clothes: ['turtle', 'maid', 'shirt'],
      AvatarSlot.background: ['stars', 'halo', 'plain'],
    },
    extras: ['blush'],
    hair: [0xFFE9E6EE, 0xFFD77A9A, 0xFF8A5A3A, 0xFFE0B45C],
    eyes: [0xFFA3263B, 0xFF6A3FA8, 0xFF3E8FC9],
    outfits: [
      (0xFFC9778B, 0xFFFFFFFF, 0xFFC9778B, 0xFFF7D3B8),
      (0xFF6A5A9E, 0xFFFFFFFF, 0xFF6A5A9E, 0xFFD9C8E8),
      (0xFF4F7A5B, 0xFFFFFFFF, 0xFF4F7A5B, 0xFFD3E2C8),
    ],
  ),
  dogBoy(
    '犬耳少年',
    ['犬耳', '犬族', '犬娘', '犬人', '狗耳', '狼人', '人狼', '狼族', '狼耳', '狼娘', 'werewolf'],
    {
      AvatarSlot.ears: ['dog'],
      AvatarSlot.eyes: ['big', 'droop', 'happy'],
      AvatarSlot.brows: ['thick', 'soft'],
      AvatarSlot.mouth: ['laugh', 'fang'],
      AvatarSlot.face: ['round', 'oval'],
      AvatarSlot.front: ['choppy', 'curl', 'side'],
      AvatarSlot.rear: ['short'],
      AvatarSlot.clothes: ['hoodie', 'tee'],
      AvatarSlot.background: ['rays', 'halo'],
    },
    extras: ['tape'],
    hair: [0xFF8A5A3A, 0xFFE0B45C, 0xFF4A3628, 0xFF8E97A6],
    eyes: [0xFF4A3222, 0xFF3E8FC9, 0xFFB07A12],
    outfits: [
      (0xFFC98A2B, 0xFFFFFFFF, 0xFF4F7A5B, 0xFFBFD9D6),
      (0xFF3B66F5, 0xFFFFFFFF, 0xFF1F3A5F, 0xFFF1DDA9),
      (0xFF4B5563, 0xFFF2B705, 0xFFC8465A, 0xFFF7D3B8),
    ],
  ),
  vampire(
    '吸血鬼',
    ['吸血鬼', '吸血姬', '血族', 'vampire'],
    {
      AvatarSlot.eyes: ['phoenix', 'half'],
      AvatarSlot.brows: ['sharp', 'thin'],
      AvatarSlot.mouth: ['fang'],
      AvatarSlot.nose: ['bridge'],
      AvatarSlot.face: ['sharp'],
      AvatarSlot.ears: ['elf'],
      AvatarSlot.front: ['back', 'swept', 'middle'],
      AvatarSlot.rear: ['short', 'long', 'wave'],
      AvatarSlot.clothes: ['cape'],
      AvatarSlot.background: ['moon'],
    },
    skin: [0xFFFBE6D8, 0xFFC5CDE8],
    hair: [0xFF1E2126, 0xFFE9E6EE, 0xFF7A2E3A],
    eyes: [0xFFA3263B],
    outfits: [
      (0xFF2B2233, 0xFFA3263B, 0xFFA3263B, 0xFF5B4A6E),
      (0xFF1E2126, 0xFF7A2E3A, 0xFF7A2E3A, 0xFF47557E),
      (0xFF7A2E3A, 0xFFD9B25F, 0xFF2B2233, 0xFFCFD3DA),
    ],
  ),
  elf(
    '精灵',
    ['精灵', 'elf'],
    {
      AvatarSlot.ears: ['elf'],
      AvatarSlot.eyes: ['almond'],
      AvatarSlot.brows: ['thin'],
      AvatarSlot.mouth: ['calm', 'smile'],
      AvatarSlot.nose: ['bridge', 'dot'],
      AvatarSlot.front: ['middle', 'swept', 'side'],
      AvatarSlot.rear: ['long', 'braid', 'high'],
      AvatarSlot.clothes: ['cloak', 'hanfu'],
      AvatarSlot.hat: ['flowers', 'none'],
      AvatarSlot.background: ['hills', 'halo'],
    },
    hair: [0xFFE0B45C, 0xFFE9E6EE, 0xFF3F8C7A],
    eyes: [0xFF2F6D57, 0xFF3E8FC9, 0xFF6A3FA8],
    outfits: [
      (0xFF4F7A5B, 0xFFE8D9BE, 0xFFF0EEE8, 0xFFD3E2C8),
      (0xFF2F5D50, 0xFFD9B25F, 0xFFE0B45C, 0xFFBFD9D6),
      (0xFFF0EEE8, 0xFF9CC5E8, 0xFFD77A9A, 0xFFC7D7F7),
    ],
  ),
  angel(
    '天使',
    ['天使', '神使', 'angel'],
    {
      AvatarSlot.hat: ['halo'],
      AvatarSlot.eyes: ['big', 'happy', 'almond'],
      AvatarSlot.mouth: ['smile', 'calm'],
      AvatarSlot.front: ['curl', 'side', 'middle'],
      AvatarSlot.rear: ['wave', 'long', 'puff', 'short'],
      AvatarSlot.clothes: ['hanfu', 'cloak'],
      AvatarSlot.background: ['rays', 'stars'],
    },
    extras: ['blush'],
    hair: [0xFFE0B45C, 0xFFE9E6EE, 0xFFD77A9A],
    eyes: [0xFF3E8FC9, 0xFFB07A12],
    outfits: [
      (0xFFF0EEE8, 0xFFD9B25F, 0xFFE0B45C, 0xFFC7D7F7),
      (0xFFF0EEE8, 0xFF9CC5E8, 0xFFE0B45C, 0xFFF1DDA9),
    ],
  ),
  demon(
    '恶魔',
    ['恶魔', '魔族', '魔王', '魔鬼', '魅魔', '堕天使', 'demon'],
    {
      AvatarSlot.horns: ['curved'],
      AvatarSlot.ears: ['elf'],
      AvatarSlot.eyes: ['cat', 'half', 'phoenix'],
      AvatarSlot.brows: ['angry', 'sharp'],
      AvatarSlot.mouth: ['smirk', 'fang'],
      AvatarSlot.face: ['sharp'],
      AvatarSlot.front: ['veil', 'swept', 'spiky'],
      AvatarSlot.rear: ['flip', 'long', 'short'],
      AvatarSlot.clothes: ['cape', 'suit'],
      AvatarSlot.background: ['rays', 'moon'],
    },
    skin: [0xFFD9C2E0, 0xFFF6D9C6, 0xFFA8734F],
    hair: [0xFF7A4FB5, 0xFF1E2126, 0xFFB4472E],
    eyes: [0xFFB07A12, 0xFFA3263B],
    outfits: [
      (0xFF2B2233, 0xFF6A3FA8, 0xFF6A3FA8, 0xFF5B4A6E),
      (0xFF1E2126, 0xFFA3263B, 0xFFA3263B, 0xFFF7D3B8),
    ],
  ),
  oni(
    '鬼族',
    ['鬼族', '鬼人', '恶鬼', '般若'],
    {
      AvatarSlot.horns: ['oni'],
      AvatarSlot.eyes: ['phoenix', 'cat'],
      AvatarSlot.brows: ['thick', 'angry'],
      AvatarSlot.mouth: ['fang', 'laugh'],
      AvatarSlot.front: ['choppy', 'spiky', 'straight'],
      AvatarSlot.rear: ['long', 'high', 'short'],
      AvatarSlot.clothes: ['hanfu', 'kimono'],
      AvatarSlot.background: ['stripes', 'moon'],
    },
    extras: ['paint'],
    hair: [0xFF1E2126, 0xFFE9E6EE, 0xFFB4472E],
    eyes: [0xFFA3263B, 0xFFB07A12],
    outfits: [
      (0xFF8E3A46, 0xFFD9B25F, 0xFFC8465A, 0xFFF1DDA9),
      (0xFF2B2233, 0xFFA3263B, 0xFFC8465A, 0xFFCFD3DA),
      (0xFF1F3A5F, 0xFFE8D9BE, 0xFFC8465A, 0xFFF7D3B8),
    ],
  ),
  dragon(
    '龙族',
    ['龙族', '龙人', '龙娘', '龙女', '龙王', '龙裔', '巨龙', 'dragon'],
    {
      AvatarSlot.horns: ['antler'],
      AvatarSlot.ears: ['fin', 'elf'],
      AvatarSlot.eyes: ['cat'],
      AvatarSlot.brows: ['sharp'],
      AvatarSlot.mouth: ['calm', 'stern'],
      AvatarSlot.front: ['middle', 'swept', 'side'],
      AvatarSlot.rear: ['long', 'wave'],
      AvatarSlot.clothes: ['kimono', 'hanfu'],
      AvatarSlot.background: ['hills', 'moon'],
    },
    hair: [0xFF33406B, 0xFFE9E6EE, 0xFF3F8C7A, 0xFF1E2126],
    eyes: [0xFFB07A12, 0xFF3E8FC9],
    outfits: [
      (0xFF1F3A5F, 0xFFD9B25F, 0xFF3F8C7A, 0xFFBFD9D6),
      (0xFF2F5D50, 0xFFD9B25F, 0xFF4F7A5B, 0xFFD3E2C8),
      (0xFFF0EEE8, 0xFF9CC5E8, 0xFF3E8FC9, 0xFFC7D7F7),
    ],
  ),
  merfolk(
    '人鱼',
    ['人鱼', '鲛人', '海妖', 'mermaid'],
    {
      AvatarSlot.ears: ['fin'],
      AvatarSlot.eyes: ['big', 'almond'],
      AvatarSlot.brows: ['thin'],
      AvatarSlot.mouth: ['calm', 'smile'],
      AvatarSlot.front: ['side', 'middle'],
      AvatarSlot.rear: ['wave'],
      AvatarSlot.clothes: ['tee', 'cloak'],
      AvatarSlot.background: ['halo', 'stars'],
    },
    extras: ['earring', 'choker'],
    skin: [0xFFFBE6D8, 0xFFC5CDE8, 0xFFCF9C78],
    hair: [0xFF3F8C7A, 0xFF33406B, 0xFFD77A9A, 0xFF7A4FB5],
    eyes: [0xFF3E8FC9, 0xFF6A3FA8],
    outfits: [
      (0xFF3F6F78, 0xFF63D8D2, 0xFF3E8FC9, 0xFFBFD9D6),
      (0xFF6A5A9E, 0xFF63D8D2, 0xFF6A3FA8, 0xFF47557E),
    ],
  ),
  witch(
    '魔女',
    ['魔女', '女巫', '巫师', '法师', '魔法使', '魔导师', '术士', 'witch', 'wizard', 'mage'],
    {
      AvatarSlot.hat: ['witch'],
      AvatarSlot.eyes: ['almond', 'big', 'half'],
      AvatarSlot.mouth: ['smirk', 'smile'],
      AvatarSlot.front: ['side', 'veil', 'straight'],
      AvatarSlot.rear: ['wave', 'long', 'braid'],
      AvatarSlot.clothes: ['cloak', 'shirt'],
      AvatarSlot.background: ['stars', 'moon'],
    },
    extras: ['mole'],
    hair: [0xFF7A4FB5, 0xFFB4472E, 0xFF1E2126, 0xFFE9E6EE],
    eyes: [0xFF2F6D57, 0xFF6A3FA8, 0xFFB07A12],
    outfits: [
      (0xFF2B2233, 0xFFD9B25F, 0xFF2B2233, 0xFFD9C8E8),
      (0xFF1F3A5F, 0xFFF2B705, 0xFF33406B, 0xFF47557E),
      (0xFF4F7A5B, 0xFFE8D9BE, 0xFF2F5D50, 0xFFF1DDA9),
    ],
  ),
  knight(
    '骑士',
    ['骑士', 'knight', 'paladin'],
    {
      AvatarSlot.clothes: ['armor'],
      AvatarSlot.eyes: ['almond', 'dot', 'phoenix'],
      AvatarSlot.brows: ['thick', 'sharp'],
      AvatarSlot.mouth: ['stern', 'calm'],
      AvatarSlot.nose: ['bridge'],
      AvatarSlot.face: ['square', 'oval'],
      AvatarSlot.front: ['swept', 'back', 'middle'],
      AvatarSlot.rear: ['short', 'high', 'braid'],
      AvatarSlot.background: ['rays', 'halo'],
    },
    hair: [0xFFE0B45C, 0xFF8A5A3A, 0xFF1E2126, 0xFFB4472E],
    eyes: [0xFF3E8FC9, 0xFF6B7280, 0xFF2F6D57],
    outfits: [
      (0xFF1F3A5F, 0xFFD9B25F, 0xFF1F3A5F, 0xFFC7D7F7),
      (0xFF7A2E3A, 0xFFD9B25F, 0xFF7A2E3A, 0xFFF7D3B8),
      (0xFF2B2233, 0xFFA3263B, 0xFF2B2233, 0xFFCFD3DA),
    ],
  ),
  princess(
    '公主',
    ['公主', '王女', '皇女', '女王', '王子', '皇子', '国王', 'princess'],
    {
      AvatarSlot.hat: ['crown'],
      AvatarSlot.eyes: ['big', 'almond'],
      AvatarSlot.mouth: ['smile', 'calm'],
      AvatarSlot.front: ['side', 'middle', 'curl'],
      AvatarSlot.rear: ['wave', 'puff', 'long'],
      AvatarSlot.clothes: ['cloak', 'kimono'],
      AvatarSlot.background: ['halo', 'stars'],
    },
    extras: ['earring', 'blush'],
    hair: [0xFFE0B45C, 0xFF8A5A3A, 0xFFD77A9A, 0xFF1E2126],
    eyes: [0xFF3E8FC9, 0xFF2F6D57, 0xFF4A3222],
    outfits: [
      (0xFFC9778B, 0xFFFFFFFF, 0xFFC8465A, 0xFFF3CDD3),
      (0xFF6A5A9E, 0xFFE9E2F2, 0xFF6A3FA8, 0xFFD9C8E8),
      (0xFF1F3A5F, 0xFFFFFFFF, 0xFF1F3A5F, 0xFFC7D7F7),
    ],
  ),
  maid(
    '女仆',
    ['女仆', '侍女', '女佣', '执事', '管家', 'maid'],
    {
      AvatarSlot.hat: ['maid'],
      AvatarSlot.clothes: ['maid'],
      AvatarSlot.eyes: ['almond', 'big', 'happy'],
      AvatarSlot.mouth: ['smile', 'calm'],
      AvatarSlot.front: ['straight', 'side', 'middle'],
      AvatarSlot.rear: ['bob', 'twin', 'braid', 'long'],
      AvatarSlot.background: ['plain', 'stripes'],
    },
    hair: [0xFF1E2126, 0xFF8A5A3A, 0xFFE9E6EE, 0xFF33406B],
    eyes: [0xFF6A3FA8, 0xFF4A3222, 0xFF3E8FC9],
    outfits: [
      (0xFF2B2233, 0xFFA3263B, 0xFF2B2233, 0xFFF3CDD3),
      (0xFF1F3A5F, 0xFF3B66F5, 0xFF1F3A5F, 0xFFC7D7F7),
    ],
  ),
  wanderer(
    '侠客',
    ['侠客', '侠女', '大侠', '剑客', '刀客', '剑仙', '修士', '江湖'],
    {
      AvatarSlot.clothes: ['hanfu'],
      AvatarSlot.eyes: ['phoenix', 'dot'],
      AvatarSlot.brows: ['sharp', 'thick'],
      AvatarSlot.mouth: ['calm', 'smirk', 'stern'],
      AvatarSlot.nose: ['bridge'],
      AvatarSlot.face: ['sharp', 'oval'],
      AvatarSlot.front: ['side', 'middle', 'swept'],
      AvatarSlot.rear: ['high'],
      AvatarSlot.background: ['hills', 'moon'],
    },
    hair: [0xFF1E2126, 0xFF4A3628],
    eyes: [0xFF4A3222, 0xFF22305C],
    outfits: [
      (0xFF3F6F78, 0xFFE8D9BE, 0xFF3F6F78, 0xFFD3E2C8),
      (0xFF2B2233, 0xFFA3263B, 0xFFA3263B, 0xFFCFD3DA),
      (0xFFF0EEE8, 0xFF8FA9C4, 0xFF1F3A5F, 0xFFBFD9D6),
    ],
  ),
  pirate(
    '海盗',
    ['海盗', '星盗', 'pirate'],
    {
      AvatarSlot.glasses: ['patch'],
      AvatarSlot.eyes: ['dot', 'almond'],
      AvatarSlot.brows: ['thick', 'angry'],
      AvatarSlot.mouth: ['smirk', 'laugh'],
      AvatarSlot.beard: ['stubble', 'goatee', 'none', 'full'],
      AvatarSlot.front: ['curl', 'choppy', 'swept'],
      AvatarSlot.rear: ['wave', 'tail', 'braid'],
      AvatarSlot.clothes: ['cloak', 'shirt'],
      AvatarSlot.background: ['stripes', 'halo'],
    },
    extras: ['earring', 'scar'],
    skin: [0xFFCF9C78, 0xFFE9BF9F, 0xFFA8734F],
    hair: [0xFF4A3628, 0xFF1E2126, 0xFFB4472E],
    eyes: [0xFF4A3222, 0xFF2F6D57],
    outfits: [
      (0xFF7A2E3A, 0xFFE8D9BE, 0xFF2B2233, 0xFFBFD9D6),
      (0xFF1F3A5F, 0xFFD9B25F, 0xFF7A2E3A, 0xFFF1DDA9),
    ],
  ),
  assassin(
    '刺客',
    ['刺客', '杀手', '忍者', '暗杀者', 'assassin'],
    {
      AvatarSlot.hat: ['hood'],
      AvatarSlot.eyes: ['half', 'phoenix', 'almond'],
      AvatarSlot.brows: ['sharp', 'angry'],
      AvatarSlot.mouth: ['stern', 'calm'],
      AvatarSlot.face: ['sharp', 'oval'],
      AvatarSlot.front: ['veil', 'side', 'choppy'],
      AvatarSlot.clothes: ['cloak', 'turtle'],
      AvatarSlot.background: ['plain', 'moon'],
    },
    extras: ['scar'],
    hair: [0xFF1E2126, 0xFFE9E6EE, 0xFF8E97A6],
    eyes: [0xFF6B7280, 0xFFA3263B, 0xFFB07A12],
    outfits: [
      (0xFF2B2233, 0xFF4B5563, 0xFF4B5563, 0xFFCFD3DA),
      (0xFF4B5563, 0xFF2B2233, 0xFF2B2233, 0xFF47557E),
      (0xFFF0EEE8, 0xFFA3263B, 0xFFF0EEE8, 0xFFF7D3B8),
    ],
  ),
  detective(
    '侦探',
    ['侦探', '神探', 'detective'],
    {
      AvatarSlot.clothes: ['suit'],
      AvatarSlot.glasses: ['mono', 'round'],
      AvatarSlot.hat: ['beret', 'none'],
      AvatarSlot.eyes: ['almond', 'half'],
      AvatarSlot.brows: ['sharp', 'thin'],
      AvatarSlot.mouth: ['smirk', 'calm'],
      AvatarSlot.nose: ['bridge'],
      AvatarSlot.front: ['swept', 'side', 'back'],
      AvatarSlot.rear: ['short', 'bob'],
      AvatarSlot.background: ['stripes', 'plain'],
    },
    hair: [0xFF4A3628, 0xFF1E2126, 0xFFE0B45C],
    eyes: [0xFF6B7280, 0xFF4A3222, 0xFF2F6D57],
    outfits: [
      (0xFF8A5A3A, 0xFF7A2E3A, 0xFF8A5A3A, 0xFFF1DDA9),
      (0xFF4B5563, 0xFFC98A2B, 0xFF4B5563, 0xFFCFD3DA),
    ],
  ),
  student(
    '学生',
    ['学生', '高中生', '大学生', '学长', '学姐', '学弟', '学妹', 'student'],
    {
      AvatarSlot.clothes: ['sailor', 'suit', 'shirt'],
      AvatarSlot.eyes: ['big', 'dot', 'almond'],
      AvatarSlot.mouth: ['smile', 'calm', 'laugh'],
      AvatarSlot.front: ['straight', 'choppy', 'side', 'middle'],
      AvatarSlot.rear: ['high', 'short', 'bob', 'long'],
      AvatarSlot.glasses: ['none', 'round', 'none'],
      AvatarSlot.background: ['halo', 'plain', 'rays'],
    },
    hair: [0xFF4A3628, 0xFF1E2126, 0xFF8A5A3A],
    eyes: [0xFF4A3222, 0xFF22305C],
    outfits: [
      (0xFF1F3A5F, 0xFFC8465A, 0xFFC8465A, 0xFFC7D7F7),
      (0xFF7A2E3A, 0xFFF2B705, 0xFF1F3A5F, 0xFFF1DDA9),
      (0xFF4B5563, 0xFFA3263B, 0xFFA3263B, 0xFFD3E2C8),
    ],
  ),
  officer(
    '军官',
    ['军官', '军人', '将军', '元帅', '舰长', '指挥官', '上校', '少校'],
    {
      AvatarSlot.clothes: ['uniform'],
      AvatarSlot.hat: ['officer'],
      AvatarSlot.eyes: ['phoenix', 'half', 'dot'],
      AvatarSlot.brows: ['thick', 'sharp'],
      AvatarSlot.mouth: ['stern', 'calm'],
      AvatarSlot.nose: ['bridge'],
      AvatarSlot.face: ['square', 'sharp'],
      AvatarSlot.front: ['side', 'swept', 'choppy'],
      AvatarSlot.rear: ['short', 'tail', 'bob'],
      AvatarSlot.background: ['plain', 'rays'],
    },
    hair: [0xFF8E97A6, 0xFF1E2126, 0xFFE0B45C],
    eyes: [0xFF6B7280, 0xFF3E8FC9, 0xFFA3263B],
    outfits: [
      (0xFF1F3A5F, 0xFFD9B25F, 0xFF1F3A5F, 0xFFCFD3DA),
      (0xFF2B2233, 0xFFA3263B, 0xFF2B2233, 0xFFF3CDD3),
      (0xFF4B5A45, 0xFFD9B25F, 0xFF3C4938, 0xFFD3E2C8),
    ],
  ),
  cyber(
    '赛博黑客',
    ['赛博', '黑客', '骇客', '仿生人', '改造人', 'hacker', 'cyborg'],
    {
      AvatarSlot.clothes: ['space', 'hoodie'],
      AvatarSlot.hat: ['phones'],
      AvatarSlot.glasses: ['none', 'shades', 'mask'],
      AvatarSlot.eyes: ['half', 'almond'],
      AvatarSlot.brows: ['sharp'],
      AvatarSlot.mouth: ['smirk', 'stern'],
      AvatarSlot.front: ['veil', 'spiky', 'straight'],
      AvatarSlot.rear: ['bob', 'short', 'flip'],
      AvatarSlot.background: ['stripes', 'rays'],
    },
    streak: [0xFF4CA9D9, 0xFFD77A9A, 0xFFF2B705],
    hair: [0xFF1E2126, 0xFF33406B, 0xFFE9E6EE],
    eyes: [0xFF3E8FC9, 0xFF6A3FA8, 0xFFA3263B],
    outfits: [
      (0xFF2B2233, 0xFF63D8D2, 0xFF4B5563, 0xFF47557E),
      (0xFF1F3A5F, 0xFFF2B705, 0xFFC8465A, 0xFF5B4A6E),
    ],
  );

  final String label;

  /// Words in a character's profile that mean this kind.
  final List<String> words;

  /// What makes the character; everything else stays plain.
  final Map<AvatarSlot, List<String>> parts;
  final List<String> extras;
  final List<int> skin;
  final List<int> hair;
  final List<int> eyes;

  /// Colours of strands; empty for hair of one colour.
  final List<int> streak;

  /// Colours of coat, trim, hat and background.
  final List<(int, int, int, int)> outfits;

  const AvatarTemplate(
    this.label,
    this.words,
    this.parts, {
    this.extras = const [],
    this.skin = const [0xFFF6D9C6, 0xFFFBE6D8, 0xFFE9BF9F, 0xFFA8734F],
    required this.hair,
    required this.eyes,
    this.streak = const [],
    required this.outfits,
  });

  /// The kinds a profile speaks of, the most certain ones first. What somebody
  /// is ([traits]: species, role, tags) counts more than what is told about
  /// them ([story]), where the word may be about someone else.
  static List<AvatarTemplate> matching({
    Iterable<String> traits = const [],
    Iterable<String> story = const [],
  }) => {..._find(traits), ..._find(story)}.toList();

  static List<AvatarTemplate> _find(Iterable<String> texts) => [
    // A line break keeps words from forming across two entries.
    for (final match in _pattern.allMatches(texts.join('\n').toLowerCase()))
      if (!_isAboutOthers(match)) _byWord[match[0]!]!,
  ];

  /// "吸血鬼猎人" hunts them, and "讨厌吸血鬼" is not one either.
  static bool _isAboutOthers(Match match) =>
      _notBefore.hasMatch(match.input.substring(0, match.start)) ||
      _notAfter.hasMatch(match.input.substring(match.end));

  static final _notBefore = RegExp(
    r'(不是|并非|不像|讨厌|厌恶|憎恨|痛恨|仇恨|害怕|猎杀|追杀|对抗)[的了着过]?$',
  );
  static final _notAfter = RegExp(
    r'^[的]?(猎人|猎手|杀手|克星|敌人|天敌|仇敌)|^ (hunter|slayer)',
  );

  static final _byWord = {
    for (final template in values)
      for (final word in template.words) word: template,
  };

  /// Longer words first: "堕天使" is not "天使". Latin words must stand alone.
  static final _pattern = RegExp(
    (_byWord.keys.toList()..sort((a, b) => b.length.compareTo(a.length)))
        .map((w) => RegExp(r'^[a-z]+$').hasMatch(w) ? '\\b$w\\b' : w)
        .join('|'),
  );

  String labelFor(AvatarGender? gender) => switch ((this, gender)) {
    (catGirl, AvatarGender.male) => '猫耳少年',
    (bunnyGirl, AvatarGender.male) => '兔耳少年',
    (dogBoy, AvatarGender.female) => '犬耳娘',
    (witch, AvatarGender.male) => '巫师',
    (princess, AvatarGender.male) => '王子',
    (maid, AvatarGender.male) => '执事',
    (wanderer, AvatarGender.female) => '女侠',
    _ => label,
  };

  /// The look shown at first, or a variation when [random] is given.
  AvatarLook look({Random? random, AvatarGender? gender}) {
    final parts = this == maid && gender == AvatarGender.male
        ? {
            ...this.parts,
            AvatarSlot.clothes: const ['suit'],
            AvatarSlot.hat: const ['none'],
          }
        : this.parts;
    T one<T>(List<T> list) =>
        random == null ? list.first : list[random.nextInt(list.length)];
    final isPrince = this == princess && gender == AvatarGender.male;
    // The pink dress is the princess's own.
    final outfit = one(isPrince ? outfits.reversed.take(2).toList() : outfits);
    return AvatarLook(
      parts: {
        AvatarSlot.eyes: 'big',
        AvatarSlot.nose: 'dot',
        for (final MapEntry(:key, :value) in parts.entries)
          key: one(gender?.suitable(key, value) ?? value),
        // Characters that leave the hair open.
        if (gender != null && !parts.containsKey(AvatarSlot.rear))
          AvatarSlot.rear: one(gender.suitable(AvatarSlot.rear, const [])),
      },
      extras: isPrince ? const [] : extras,
      streak: streak.isNotEmpty,
      colors: {
        AvatarTint.skin: Color(one(skin)),
        AvatarTint.hair: Color(one(hair)),
        if (streak.isNotEmpty) AvatarTint.streak: Color(one(streak)),
        AvatarTint.eye: Color(one(eyes)),
        AvatarTint.coat: Color(outfit.$1),
        AvatarTint.trim: Color(outfit.$2),
        AvatarTint.hat: Color(outfit.$3),
        AvatarTint.background: Color(outfit.$4),
      },
    );
  }
}
