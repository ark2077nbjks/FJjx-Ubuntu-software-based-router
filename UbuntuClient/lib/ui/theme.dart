// 主题：与 FlClash 相同的 prism_ui 设计系统（种子色 #007AFF、ColorStyle.vivid、深色）。
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// FlClash 默认主色。
const Color kGrSeed = Color(0xFF007AFF);

ThemeData buildGrTheme(Brightness brightness) => ThemeData(
  colorScheme: ColorScheme.fromSeed(
    seedColor: kGrSeed,
    brightness: brightness,
    style: ColorStyle.vivid,
  ),
  fontFamily: 'Segoe UI',
  fontFamilyFallback: const [
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'PingFang SC',
    'Noto Sans CJK SC',
    'sans-serif',
  ],
);
