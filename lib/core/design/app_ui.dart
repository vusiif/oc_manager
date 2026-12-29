import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Color tokens for the 3.0 UI redesign, stored as a [ThemeExtension].
///
/// Pages built for 3.0 must read colors from `context.uiColors` instead of
/// hardcoding hex values. Existing [AppColors] tokens remain untouched so the
/// relation editor and unmigrated screens stay unchanged.
class AppUiColors extends ThemeExtension<AppUiColors> {
  final Color bg;
  final Color card;
  final Color fill;
  final Color ink;
  final Color mute;
  final Color line;
  final Color edge;
  final Color pri;
  final Color on;
  final Color link;
  final Color bad;
  final Color warn;
  final Color warnInk;
  final Color shade;

  const AppUiColors({
    required this.bg,
    required this.card,
    required this.fill,
    required this.ink,
    required this.mute,
    required this.line,
    required this.edge,
    required this.pri,
    required this.on,
    required this.link,
    required this.bad,
    required this.warn,
    required this.warnInk,
    required this.shade,
  });

  static const AppUiColors light = AppUiColors(
    bg: Color(0xFFFFFFFF),
    card: Color(0xFFFFFFFF),
    fill: Color(0xFFF0F2F5),
    ink: Color(0xFF111318),
    mute: Color(0xFF525866),
    line: Color(0xFFE4E6EB),
    edge: Color(0xFF8E97AA),
    pri: Color(0xFF3B66F5),
    on: Color(0xFFFFFFFF),
    link: Color(0xFF2D54D8),
    bad: Color(0xFFB42318),
    warn: Color(0xFFFFF3D6),
    warnInk: Color(0xFF5C4300),
    shade: Color(0x73111318), // #111318 45%
  );

  static const AppUiColors dark = AppUiColors(
    bg: Color(0xFF14161B),
    card: Color(0xFF1B1E25),
    fill: Color(0xFF20242C),
    ink: Color(0xFFECEEF2),
    mute: Color(0xFFA9B0BE),
    line: Color(0xFF2F343F),
    edge: Color(0xFF6F788B),
    pri: Color(0xFF7E99FF),
    on: Color(0xFF0B1020),
    link: Color(0xFFA6B8FF),
    bad: Color(0xFFFF9A8F),
    warn: Color(0xFF3A2F12),
    warnInk: Color(0xFFFFE2A0),
    shade: Color(0x99000000), // #000000 60%
  );

  @override
  AppUiColors copyWith({
    Color? bg,
    Color? card,
    Color? fill,
    Color? ink,
    Color? mute,
    Color? line,
    Color? edge,
    Color? pri,
    Color? on,
    Color? link,
    Color? bad,
    Color? warn,
    Color? warnInk,
    Color? shade,
  }) {
    return AppUiColors(
      bg: bg ?? this.bg,
      card: card ?? this.card,
      fill: fill ?? this.fill,
      ink: ink ?? this.ink,
      mute: mute ?? this.mute,
      line: line ?? this.line,
      edge: edge ?? this.edge,
      pri: pri ?? this.pri,
      on: on ?? this.on,
      link: link ?? this.link,
      bad: bad ?? this.bad,
      warn: warn ?? this.warn,
      warnInk: warnInk ?? this.warnInk,
      shade: shade ?? this.shade,
    );
  }

  @override
  AppUiColors lerp(ThemeExtension<AppUiColors>? other, double t) {
    if (other is! AppUiColors) return this;
    return AppUiColors(
      bg: Color.lerp(bg, other.bg, t)!,
      card: Color.lerp(card, other.card, t)!,
      fill: Color.lerp(fill, other.fill, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      mute: Color.lerp(mute, other.mute, t)!,
      line: Color.lerp(line, other.line, t)!,
      edge: Color.lerp(edge, other.edge, t)!,
      pri: Color.lerp(pri, other.pri, t)!,
      on: Color.lerp(on, other.on, t)!,
      link: Color.lerp(link, other.link, t)!,
      bad: Color.lerp(bad, other.bad, t)!,
      warn: Color.lerp(warn, other.warn, t)!,
      warnInk: Color.lerp(warnInk, other.warnInk, t)!,
      shade: Color.lerp(shade, other.shade, t)!,
    );
  }
}

/// Permitted spacing scale for the 3.0 UI: 4, 8, 14, 16, 22, 32.
abstract final class AppUiSpace {
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s14 = 14;
  static const double s16 = 16;
  static const double s22 = 22;
  static const double s32 = 32;
}

/// Corner radii for the 3.0 UI components.
abstract final class AppUiRadius {
  static const double input = 10;
  static const double iconButton = 10;
  static const double button = 12;
  static const double tag = 12;
  static const double toast = 12;
  static const double note = 12;
  static const double card = 14;
  static const double menu = 14;
  static const double worldCard = 16;
  static const double dialog = 18;
  static const double sheetTop = 20;
  static const double chip = 22;
  static const double fab = 27;

  static const BorderRadius brInput = BorderRadius.all(Radius.circular(input));
  static const BorderRadius brIconButton = BorderRadius.all(
    Radius.circular(iconButton),
  );
  static const BorderRadius brButton = BorderRadius.all(
    Radius.circular(button),
  );
  static const BorderRadius brTag = BorderRadius.all(Radius.circular(tag));
  static const BorderRadius brToast = BorderRadius.all(Radius.circular(toast));
  static const BorderRadius brNote = BorderRadius.all(Radius.circular(note));
  static const BorderRadius brCard = BorderRadius.all(Radius.circular(card));
  static const BorderRadius brMenu = BorderRadius.all(Radius.circular(menu));
  static const BorderRadius brWorldCard = BorderRadius.all(
    Radius.circular(worldCard),
  );
  static const BorderRadius brDialog = BorderRadius.all(
    Radius.circular(dialog),
  );
  static const BorderRadius brChip = BorderRadius.all(Radius.circular(chip));
  static const BorderRadius brFab = BorderRadius.all(Radius.circular(fab));
}

/// Component dimensions and layout constants for the 3.0 UI.
abstract final class AppUiSize {
  static const double wideBreakpoint = 760;
  static const double minTap = 44;
  static const double fieldMinHeight = 46;
  static const double fabHeight = 54;
  static const double bottomNavHeight = 54;
  static const double headerMinHeight = 64;
  static const double dialogHeaderMinHeight = 58;
  static const double sidebarWidth = 216;
  static const double pagePadWide = 32;
  static const double pagePadNarrow = 18;
  static const double dialogWidth = 560;
  static const double dialogWidthLarge = 860;
  static const double dialogEdgeMargin = 24;
  static const double menuMinWidth = 200;
  static const double menuMaxWidth = 320;
  static const double worldCoverHeight = 150;
  static const double cardMinWidth = 176;
  static const double cardAspectRatio = 4 / 5;
  static const double icon = 24;
  static const double iconStroke = 1.8;
  static const double tagDot = 9;
  static const double focusRingWidth = 2;
  static const double focusRingOffset = 2;
  static const Duration skeletonDelay = Duration(milliseconds: 300);
}

/// Typography scale for the 3.0 UI. Uses [AppFonts] and scales with system
/// text scaling automatically.
abstract final class AppUiType {
  static TextStyle heroName(AppUiColors c) => AppFonts.textStyle(
    fontSize: 35,
    fontWeight: FontWeight.w700,
    height: 1.15,
    color: c.ink,
  );

  static TextStyle pageTitle(AppUiColors c) => AppFonts.textStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
    height: 1.3,
    color: c.ink,
  );

  static TextStyle dialogTitle(AppUiColors c) => AppFonts.textStyle(
    fontSize: 19,
    fontWeight: FontWeight.w700,
    height: 1.4,
    color: c.ink,
  );

  static TextStyle sectionTitle(AppUiColors c) => AppFonts.textStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    height: 1.4,
    color: c.ink,
  );

  static TextStyle prose(AppUiColors c) => AppFonts.textStyle(
    fontSize: 17,
    fontWeight: FontWeight.w400,
    height: 1.9,
    color: c.ink,
  );

  static TextStyle body(AppUiColors c, {Color? color, FontWeight? weight}) =>
      AppFonts.textStyle(
        fontSize: 15,
        fontWeight: weight ?? FontWeight.w400,
        height: 1.6,
        color: color ?? c.ink,
      );

  static TextStyle action(AppUiColors c, {Color? color}) => AppFonts.textStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.6,
    color: color ?? c.ink,
  );

  static TextStyle caption(AppUiColors c, {Color? color}) => AppFonts.textStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.6,
    color: color ?? c.mute,
  );
}

extension AppUiContext on BuildContext {
  AppUiColors get uiColors {
    final ext = Theme.of(this).extension<AppUiColors>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? AppUiColors.dark
        : AppUiColors.light;
  }

  bool get isUiWide =>
      MediaQuery.sizeOf(this).width >= AppUiSize.wideBreakpoint;

  double get uiPagePad =>
      isUiWide ? AppUiSize.pagePadWide : AppUiSize.pagePadNarrow;

  bool get uiReduceMotion => MediaQuery.disableAnimationsOf(this);
}
