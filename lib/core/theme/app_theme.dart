import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../design/app_ui.dart';
import '../design/design_tokens.dart';

class AppFonts {
  static const List<String> fontFallback = [
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'PingFang SC',
    'Hiragino Sans GB',
    'Noto Sans SC',
    'Segoe UI',
    'sans-serif',
  ];

  static String? get primaryFont {
    if (kIsWeb) return null;
    switch (defaultTargetPlatform) {
      case TargetPlatform.windows:
        return 'Microsoft YaHei UI';
      case TargetPlatform.macOS:
      case TargetPlatform.iOS:
        return 'PingFang SC';
      case TargetPlatform.android:
        return 'Noto Sans SC';
      default:
        return null;
    }
  }

  static TextStyle textStyle({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? height,
    FontStyle? fontStyle,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: primaryFont,
      fontFamilyFallback: fontFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      fontStyle: fontStyle,
      letterSpacing: letterSpacing,
    );
  }
}

class AppTheme {
  static ThemeData lightTheme() => _buildTheme(brightness: Brightness.light);

  static ThemeData darkTheme() => _buildTheme(brightness: Brightness.dark);

  static ThemeData _buildTheme({required Brightness brightness}) {
    final isDark = brightness == Brightness.dark;
    final bg = AppColors.bg(isDark);
    final surface = AppColors.surface(isDark);
    final surfaceHover = AppColors.surfaceHover(isDark);
    final surfaceElevated = AppColors.surfaceElevated(isDark);
    final sidebar = AppColors.sidebar(isDark);
    final border = AppColors.border(isDark);
    final borderStrong = AppColors.borderStrong(isDark);
    final textPrimary = AppColors.textPrimary(isDark);
    final textSecondary = AppColors.textSecondary(isDark);
    final textMuted = AppColors.textMuted(isDark);
    final accent = AppColors.accent(isDark);
    final accentTint = AppColors.accentTint(isDark);
    final onPrimary = isDark ? const Color(0xFF0B1020) : Colors.white;

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: onPrimary,
      primaryContainer: accentTint,
      onPrimaryContainer: isDark ? textPrimary : AppColors.brandHover,
      secondary: textSecondary,
      onSecondary: isDark ? AppColors.darkBg : Colors.white,
      secondaryContainer: surfaceHover,
      onSecondaryContainer: textPrimary,
      tertiary: AppColors.info,
      onTertiary: Colors.white,
      error: AppColors.danger,
      onError: Colors.white,
      surface: surface,
      onSurface: textPrimary,
      surfaceContainerLowest: bg,
      surfaceContainerLow: sidebar,
      surfaceContainer: surface,
      surfaceContainerHigh: surfaceHover,
      surfaceContainerHighest: surfaceElevated,
      onSurfaceVariant: textSecondary,
      outline: borderStrong,
      outlineVariant: border,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: isDark ? AppColors.lightSurface : AppColors.darkSurface,
      onInverseSurface: isDark
          ? AppColors.lightTextPrimary
          : AppColors.darkTextPrimary,
      inversePrimary: isDark ? AppColors.brand : AppColors.brandDark,
      surfaceTint: Colors.transparent,
    );

    final textTheme = TextTheme(
      titleLarge: AppFonts.textStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: textPrimary,
        letterSpacing: -0.2,
      ),
      titleMedium: AppFonts.textStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: textPrimary,
        letterSpacing: -0.1,
      ),
      titleSmall: AppFonts.textStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: textPrimary,
      ),
      bodyLarge: AppFonts.textStyle(
        fontSize: 14.5,
        height: 1.5,
        color: textPrimary,
      ),
      bodyMedium: AppFonts.textStyle(
        fontSize: 13.5,
        height: 1.45,
        color: textPrimary,
      ),
      bodySmall: AppFonts.textStyle(
        fontSize: 12.5,
        height: 1.4,
        color: textSecondary,
      ),
      labelLarge: AppFonts.textStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: textPrimary,
      ),
      labelMedium: AppFonts.textStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: textSecondary,
      ),
      labelSmall: AppFonts.textStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: textMuted,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: bg,
      canvasColor: surface,
      dividerColor: border,
      hoverColor: accent.withValues(alpha: isDark ? 0.08 : 0.05),
      highlightColor: accent.withValues(alpha: isDark ? 0.12 : 0.08),
      splashColor: accent.withValues(alpha: 0.08),
      splashFactory: InkRipple.splashFactory,
      fontFamily: AppFonts.primaryFont,
      fontFamilyFallback: AppFonts.fontFallback,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      appBarTheme: AppBarTheme(
        toolbarHeight: 52,
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundColor: surface,
        foregroundColor: textPrimary,
        iconTheme: IconThemeData(color: textSecondary, size: 19),
        shape: Border(bottom: BorderSide(color: border)),
        titleTextStyle: AppFonts.textStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        color: surface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.radiusMd,
          side: BorderSide(color: border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor: accent,
          foregroundColor: onPrimary,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          textStyle: AppFonts.textStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          elevation: 0,
          foregroundColor: textPrimary,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          side: BorderSide(color: borderStrong),
          textStyle: AppFonts.textStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          textStyle: AppFonts.textStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusSm),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: surfaceElevated,
          foregroundColor: textPrimary,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          side: BorderSide(color: borderStrong),
          shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusMd),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: textSecondary,
          visualDensity: VisualDensity.compact,
          shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusSm),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: bg,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        hintStyle: AppFonts.textStyle(fontSize: 13, color: textMuted),
        labelStyle: AppFonts.textStyle(fontSize: 13, color: textSecondary),
        border: OutlineInputBorder(
          borderRadius: AppRadius.radiusMd,
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.radiusMd,
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.radiusMd,
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.radiusMd,
          borderSide: const BorderSide(color: AppColors.danger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.radiusMd,
          borderSide: const BorderSide(color: AppColors.danger, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surfaceHover,
        selectedColor: accentTint,
        disabledColor: sidebar,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        pressElevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        labelStyle: AppFonts.textStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: textPrimary,
        ),
        secondaryLabelStyle: AppFonts.textStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: accent,
        ),
        checkmarkColor: accent,
        side: WidgetStateBorderSide.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return BorderSide(color: accent.withValues(alpha: 0.6));
          }
          return BorderSide(color: border);
        }),
        shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusSm),
      ),
      dialogTheme: DialogThemeData(
        elevation: 8,
        surfaceTintColor: Colors.transparent,
        backgroundColor: surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.radiusLg,
          side: BorderSide(color: borderStrong),
        ),
        titleTextStyle: AppFonts.textStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        elevation: 6,
        surfaceTintColor: Colors.transparent,
        color: surfaceElevated,
        textStyle: AppFonts.textStyle(fontSize: 13, color: textPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.radiusMd,
          side: BorderSide(color: borderStrong),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        surfaceTintColor: Colors.transparent,
        backgroundColor: surfaceElevated,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.lg),
          ),
        ),
      ),
      drawerTheme: DrawerThemeData(
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundColor: sidebar,
        shape: Border(right: BorderSide(color: border)),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 350),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        textStyle: AppFonts.textStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          color: isDark ? AppColors.lightTextPrimary : Colors.white,
        ),
        decoration: BoxDecoration(
          color: isDark
              ? AppColors.darkTextPrimary
              : AppColors.lightTextPrimary,
          borderRadius: AppRadius.radiusSm,
          border: Border.all(
            color: isDark ? AppColors.lightBorder : AppColors.darkBorderStrong,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 4,
        backgroundColor: surfaceElevated,
        contentTextStyle: AppFonts.textStyle(fontSize: 13, color: textPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.radiusMd,
          side: BorderSide(color: borderStrong),
        ),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: textSecondary,
        collapsedIconColor: textMuted,
        textColor: textPrimary,
        collapsedTextColor: textPrimary,
      ),
      tabBarTheme: TabBarThemeData(
        indicatorColor: accent,
        labelColor: accent,
        unselectedLabelColor: textSecondary,
        dividerColor: border,
        labelStyle: AppFonts.textStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: AppFonts.textStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
      ),
      listTileTheme: ListTileThemeData(
        dense: true,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusSm),
        iconColor: textSecondary,
        textColor: textPrimary,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return onPrimary;
          return textMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return accent;
          return border;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return accent;
          return borderStrong;
        }),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: AppRadius.radiusXs),
        side: BorderSide(color: borderStrong, width: 1.4),
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return accent;
          return Colors.transparent;
        }),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(borderStrong.withValues(alpha: 0.7)),
        thickness: const WidgetStatePropertyAll(6.0),
        radius: const Radius.circular(AppRadius.full),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      extensions: [isDark ? AppUiColors.dark : AppUiColors.light],
    );
  }
}
