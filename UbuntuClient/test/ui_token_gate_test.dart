// 页面令牌门禁：防止页面重新引入裸色、SurfaceLevel 直取和自造半透明底。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('页面只使用 GrTokens / GrCard / GrPageHeader 等统一令牌', () {
    final dir = Directory('lib/ui/pages');
    final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.dart')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(files, hasLength(8));
    final errors = <String>[];
    final forbidden = <String, RegExp>{
      'SurfaceLevel': RegExp(r'\bSurfaceLevel\b'),
      'seededColorScheme': RegExp(r'\bseededColorScheme\b'),
      'ColorStyle': RegExp(r'\bColorStyle\b'),
      'Color.fromARGB': RegExp(r'\bColor\.fromARGB\b'),
      'cs.status 固定色': RegExp(r'\bcs\.(success|warning|error)\b'),
    };
    final rawHex = RegExp(r'Color\(\s*0x[0-9A-Fa-f]{8}\s*\)');
    final colorsDot = RegExp(r'\bColors\.[A-Za-z0-9_]+');
    for (final f in files) {
      final lines = f.readAsLinesSync();
      final text = lines.join('\n');
      if (!text.contains('GrPageHeader(')) {
        errors.add('${f.path}: 缺少 GrPageHeader(');
      }
      for (var i = 0; i < lines.length; i++) {
        final raw = lines[i];
        final trimmed = raw.trimLeft();
        if (trimmed.startsWith('//')) continue;
        final where = '${f.path}:${i + 1}';
        for (final e in forbidden.entries) {
          if (e.value.hasMatch(raw)) errors.add('$where: 出现 ${e.key} → $raw');
        }
        for (final m in rawHex.allMatches(raw)) {
          if (m.group(0)!.replaceAll(' ', '') != 'Color(0x00000000)') {
            errors.add('$where: 裸色 ${m.group(0)} → $raw');
          }
        }
        for (final m in colorsDot.allMatches(raw)) {
          if (m.group(0) != 'Colors.transparent') {
            errors.add('$where: 裸色 ${m.group(0)} → $raw');
          }
        }
        if (raw.contains('withValues(alpha') && !f.path.endsWith('wireless_page.dart')) {
          errors.add('$where: 页面自造 withValues(alpha:) → $raw');
        }
      }
    }
    expect(errors, isEmpty, reason: errors.join('\n'));
  });
}
