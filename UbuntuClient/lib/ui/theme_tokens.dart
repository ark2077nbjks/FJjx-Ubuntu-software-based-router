// 全站主题令牌（ThemeExtension）：页面与公共组件只能从这里取背景/模块/状态/图表/二维码颜色。
// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart' show ThemeExtension;
import 'package:flutter/widgets.dart';

import '../core/appearance.dart';
import 'theme_presets.dart';

/// 令牌分发：prism_ui 0.1.3 的 ThemeData 没有 Material ThemeExtension 字段，
/// 由 UsrApp 在根部用 InheritedWidget 注入 GrTokens（仍保留 ThemeExtension 的 copyWith/lerp）。
class GrTokensScope extends InheritedWidget {
  final GrTokens tokens;
  const GrTokensScope({super.key, required this.tokens, required super.child});

  static GrTokens? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GrTokensScope>()?.tokens;

  @override
  bool updateShouldNotify(GrTokensScope oldWidget) => tokens != oldWidget.tokens;
}

class GrTokens extends ThemeExtension<GrTokens> {
  final Brightness brightness;
  final Color page, card, block, inset, border, divider, outline;
  final Color textPrimary, textSecondary, textTertiary, disabled;
  final Color primary, onPrimary, primaryContainer, onPrimaryContainer;
  final Color ok, okContainer, onOkContainer;
  final Color warn, warnContainer, onWarnContainer;
  final Color fail, failContainer, onFailContainer;
  final Color info, infoContainer, onInfoContainer;
  final List<Color> chart;
  final Color qrForeground, qrBackground, sheetBarrier, shadowColor, ambientTint;
  final double radiusCard, radiusInset, gap;

  const GrTokens({
    required this.brightness,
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
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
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
    this.radiusCard = 16,
    this.radiusInset = 12,
    this.gap = 16,
  });

  static GrTokens of(BuildContext context) {
    final scoped = GrTokensScope.maybeOf(context);
    if (scoped != null) return scoped;
    // 兜底：未挂 GrTokensScope 的测试/预览环境按深海蓝生成，避免页面裸色。
    final preset = GrThemePreset.deepSea;
    final brightness = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    return buildGrTokens(preset, grPaletteFor(preset, brightness));
  }

  @override
  GrTokens copyWith({
    Brightness? brightness,
    Color? page,
    Color? card,
    Color? block,
    Color? inset,
    Color? border,
    Color? divider,
    Color? outline,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? disabled,
    Color? primary,
    Color? onPrimary,
    Color? primaryContainer,
    Color? onPrimaryContainer,
    Color? ok,
    Color? okContainer,
    Color? onOkContainer,
    Color? warn,
    Color? warnContainer,
    Color? onWarnContainer,
    Color? fail,
    Color? failContainer,
    Color? onFailContainer,
    Color? info,
    Color? infoContainer,
    Color? onInfoContainer,
    List<Color>? chart,
    Color? qrForeground,
    Color? qrBackground,
    Color? sheetBarrier,
    Color? shadowColor,
    Color? ambientTint,
    double? radiusCard,
    double? radiusInset,
    double? gap,
  }) {
    return GrTokens(
      brightness: brightness ?? this.brightness,
      page: page ?? this.page,
      card: card ?? this.card,
      block: block ?? this.block,
      inset: inset ?? this.inset,
      border: border ?? this.border,
      divider: divider ?? this.divider,
      outline: outline ?? this.outline,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      disabled: disabled ?? this.disabled,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      primaryContainer: primaryContainer ?? this.primaryContainer,
      onPrimaryContainer: onPrimaryContainer ?? this.onPrimaryContainer,
      ok: ok ?? this.ok,
      okContainer: okContainer ?? this.okContainer,
      onOkContainer: onOkContainer ?? this.onOkContainer,
      warn: warn ?? this.warn,
      warnContainer: warnContainer ?? this.warnContainer,
      onWarnContainer: onWarnContainer ?? this.onWarnContainer,
      fail: fail ?? this.fail,
      failContainer: failContainer ?? this.failContainer,
      onFailContainer: onFailContainer ?? this.onFailContainer,
      info: info ?? this.info,
      infoContainer: infoContainer ?? this.infoContainer,
      onInfoContainer: onInfoContainer ?? this.onInfoContainer,
      chart: chart ?? this.chart,
      qrForeground: qrForeground ?? this.qrForeground,
      qrBackground: qrBackground ?? this.qrBackground,
      sheetBarrier: sheetBarrier ?? this.sheetBarrier,
      shadowColor: shadowColor ?? this.shadowColor,
      ambientTint: ambientTint ?? this.ambientTint,
      radiusCard: radiusCard ?? this.radiusCard,
      radiusInset: radiusInset ?? this.radiusInset,
      gap: gap ?? this.gap,
    );
  }

  @override
  GrTokens lerp(covariant GrTokens? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    double d(double a, double b) => a + (b - a) * t;
    return GrTokens(
      brightness: t < 0.5 ? brightness : other.brightness,
      page: c(page, other.page),
      card: c(card, other.card),
      block: c(block, other.block),
      inset: c(inset, other.inset),
      border: c(border, other.border),
      divider: c(divider, other.divider),
      outline: c(outline, other.outline),
      textPrimary: c(textPrimary, other.textPrimary),
      textSecondary: c(textSecondary, other.textSecondary),
      textTertiary: c(textTertiary, other.textTertiary),
      disabled: c(disabled, other.disabled),
      primary: c(primary, other.primary),
      onPrimary: c(onPrimary, other.onPrimary),
      primaryContainer: c(primaryContainer, other.primaryContainer),
      onPrimaryContainer: c(onPrimaryContainer, other.onPrimaryContainer),
      ok: c(ok, other.ok),
      okContainer: c(okContainer, other.okContainer),
      onOkContainer: c(onOkContainer, other.onOkContainer),
      warn: c(warn, other.warn),
      warnContainer: c(warnContainer, other.warnContainer),
      onWarnContainer: c(onWarnContainer, other.onWarnContainer),
      fail: c(fail, other.fail),
      failContainer: c(failContainer, other.failContainer),
      onFailContainer: c(onFailContainer, other.onFailContainer),
      info: c(info, other.info),
      infoContainer: c(infoContainer, other.infoContainer),
      onInfoContainer: c(onInfoContainer, other.onInfoContainer),
      chart: [
        for (var i = 0; i < chart.length && i < other.chart.length; i++)
          Color.lerp(chart[i], other.chart[i], t)!,
      ],
      qrForeground: c(qrForeground, other.qrForeground),
      qrBackground: c(qrBackground, other.qrBackground),
      sheetBarrier: c(sheetBarrier, other.sheetBarrier),
      shadowColor: c(shadowColor, other.shadowColor),
      ambientTint: c(ambientTint, other.ambientTint),
      radiusCard: d(radiusCard, other.radiusCard),
      radiusInset: d(radiusInset, other.radiusInset),
      gap: d(gap, other.gap),
    );
  }
}

GrTokens buildGrTokens(GrThemePreset preset, GrPalette p) => GrTokens(
      brightness: p.brightness,
      page: p.page,
      card: p.card,
      block: p.block,
      inset: p.inset,
      border: p.border,
      divider: p.divider,
      outline: p.outline,
      textPrimary: p.textPrimary,
      textSecondary: p.textSecondary,
      textTertiary: p.textTertiary,
      disabled: p.disabled,
      primary: p.primary,
      onPrimary: p.onPrimary,
      primaryContainer: p.primaryContainer,
      onPrimaryContainer: p.onPrimaryContainer,
      ok: p.ok,
      okContainer: p.okContainer,
      onOkContainer: p.onOkContainer,
      warn: p.warn,
      warnContainer: p.warnContainer,
      onWarnContainer: p.onWarnContainer,
      fail: p.fail,
      failContainer: p.failContainer,
      onFailContainer: p.onFailContainer,
      info: p.info,
      infoContainer: p.infoContainer,
      onInfoContainer: p.onInfoContainer,
      chart: p.chart,
      qrForeground: p.qrForeground,
      qrBackground: p.qrBackground,
      sheetBarrier: p.sheetBarrier,
      shadowColor: p.shadowColor,
      ambientTint: p.ambientTint,
    );
