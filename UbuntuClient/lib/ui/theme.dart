// 主题：与 FlClash 相同的 prism_ui 设计系统（种子色 #007AFF、ColorStyle.vivid、深色）。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// FlClash 默认主色。
const Color kGrSeed = Color(0xFF007AFF);

/// 深色无障碍主色对（WCAG AA 4.5:1，见 PLAN-UIUX审查-v1.md F1）。
/// vivid 生成的 #2F83FF：当文字落卡片只有 4.19:1、白字落它上面 3.61:1；
/// 改成 M3 深色做法：primary 提亮、onPrimary 用深色。
const Color kGrPrimaryDark = Color(0xFF5A9BFF);
const Color kGrOnPrimaryDark = Color(0xFF0A1F3D);

ThemeData buildGrTheme(Brightness brightness) {
  var scheme = ColorScheme.fromSeed(
    seedColor: kGrSeed,
    brightness: brightness,
    style: ColorStyle.vivid,
  );
  if (brightness == Brightness.dark) {
    scheme = scheme.copyWith(primary: kGrPrimaryDark, onPrimary: kGrOnPrimaryDark);
  }
  return ThemeData(
    colorScheme: scheme,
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
