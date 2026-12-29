// 6 套内置主题的显式调色板（禁止运行时用 seed/HCT 自动派生主题色）。
// 每套提供深/浅两套：主色显式给出；4 段面（page/card/block/inset）沿用统一明度阶梯，
// 仅混入 2%–5% 当前主题色保持同族；状态语义色跨主题固定（绿/橙/红/蓝），全部由测试锁对比度。
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../core/appearance.dart';

Color grMix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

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

Color grBestOn(Color bg) {
  const white = Color(0xFFFFFFFF);
  const navy = Color(0xFF0A1F3D);
  return _contrast(white, bg) >= _contrast(navy, bg) ? white : navy;
}

class GrPalette {
  final Brightness brightness;
  final Color primary, onPrimary, primaryContainer, onPrimaryContainer;
  final Color page, card, block, inset, border, divider, outline;
  final Color textPrimary, textSecondary, textTertiary, disabled;
  final Color ok, okContainer, onOkContainer;
  final Color warn, warnContainer, onWarnContainer;
  final Color fail, failContainer, onFailContainer;
  final Color info, infoContainer, onInfoContainer;
  final List<Color> chart;
  final Color qrForeground, qrBackground, sheetBarrier, shadowColor, ambientTint;

  const GrPalette({
    required this.brightness,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.page,
    required this.card,
    required this.block,
    required this.inset,
    required this.border,
    required this.divider,
    required this.outline,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.disabled,
    required this.ok,
    required this.okContainer,
    required this.onOkContainer,
    required this.warn,
    required this.warnContainer,
    required this.onWarnContainer,
    required this.fail,
    required this.failContainer,
    required this.onFailContainer,
    required this.info,
    required this.infoContainer,
    required this.onInfoContainer,
    required this.chart,
    required this.qrForeground,
    required this.qrBackground,
    required this.sheetBarrier,
    required this.shadowColor,
    required this.ambientTint,
  });
}

const Color _kQrFg = Color(0xFF000000);
const Color _kQrBg = Color(0xFFFFFFFF);

const List<Color> _kChartLight = [
  Color(0xFF2E6DB4),
  Color(0xFF0F7C7B),
  Color(0xFF3B7A3F),
  Color(0xFF9A6A00),
  Color(0xFFB23A3A),
  Color(0xFF5B6474),
];

const List<Color> _kChartDark = [
  Color(0xFF7AB3FF),
  Color(0xFF5CCFC8),
  Color(0xFF86D18B),
  Color(0xFFE8B65B),
  Color(0xFFF08C86),
  Color(0xFFAEB9CB),
];

GrPalette grPaletteFor(GrThemePreset preset, Brightness brightness) {
  const lightSeed = {
    GrThemePreset.deepSea: Color(0xFF0062CC),
    GrThemePreset.turquoise: Color(0xFF0E6F82),
    GrThemePreset.tundra: Color(0xFF1C6E48),
    GrThemePreset.amber: Color(0xFF8A5300),
    GrThemePreset.crimson: Color(0xFFA82D50),
    GrThemePreset.violet: Color(0xFF5B3DB0),
  };
  const darkSeed = {
    GrThemePreset.deepSea: Color(0xFF5A9BFF),
    GrThemePreset.turquoise: Color(0xFF5BC8D8),
    GrThemePreset.tundra: Color(0xFF69D29A),
    GrThemePreset.amber: Color(0xFFF0B45A),
    GrThemePreset.crimson: Color(0xFFF38BA8),
    GrThemePreset.violet: Color(0xFFB6A0FF),
  };
  final dark = brightness == Brightness.dark;
  final primary = dark ? darkSeed[preset]! : lightSeed[preset]!;
  final isDefault = preset == GrThemePreset.deepSea;
  final tint = isDefault ? 0.0 : 1.0;

  final basePage = dark ? const Color(0xFF0F141B) : const Color(0xFFF3F5F9);
  final baseCard = dark ? const Color(0xFF161E28) : const Color(0xFFFFFFFF);
  final baseBlock = dark ? const Color(0xFF1E2835) : const Color(0xFFE9EEF5);
  final baseInset = dark ? const Color(0xFF273442) : const Color(0xFFDDE5EF);
  final baseBorder = dark ? const Color(0xFF2C3A4A) : const Color(0xFFD4DEEA);
  final baseDivider = dark ? const Color(0xFF24303E) : const Color(0xFFE2E8F0);

  final page = tint == 0 ? basePage : grMix(basePage, primary, dark ? 0.025 : 0.025);
  final card = tint == 0 ? baseCard : grMix(baseCard, primary, dark ? 0.02 : 0.0);
  final block = tint == 0 ? baseBlock : grMix(baseBlock, primary, dark ? 0.03 : 0.04);
  final inset = tint == 0 ? baseInset : grMix(baseInset, primary, dark ? 0.04 : 0.05);
  final border = tint == 0 ? baseBorder : grMix(baseBorder, primary, dark ? 0.08 : 0.07);
  final divider = tint == 0 ? baseDivider : grMix(baseDivider, primary, dark ? 0.04 : 0.04);

  final textPrimary = dark ? const Color(0xFFEAF0F7) : const Color(0xFF141A22);
  final textSecondary = dark ? const Color(0xFFB3C0CF) : const Color(0xFF4B5868);
  final textTertiary = dark ? const Color(0xFF8A99AB) : const Color(0xFF5F6B7A);
  final outline = dark ? const Color(0xFF8A99AB) : const Color(0xFF667085);

  final primaryContainer = dark ? grMix(card, primary, 0.32) : grMix(card, primary, 0.16);
  final onPrimaryContainer =
      dark ? grMix(const Color(0xFFFFFFFF), primary, 0.12) : grMix(const Color(0xFF0A1625), primary, 0.18);

  final chart = <Color>[
    primary,
    ...(dark ? _kChartDark : _kChartLight).skip(1),
  ];

  return GrPalette(
    brightness: brightness,
    primary: primary,
    onPrimary: grBestOn(primary),
    primaryContainer: primaryContainer,
    onPrimaryContainer: onPrimaryContainer,
    page: page,
    card: card,
    block: block,
    inset: inset,
    border: border,
    divider: divider,
    outline: outline,
    textPrimary: textPrimary,
    textSecondary: textSecondary,
    textTertiary: textTertiary,
    disabled: dark ? const Color(0xFF6B7A8C) : const Color(0xFF8B96A5),
    // 状态语义色跨主题固定（与主题主色解耦；绿色/琥珀/绯红主题下靠图标+文字辨识）。
    ok: dark ? const Color(0xFF7BD8A5) : const Color(0xFF166B43),
    okContainer: dark ? const Color(0xFF163A29) : const Color(0xFFDDF3E7),
    onOkContainer: dark ? const Color(0xFFD7F5E3) : const Color(0xFF0B3B25),
    warn: dark ? const Color(0xFFF3C36B) : const Color(0xFF8A5600),
    warnContainer: dark ? const Color(0xFF3B2E15) : const Color(0xFFFCEFD6),
    onWarnContainer: dark ? const Color(0xFFFFE6B8) : const Color(0xFF4A2E00),
    fail: dark ? const Color(0xFFFFB4AB) : const Color(0xFFB3261E),
    failContainer: dark ? const Color(0xFF4B2020) : const Color(0xFFFADBD8),
    onFailContainer: dark ? const Color(0xFFFFDAD6) : const Color(0xFF5F1410),
    info: dark ? const Color(0xFF8AB4F8) : const Color(0xFF1D5FAD),
    infoContainer: dark ? const Color(0xFF17355F) : const Color(0xFFDCE8FA),
    onInfoContainer: dark ? const Color(0xFFD7E5FF) : const Color(0xFF0B2C55),
    chart: chart,
    qrForeground: _kQrFg,
    qrBackground: _kQrBg,
    sheetBarrier: dark ? const Color(0x66000000) : const Color(0x4D000000),
    shadowColor: dark ? const Color(0x30000000) : const Color(0x14000000),
    ambientTint: Color.alphaBlend(primary.withValues(alpha: dark ? 0.05 : 0.03), page),
  );
}

/// 兼容旧调用点：所有主题列表（用于外观面板与测试遍历）。
const List<GrThemePreset> kGrThemePresets = GrThemePreset.values;
