// 主题：6 套内置主题的显式调色板 + ThemeExtension 令牌；不再用 ColorStyle.vivid/seed 自动派生。
// 兼容旧调用：buildGrTheme(Brightness) 默认深海蓝。
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/appearance.dart';
import 'theme_presets.dart';

// 让 UI 层 / 测试从 theme.dart 也能拿到外观枚举与令牌。
export '../core/appearance.dart';
export 'theme_presets.dart';
export 'theme_tokens.dart';

/// FlClash 默认主色（保留常量，兼容旧测试/引用）。
const Color kGrSeed = Color(0xFF007AFF);

/// 深色无障碍主色对（深海蓝主题沿用）。
const Color kGrPrimaryDark = Color(0xFF5A9BFF);
const Color kGrOnPrimaryDark = Color(0xFF0A1F3D);

/// 浅色无障碍主色对：深蓝主色 + 白字。
const Color kGrPrimaryLight = Color(0xFF0062CC);
const Color kGrOnPrimaryLight = Color(0xFFFFFFFF);

Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

double _lin(int c) {
  final v = c / 255.0;
  return v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

double _lum(Color c) =>
    0.2126 * _lin((c.r * 255).round()) +
    0.7152 * _lin((c.g * 255).round()) +
    0.0722 * _lin((c.b * 255).round());

double _contrast(Color a, Color b) {
  final la = _lum(a), lb = _lum(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

Color _bestOn(Color bg) => _contrast(const Color(0xFFFFFFFF), bg) >= _contrast(const Color(0xFF0A1F3D), bg)
    ? const Color(0xFFFFFFFF)
    : const Color(0xFF0A1F3D);

/// 按显式调色板构造完整 ColorScheme；不调用 ColorScheme.fromSeed。
ColorScheme grColorSchemeFromPalette(GrPalette p) {
  final dark = p.brightness == Brightness.dark;
  final secondary = _mix(p.primary, p.textSecondary, 0.55);
  final secondaryContainer = _mix(p.primaryContainer, p.card, 0.55);
  final tertiary = _mix(p.primary, p.outline, 0.45);
  final tertiaryContainer = _mix(p.primaryContainer, p.card, 0.70);
  final primaryFixedDim = _mix(p.primaryContainer, p.primary, 0.20);
  final secondaryFixedDim = _mix(secondaryContainer, secondary, 0.20);
  final tertiaryFixedDim = _mix(tertiaryContainer, tertiary, 0.20);
  final surfaceDim = dark ? _mix(p.page, const Color(0xFF000000), 0.35) : _mix(p.page, p.textPrimary, 0.06);
  final surfaceBright = dark ? _mix(p.card, const Color(0xFFFFFFFF), 0.06) : p.card;
  final surfaceContainerLowest = dark ? _mix(p.page, const Color(0xFF000000), 0.35) : p.card;
  final surfaceContainerLow = _mix(p.page, p.card, 0.5);
  final surfaceContainer = dark ? p.card : p.page;
  final surfaceContainerHigh = p.block;
  final surfaceContainerHighest = p.inset;

  return ColorScheme(
    brightness: p.brightness,
    primary: p.primary,
    onPrimary: p.onPrimary,
    primaryContainer: p.primaryContainer,
    onPrimaryContainer: p.onPrimaryContainer,
    primaryFixed: p.primaryContainer,
    primaryFixedDim: primaryFixedDim,
    onPrimaryFixed: p.textPrimary,
    onPrimaryFixedVariant: p.textSecondary,
    secondary: secondary,
    onSecondary: _bestOn(secondary),
    secondaryContainer: secondaryContainer,
    onSecondaryContainer: p.textPrimary,
    secondaryFixed: secondaryContainer,
    secondaryFixedDim: secondaryFixedDim,
    onSecondaryFixed: p.textPrimary,
    onSecondaryFixedVariant: p.textSecondary,
    tertiary: tertiary,
    onTertiary: _bestOn(tertiary),
    tertiaryContainer: tertiaryContainer,
    onTertiaryContainer: p.textPrimary,
    tertiaryFixed: tertiaryContainer,
    tertiaryFixedDim: tertiaryFixedDim,
    onTertiaryFixed: p.textPrimary,
    onTertiaryFixedVariant: p.textSecondary,
    error: p.fail,
    onError: _bestOn(p.fail),
    errorContainer: p.failContainer,
    onErrorContainer: p.onFailContainer,
    surface: p.page,
    onSurface: p.textPrimary,
    surfaceDim: surfaceDim,
    surfaceBright: surfaceBright,
    surfaceContainerLowest: surfaceContainerLowest,
    surfaceContainerLow: surfaceContainerLow,
    surfaceContainer: surfaceContainer,
    surfaceContainerHigh: surfaceContainerHigh,
    surfaceContainerHighest: surfaceContainerHighest,
    onSurfaceVariant: p.textSecondary,
    outline: p.outline,
    outlineVariant: p.border,
    shadow: const Color(0xFF000000),
    scrim: const Color(0xFF000000),
    inverseSurface: p.textPrimary,
    onInverseSurface: p.card,
    inversePrimary: p.primaryContainer,
    surfaceTint: p.primary,
  );
}

ThemeData buildGrTheme(
  Brightness brightness, {
  GrThemePreset preset = GrThemePreset.deepSea,
}) {
  final palette = grPaletteFor(preset, brightness);
  final scheme = grColorSchemeFromPalette(palette);
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.page,
    fontFamily: 'Segoe UI',
    fontFamilyFallback: const [
      'Microsoft YaHei UI',
      'Microsoft YaHei',
      'PingFang SC',
      'Noto Sans CJK SC',
      'sans-serif',
    ],
  );
}
