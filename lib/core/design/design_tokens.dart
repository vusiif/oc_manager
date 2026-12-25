import 'package:material_ui/material_ui.dart';

/// OC Manager 2.0 统一设计系统 Tokens（Modern Studio Workbench 规范）
class AppSpacing {
  static const double xxs = 2.0;
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 16.0;
  static const double lg = 24.0;
  static const double xl = 32.0;
  static const double xxl = 48.0;
}

class AppRadius {
  static const double xs = 4.0;
  static const double sm = 6.0;
  static const double md = 8.0;
  static const double lg = 12.0;
  static const double xl = 16.0;
  static const double full = 999.0;

  static BorderRadius get radiusXs => BorderRadius.circular(xs);
  static BorderRadius get radiusSm => BorderRadius.circular(sm);
  static BorderRadius get radiusMd => BorderRadius.circular(md);
  static BorderRadius get radiusLg => BorderRadius.circular(lg);
  static BorderRadius get radiusXl => BorderRadius.circular(xl);
  static BorderRadius get radiusFull => BorderRadius.circular(full);
}

class AppColors {
  // 品牌主色：Studio Cobalt（高辨识度创作工作台蓝，替代默认 M3 灰紫）
  static const Color brand = Color(0xFF3B66F5);
  static const Color brandHover = Color(0xFF2D54D8);
  static const Color brandLight = Color(0xFFEEF3FF);
  static const Color brandDark = Color(0xFF5B82FF);
  static const Color brandDarkTint = Color(0xFF1A2542);

  // 状态色
  static const Color success = Color(0xFF10B981);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFEF4444);
  static const Color info = Color(0xFF3B82F6);

  // 性别语义色
  static const Color genderMale = Color(0xFF3B82F6);
  static const Color genderFemale = Color(0xFFEC4899);
  static const Color genderOther = Color(0xFF8B5CF6);

  // 浅色主题：Warm Studio Paper（高对比暖白纸面与冷灰发丝边框）
  static const Color lightBg = Color(0xFFF6F7F9);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceHover = Color(0xFFF8F9FB);
  static const Color lightSurfaceElevated = Color(0xFFFFFFFF);
  static const Color lightSidebar = Color(0xFFF0F2F5);
  static const Color lightBorder = Color(0xFFE4E6EB);
  static const Color lightBorderStrong = Color(0xFFD0D4DC);
  static const Color lightTextPrimary = Color(0xFF111318);
  static const Color lightTextSecondary = Color(0xFF525866);
  static const Color lightTextMuted = Color(0xFF5F6675);

  // 深色主题：Obsidian Graphite（中性纯粹石墨暗色，无紫/蓝偏色）
  static const Color darkBg = Color(0xFF0D0F12);
  static const Color darkSurface = Color(0xFF161920);
  static const Color darkSurfaceHover = Color(0xFF1D212B);
  static const Color darkSurfaceElevated = Color(0xFF1E222C);
  static const Color darkSidebar = Color(0xFF111318);
  static const Color darkBorder = Color(0xFF262A34);
  static const Color darkBorderStrong = Color(0xFF363C4A);
  static const Color darkTextPrimary = Color(0xFFF2F4F8);
  static const Color darkTextSecondary = Color(0xFFA0A7B5);
  static const Color darkTextMuted = Color(0xFF8E97AA);

  static Color bg(bool isDark) => isDark ? darkBg : lightBg;
  static Color surface(bool isDark) => isDark ? darkSurface : lightSurface;
  static Color surfaceHover(bool isDark) =>
      isDark ? darkSurfaceHover : lightSurfaceHover;
  static Color surfaceElevated(bool isDark) =>
      isDark ? darkSurfaceElevated : lightSurfaceElevated;
  static Color sidebar(bool isDark) => isDark ? darkSidebar : lightSidebar;
  static Color border(bool isDark) => isDark ? darkBorder : lightBorder;
  static Color borderStrong(bool isDark) =>
      isDark ? darkBorderStrong : lightBorderStrong;
  static Color textPrimary(bool isDark) =>
      isDark ? darkTextPrimary : lightTextPrimary;
  static Color textSecondary(bool isDark) =>
      isDark ? darkTextSecondary : lightTextSecondary;
  static Color textMuted(bool isDark) =>
      isDark ? darkTextMuted : lightTextMuted;
  static Color accent(bool isDark) => isDark ? brandDark : brand;
  static Color accentTint(bool isDark) => isDark ? brandDarkTint : brandLight;
}
