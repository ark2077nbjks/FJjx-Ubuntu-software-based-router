import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ubuntu_soft_router/core/app_version.dart';

void main() {
  test('kAppVersion 与 pubspec.yaml 的 version 一致', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final m = RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)', multiLine: true).firstMatch(pubspec);
    expect(m, isNotNull);
    expect(m!.group(1), kAppVersion);
  });
}
