// 6 套主题 × 深/浅两套的令牌对比度与显式主题回归（替代 seed 自动配色后的硬约束）。
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:ubuntu_soft_router/ui/theme.dart';

double _channel(int c) {
  final v = c / 255.0;
  return v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

double _luminance(Color c) =>
    0.2126 * _channel((c.r * 255).round()) +
    0.7152 * _channel((c.g * 255).round()) +
    0.0722 * _channel((c.b * 255).round());

double _contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  final hi = math.max(la, lb), lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('6 套主题 × 深/浅：关键文本、状态、图表、二维码对比度达标', () {
    final failures = <String>[];
    for (final preset in GrThemePreset.values) {
      for (final brightness in Brightness.values) {
        final t = buildGrTokens(preset, grPaletteFor(preset, brightness));
        final label = '${preset.storageKey}/${brightness.name}';
        final aa = <String, (Color, Color)>{
          '正文/页面': (t.textPrimary, t.page),
          '正文/卡片': (t.textPrimary, t.card),
          '次要/卡片': (t.textSecondary, t.card),
          '次要/内嵌': (t.textSecondary, t.inset),
          '三级/卡片': (t.textTertiary, t.card),
          'outline/卡片': (t.outline, t.card),
          'primary/卡片': (t.primary, t.card),
          'primary/页面': (t.primary, t.page),
          'onPrimary/primary': (t.onPrimary, t.primary),
          '主色容器': (t.onPrimaryContainer, t.primaryContainer),
          'ok 胶囊': (t.onOkContainer, t.okContainer),
          'warn 胶囊': (t.onWarnContainer, t.warnContainer),
          'fail 胶囊': (t.onFailContainer, t.failContainer),
          'info 胶囊': (t.onInfoContainer, t.infoContainer),
          'ok/卡片': (t.ok, t.card),
          'warn/卡片': (t.warn, t.card),
          'fail/卡片': (t.fail, t.card),
          'info/卡片': (t.info, t.card),
        };
        aa.forEach((name, p) {
          final r = _contrast(p.$1, p.$2);
          if (r < 4.5) failures.add('$label $name=${r.toStringAsFixed(2)}');
        });
        for (var i = 0; i < t.chart.length; i++) {
          final r = _contrast(t.chart[i], t.card);
          if (r < 3.0) failures.add('$label 图表$i/卡片=${r.toStringAsFixed(2)}');
        }
        final qr = _contrast(t.qrForeground, t.qrBackground);
        if (qr < 15) failures.add('$label 二维码=${qr.toStringAsFixed(2)}');
      }
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
  });

  test('ColorScheme 由显式调色板构造，SurfaceLevel 卡片对齐令牌', () {
    for (final preset in GrThemePreset.values) {
      for (final brightness in Brightness.values) {
        final theme = buildGrTheme(brightness, preset: preset);
        final t = buildGrTokens(preset, grPaletteFor(preset, brightness));
        final p = grPaletteFor(preset, brightness);
        expect(theme.colorScheme.primary, p.primary);
        expect(theme.colorScheme.onPrimary, p.onPrimary);
        expect(theme.colorScheme.surface, p.page);
        expect(theme.colorScheme.onSurface, p.textPrimary);
        expect(theme.colorScheme.outline, p.outline);
        expect(SurfaceLevel.card.colorOf(theme.colorScheme), p.card);
        expect(SurfaceLevel.inset.colorOf(theme.colorScheme), p.inset);
        expect(t.card, p.card);
        expect(t.chart.length, 6);
      }
    }
  });

  test('6 套主题主色互不相同，且与旧粉紫 tint 剥离', () {
    final primarySet = <int>{};
    for (final preset in GrThemePreset.values) {
      final light = grPaletteFor(preset, Brightness.light);
      final dark = grPaletteFor(preset, Brightness.dark);
      primarySet.add(light.primary.toARGB32());
      primarySet.add(dark.primary.toARGB32());
      expect(light.card, const Color(0xFFFFFFFF));
      expect(light.page, isNot(const Color(0xFFFCF8F9)));
      // 浅色 page 的 R/G/B 不允许出现旧的粉紫偏色（R 不应显著高于 B）。
      expect(light.page.r, lessThanOrEqualTo(light.page.b + 0.02));
    }
    expect(primarySet.length, 12);
  });
}
