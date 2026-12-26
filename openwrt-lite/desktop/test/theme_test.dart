// 多主题（0.9.1.1）单元测试：
//   1) 预设表完整/唯一/id 稳定（ui_prefs.json 持久化兼容）；
//   2) 默认主题与 0.9.0.1 及以前完全一致（回归）；
//   3) 每套预设都能生成亮/暗主题，ThemeData 按组合缓存（避免每帧重建/误触发 ThemeCrossFade）；
//   4) 纯黑背景（OLED）只改深色表面，浅色不受影响；
//   5) 对比度硬断言（WCAG AA：正文与容器对 ≥4.5；主色按钮文字 ≥3.0，与现有默认口径一致——prism_ui
//      vivid/tinted 强调色在亮色下是白字，现状默认 4.02/深色 3.61，故沿用 AA 大号文字/UI 组件 3.0 档）。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grayrouter_desk/core/theme_presets.dart';
import 'package:grayrouter_desk/ui/theme.dart';
import 'package:prism_ui/prism_ui.dart';

/// WCAG 2.x 对比度：(L1 + 0.05) / (L2 + 0.05)（Color.computeLuminance 即 WCAG 相对亮度）。
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('预设表：8 套、id/名称/种子唯一、id 稳定可持久化、默认=海峡蓝', () {
    expect(kThemePresets.length, 8);
    expect(kThemePresets.map((p) => p.id).toSet().length, 8);
    expect(kThemePresets.map((p) => p.name).toSet().length, 8);
    expect(kThemePresets.map((p) => p.seed.toARGB32()).toSet().length, 8);
    // id 会写进用户本机 ui_prefs.json：发布后只可新增，不可改名（此断言防手滑）。
    expect(
      kThemePresets.map((p) => p.id).toList(),
      ['strait_blue', 'aurora_cyan', 'dusk_purple', 'sakura_pink', 'sunset_orange', 'amber', 'moss_green', 'graphite'],
    );
    for (final p in kThemePresets) {
      expect(p.name.trim(), isNotEmpty);
      expect(p.source.trim(), isNotEmpty);
      expect(p.seed.toARGB32() >> 24, 0xFF, reason: '${p.id} 种子色必须不透明');
    }
    expect(kThemePresets.map((p) => p.style).toSet(), ColorStyle.values.toSet());
    expect(kDefaultThemePreset.id, kDefaultThemeId);
    expect(identical(kThemePresets.first, kDefaultThemePreset), isTrue);
    expect(kDefaultThemePreset.seed.toARGB32(), kGrSeed.toARGB32());
    expect(themePresetById('dusk_purple')!.name, '暮紫');
    expect(themePresetById(null), isNull);
    expect(themePresetById('no_such_theme'), isNull);
  });

  test('默认主题（海峡蓝 vivid 深/浅）与 0.9.0.1 及以前完全一致', () {
    final dark = buildGrTheme(Brightness.dark);
    expect(dark.brightness, Brightness.dark);
    // 0.9.0.1 的唯一主题 = seededColorScheme(#007AFF, dark, vivid)，其主色/表面色快照：
    expect(dark.colorScheme.primary.toARGB32(), 0xFF2F83FF);
    expect(dark.colorScheme.surface.toARGB32(), 0xFF131315);
    expect(dark.colorScheme.onSurface.toARGB32(), 0xFFF5F6FF);
    final legacy = seededColorScheme(seedColor: kGrSeed, brightness: Brightness.dark, style: ColorStyle.vivid);
    expect(dark.colorScheme.primary.toARGB32(), legacy.primary.toARGB32());
    expect(dark.colorScheme.surface.toARGB32(), legacy.surface.toARGB32());

    final light = buildGrTheme(Brightness.light);
    expect(light.brightness, Brightness.light);
    expect(light.colorScheme.primary.toARGB32(), 0xFF007AFF);
    expect(light.colorScheme.surface.toARGB32(), isNot(dark.colorScheme.surface.toARGB32()));
  });

  test('每套预设生成亮/暗主题且主色互不相同；ThemeData 按组合缓存', () {
    final darkPrimaries = <int>{};
    final lightPrimaries = <int>{};
    for (final p in kThemePresets) {
      final d = buildGrTheme(Brightness.dark, preset: p);
      final l = buildGrTheme(Brightness.light, preset: p);
      expect(d.colorScheme.brightness, Brightness.dark, reason: p.id);
      expect(l.colorScheme.brightness, Brightness.light, reason: p.id);
      darkPrimaries.add(d.colorScheme.primary.toARGB32());
      lightPrimaries.add(l.colorScheme.primary.toARGB32());
      // 同一组合恒返回同一实例（缓存）：切玻璃/动画档位重建 PrismApp 时不会误触发切主题过渡。
      expect(
        identical(buildGrTheme(Brightness.dark, preset: p), buildGrTheme(Brightness.dark, preset: p)),
        isTrue,
        reason: p.id,
      );
      expect(identical(d, l), isFalse);
    }
    expect(darkPrimaries.length, 8);
    expect(lightPrimaries.length, 8);
    expect(identical(buildGrTheme(Brightness.dark), buildGrTheme(Brightness.dark)), isTrue);
  });

  test('纯黑背景（OLED）：深色表面改纯黑，浅色不受影响', () {
    for (final p in kThemePresets) {
      final normal = buildGrTheme(Brightness.dark, preset: p);
      final oled = buildGrTheme(Brightness.dark, preset: p, pureBlack: true);
      expect(oled.colorScheme.surface.toARGB32(), 0xFF000000, reason: p.id);
      expect(oled.colorScheme.surfaceDim.toARGB32(), 0xFF000000, reason: p.id);
      expect(oled.colorScheme.surfaceContainerLowest.toARGB32(), 0xFF000000, reason: p.id);
      expect(oled.colorScheme.primary.toARGB32(), normal.colorScheme.primary.toARGB32(), reason: p.id);
      expect(oled.colorScheme.surface.toARGB32(), isNot(normal.colorScheme.surface.toARGB32()), reason: p.id);
      expect(identical(normal, oled), isFalse);

      final lNormal = buildGrTheme(Brightness.light, preset: p);
      final lOled = buildGrTheme(Brightness.light, preset: p, pureBlack: true);
      expect(lOled.colorScheme.surface.toARGB32(), lNormal.colorScheme.surface.toARGB32(), reason: p.id);
      expect(lOled.colorScheme.surface.toARGB32(), isNot(0xFF000000), reason: p.id);
    }
  });

  test('对比度：全部预设 × 深/浅 正文与状态容器对 ≥4.5（AA）；主色按钮文字 ≥3.0', () {
    // 自检：黑白对比度 = 21。
    expect(contrastRatio(const Color(0xFF000000), const Color(0xFFFFFFFF)), closeTo(21, 0.01));

    for (final p in kThemePresets) {
      for (final b in Brightness.values) {
        final cs = buildGrTheme(b, preset: p).colorScheme;
        final tag = '${p.id}/${b.name}';
        void aa(Color fg, Color bg, String pair) {
          expect(contrastRatio(fg, bg), greaterThanOrEqualTo(4.5), reason: '$tag $pair');
        }

        // 正文与正文次级文字（页面不会出现读不清的字）。
        aa(cs.onSurface, cs.surface, 'onSurface/surface');
        aa(cs.onSurfaceVariant, cs.surface, 'onSurfaceVariant/surface');
        // 胶囊/容器文字对（GrTone 的 ok/warn/fail/info 容器都用这些角色）。
        aa(cs.onPrimaryContainer, cs.primaryContainer, 'onPrimaryContainer/primaryContainer');
        aa(cs.onSecondaryContainer, cs.secondaryContainer, 'onSecondaryContainer/secondaryContainer');
        aa(cs.onErrorContainer, cs.errorContainer, 'onErrorContainer/errorContainer');
        aa(cs.onSuccessContainer, cs.successContainer, 'onSuccessContainer/successContainer');
        aa(cs.onWarningContainer, cs.warningContainer, 'onWarningContainer/warningContainer');
        // 卡片上的状态色文字/图标（GrTone 前景）与主题派生强调色（存储/内存/环境光）。
        aa(cs.error, cs.surface, 'error/surface');
        aa(cs.success, cs.surface, 'success/surface');
        aa(cs.warning, cs.surface, 'warning/surface');
        aa(cs.tertiary, cs.surface, 'tertiary/surface');
        // 主色作为图标/强调文字、以及主色底上的按钮文字：
        // prism_ui vivid/tinted 在亮色下主色底配白字（现状默认 #007AFF 白字 4.02，深色 3.61），
        // 沿用 AA 大号文字/UI 组件 3.0 档；全部预设实测 ≥3.0。
        expect(contrastRatio(cs.onPrimary, cs.primary), greaterThanOrEqualTo(3.0), reason: '$tag onPrimary/primary');
        expect(contrastRatio(cs.primary, cs.surface), greaterThanOrEqualTo(3.0), reason: '$tag primary/surface');
      }
      // 纯黑（OLED）深色下正文仍 ≥4.5。
      final pb = buildGrTheme(Brightness.dark, preset: p, pureBlack: true).colorScheme;
      expect(
        contrastRatio(pb.onSurface, pb.surface),
        greaterThanOrEqualTo(4.5),
        reason: '${p.id}/pureBlack onSurface/surface',
      );
    }
  });
}
