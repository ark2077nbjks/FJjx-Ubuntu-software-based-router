// 设计令牌回归：深色/浅色主题关键配色对的 WCAG 对比度必须 ≥ 4.5:1（AA 正文）。
// 依据 ui-ux-pro-max §1 `color-contrast` / §6 `color-accessible-pairs`；见 PLAN-UIUX审查-v1.md。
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

double contrastRatio(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  final hi = math.max(la, lb), lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void _assertContrast(Brightness brightness, String modeLabel) {
  final cs = buildGrTheme(brightness).colorScheme;
  final card = SurfaceLevel.card.colorOf(cs);
  final pairs = <String, (Color, Color)>{
    '正文/窗口底': (cs.onSurface, cs.surface),
    '正文/卡片': (cs.onSurface, card),
    '次要文字/卡片': (cs.onSurfaceVariant, card),
    '次要文字/浅层': (cs.onSurfaceVariant, cs.surfaceContainerHighest),
    'outline/卡片': (cs.outline, card),
    'ok 胶囊': (cs.onSuccessContainer, cs.successContainer),
    'warn 胶囊': (cs.onWarningContainer, cs.warningContainer),
    'fail 胶囊': (cs.onErrorContainer, cs.errorContainer),
    'info 胶囊': (cs.onPrimaryContainer, cs.primaryContainer),
    'neutral 胶囊': (cs.onSurfaceVariant, cs.surfaceContainerHighest),
    'success/卡片': (cs.success, card),
    'warning/卡片': (cs.warning, card),
    'error/卡片': (cs.error, card),
    'primary 文字/卡片': (cs.primary, card),
    'primary 文字/窗口底': (cs.primary, cs.surface),
    'primary 底上的字': (cs.onPrimary, cs.primary),
  };
  final failed = <String>[];
  pairs.forEach((name, p) {
    final r = contrastRatio(p.$1, p.$2);
    if (r < 4.5) failed.add('$name=${r.toStringAsFixed(2)}');
  });
  expect(failed, isEmpty, reason: '$modeLabel主题对比度不足 4.5:1：${failed.join(', ')}');
}

void main() {
  test('深色主题关键配色达到 WCAG AA 4.5:1', () {
    _assertContrast(Brightness.dark, '深色');
  });

  test('浅色主题关键配色达到 WCAG AA 4.5:1', () {
    _assertContrast(Brightness.light, '浅色');
  });
}
