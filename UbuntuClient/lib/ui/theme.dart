// 主题：与 FlClash 相同的 prism_ui 设计系统（种子色 #007AFF、ColorStyle.vivid）；支持深/浅两套。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

// 让 UI 层 / 测试从 theme.dart 也能拿到 GrThemeMode。
export '../core/appearance.dart';

/// FlClash 默认主色。
const Color kGrSeed = Color(0xFF007AFF);

/// 深色无障碍主色对（WCAG AA 4.5:1，见 PLAN-UIUX审查-v1.md F1）。
/// vivid 生成的 #2F83FF：当文字落卡片只有 4.19:1、白字落它上面 3.61:1；
/// 改成 M3 深色做法：primary 提亮、onPrimary 用深色。
const Color kGrPrimaryDark = Color(0xFF5A9BFF);
const Color kGrOnPrimaryDark = Color(0xFF0A1F3D);

/// 浅色无障碍主色对：深蓝主色 + 白字，卡片/窗口底上与白字均保持 AA 对比度。
const Color kGrPrimaryLight = Color(0xFF0062CC);
const Color kGrOnPrimaryLight = Color(0xFFFFFFFF);

/// 外观令牌（环境光、遮罩等不随 ColorScheme 自动派生的颜色）。
/// prism_ui 的 ThemeData 不带 Flutter ThemeExtension，这里按明暗模式提供固定令牌。
class GrThemeTokens {
  final Color ambientPrimary;
  final Color ambientSecondary;
  final Color ambientTertiary;
  final Color ambientWash;
  final Color sheetBarrier;

  const GrThemeTokens({
    required this.ambientPrimary,
    required this.ambientSecondary,
    required this.ambientTertiary,
    required this.ambientWash,
    required this.sheetBarrier,
  });

  static const dark = GrThemeTokens(
    ambientPrimary: Color.fromRGBO(90, 155, 255, 0.13),
    ambientSecondary: Color.fromRGBO(191, 90, 242, 0.08),
    ambientTertiary: Color.fromRGBO(94, 92, 230, 0.07),
    ambientWash: Color.fromRGBO(0, 122, 255, 0.06),
    sheetBarrier: Color(0x66000000),
  );

  static const light = GrThemeTokens(
    ambientPrimary: Color.fromRGBO(0, 122, 255, 0.10),
    ambientSecondary: Color.fromRGBO(191, 90, 242, 0.08),
    ambientTertiary: Color.fromRGBO(94, 92, 230, 0.07),
    ambientWash: Color.fromRGBO(0, 122, 255, 0.04),
    sheetBarrier: Color(0x4D000000),
  );

  static GrThemeTokens of(BuildContext context) =>
      context.colorScheme.brightness == Brightness.dark ? dark : light;
}

ThemeData buildGrTheme(Brightness brightness) {
  var scheme = ColorScheme.fromSeed(
    seedColor: kGrSeed,
    brightness: brightness,
    style: ColorStyle.vivid,
  );
  if (brightness == Brightness.dark) {
    scheme = scheme.copyWith(primary: kGrPrimaryDark, onPrimary: kGrOnPrimaryDark);
  } else {
    scheme = scheme.copyWith(
      primary: kGrPrimaryLight,
      onPrimary: kGrOnPrimaryLight,
      // vivid 种子生成的 outline 在浅色卡片上只有 4.25:1，压深到 AA 4.5:1 以上。
      outline: const Color(0xFF667085),
    );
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
