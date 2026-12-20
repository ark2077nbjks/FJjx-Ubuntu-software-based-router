// FlClash 风格：深色 Material 3 + 冷蓝主色 + 左侧导航 + 圆角卡片。
import 'package:material_ui/material_ui.dart';

class GrColors {
  static const bg = Color(0xFF0E1116);
  static const sidebar = Color(0xFF11151C);
  static const surface = Color(0xFF161B24);
  static const card = Color(0xFF1A202B);
  static const cardHi = Color(0xFF222A38);
  static const border = Color(0xFF2A3343);
  static const primary = Color(0xFF5B9DFF);
  static const text = Color(0xFFE8ECF3);
  static const subtext = Color(0xFF9BA5B7);
  static const faint = Color(0xFF6C7789);
  static const ok = Color(0xFF3FB950);
  static const warn = Color(0xFFD29922);
  static const fail = Color(0xFFF85149);
  static const info = Color(0xFF58A6FF);
}

const List<String> grFontFallback = <String>[
  'Microsoft YaHei UI',
  'Microsoft YaHei',
  'PingFang SC',
  'Segoe UI',
];

ThemeData buildGrTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: GrColors.primary,
    brightness: Brightness.dark,
    primary: GrColors.primary,
    onPrimary: Colors.white,
    secondary: GrColors.primary,
    onSecondary: Colors.white,
    surface: GrColors.surface,
    onSurface: GrColors.text,
    onSurfaceVariant: GrColors.subtext,
    outline: GrColors.border,
    outlineVariant: GrColors.border,
    error: GrColors.fail,
    onError: Colors.white,
    primaryContainer: const Color(0xFF1D3557),
    onPrimaryContainer: const Color(0xFFD6E5FF),
    surfaceContainerLowest: GrColors.bg,
    surfaceContainerLow: GrColors.surface,
    surfaceContainer: GrColors.card,
    surfaceContainerHigh: GrColors.cardHi,
    surfaceContainerHighest: GrColors.cardHi,
  );

  const textTheme = TextTheme(
    headlineSmall: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: GrColors.text, height: 1.25),
    titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: GrColors.text, height: 1.3),
    titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: GrColors.text, height: 1.35),
    titleSmall: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: GrColors.text, height: 1.35),
    bodyLarge: TextStyle(fontSize: 14, color: GrColors.text, height: 1.55),
    bodyMedium: TextStyle(fontSize: 13, color: GrColors.text, height: 1.55),
    bodySmall: TextStyle(fontSize: 12, color: GrColors.subtext, height: 1.5),
    labelLarge: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: GrColors.text),
    labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: GrColors.subtext),
    labelSmall: TextStyle(fontSize: 11, color: GrColors.subtext),
  );

  final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: GrColors.bg,
    canvasColor: GrColors.surface,
    dividerColor: GrColors.border,
    fontFamily: 'Microsoft YaHei UI',
    fontFamilyFallback: grFontFallback,
    textTheme: textTheme,
    iconTheme: const IconThemeData(color: GrColors.subtext, size: 20),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: GrColors.surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      hintStyle: const TextStyle(color: GrColors.faint, fontSize: 13),
      labelStyle: const TextStyle(color: GrColors.subtext, fontSize: 13),
      floatingLabelStyle: const TextStyle(color: GrColors.primary, fontSize: 13),
      helperStyle: const TextStyle(color: GrColors.faint, fontSize: 11.5),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: GrColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: GrColors.primary, width: 1.4),
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: GrColors.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: GrColors.primary,
        foregroundColor: Colors.white,
        disabledBackgroundColor: GrColors.cardHi,
        disabledForegroundColor: GrColors.faint,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        minimumSize: const Size(0, 38),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        shape: rounded,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: GrColors.text,
        disabledForegroundColor: GrColors.faint,
        side: const BorderSide(color: GrColors.border),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        minimumSize: const Size(0, 38),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
        shape: rounded,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: GrColors.primary,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
        shape: rounded,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: GrColors.subtext),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? Colors.white : GrColors.subtext,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? GrColors.primary : GrColors.cardHi,
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    dividerTheme: const DividerThemeData(color: GrColors.border, thickness: 1, space: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: GrColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: GrColors.border),
      ),
      titleTextStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: GrColors.text),
      contentTextStyle: const TextStyle(fontSize: 13, color: GrColors.subtext, height: 1.55),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: GrColors.cardHi,
      contentTextStyle: const TextStyle(color: GrColors.text, fontSize: 13, height: 1.4),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: GrColors.border),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: GrColors.cardHi,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: GrColors.border),
      ),
      textStyle: const TextStyle(color: GrColors.text, fontSize: 12),
      waitDuration: const Duration(milliseconds: 400),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.all(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStateProperty.all(const Color(0xFF3A4558)),
    ),
  );
}
