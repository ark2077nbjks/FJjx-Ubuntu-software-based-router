# 第三方组件与许可（THIRD_PARTY）

本项目（Ubuntu Soft Router 管理客户端）整体按 **GPL-3.0** 发布（根目录 `LICENSE`）。
分发时请随附本文件与 `assets/licenses/` 下的许可全文。

## 运行时直接依赖

| 组件 | 版本 | 来源 | 许可 | 许可全文 / 说明 |
|---|---|---|---|---|
| prism_ui | 0.1.3 | pub.dev `prism_ui`（https://github.com/chen08209/prism_ui） | GPL-3.0 | `assets/licenses/prism_ui-GPL-3.0.txt`；其 NOTICE 见 `assets/licenses/prism_ui-NOTICE.txt`（内含改编自 material_color_utilities（Apache-2.0）、material_new_shapes（MIT）、super_sliver_list（MIT）、navigator_resizable（MIT）、Flutter ink_sparkle（BSD-3-Clause）的声明，许可证归原项目所有） |
| dartssh2 | 4.5.0 | pub.dev `dartssh2`（https://pub.dev/packages/dartssh2） | MIT | `assets/licenses/dartssh2-MIT.txt` |
| window_manager | 0.4.0 | pub.dev `window_manager` | MIT | `assets/licenses/window_manager-MIT.txt` |
| screen_retriever | 0.1.9 | pub.dev `screen_retriever` | MIT | `assets/licenses/screen_retriever-MIT.txt` |
| multicast_dns | 0.3.3+1 | pub.dev `multicast_dns`（flutter/core-packages） | BSD-3-Clause | `assets/licenses/multicast_dns-BSD-3-Clause.txt` |

## 随源码 / 模板引入的第三方代码

| 组件 | 版本 | 来源 | 许可 | 说明 |
|---|---|---|---|---|
| AppGlyphs 自绘图标（`lib/ui/glyphs.dart`） | 取自 FlClash v0.9.3 | https://github.com/concord-net/FlClash（v0.9.3 tag；原 chen08209/FlClash） | GPL-3.0 | `assets/licenses/FlClash-GPL-3.0.txt` |
| FlClash 仪表盘布局参照 | v0.9.3 | 同上（`lib/views/dashboard/*`、`lib/common/layout.dart`） | GPL-3.0 | 总览页模块布局 / 断点 / 密度、SpeedCard 与 LineChart 的用法参照其实现，重写为本项目 Dart 代码（`lib/ui/pages/overview_page.dart`） |
| flclash-liquid-glass-frontend skill 模板 | — | 本机 skill（源自 GrayRouter Desk 0.6.1 实测模板） | 与 GPL-3.0 兼容 | `theme.dart` / `l10n.dart` / `widgets.dart` / `shell.dart` / `glyphs.dart` 等模板经改写合入 `lib/ui/` |

## 字体

| 字体 | 来源 | 许可 | 文件 |
|---|---|---|---|
| JetBrains Mono Regular | https://www.jetbrains.com/lp/mono/ | SIL Open Font License 1.1 | `assets/fonts/JetBrainsMono-Regular.ttf` + `assets/fonts/OFL.txt` |

## 间接依赖

- **Flutter / Dart SDK**：BSD-3-Clause，`assets/licenses/Flutter-LICENSE.txt`。
- **dartssh2 的传递依赖**：asn1lib 1.6.9（BSD-2-Clause）、pinenacl 0.6.0（MIT）、pointycastle 4.0.0（MIT / Bouncy Castle 风格许可）、convert / crypto / typed_data 等 Dart 团队包（BSD-3-Clause）。
- **测试与构建期**：flutter_lints 6.0.0（BSD-3-Clause）、lints、test 相关包等，不随运行时二进制分发。
- 完整清单与版本见 `pubspec.lock`；prism_ui 自带第三方片段的声明见 `assets/licenses/prism_ui-NOTICE.txt`。

## GPL-3.0 合规说明

- 本项目分发并链接了 GPL-3.0 的 `prism_ui`，并包含 FlClash 派生代码（AppGlyphs、仪表盘布局参照）→ 整体按 **GPL-3.0** 发布（根目录 `LICENSE` 为 GPL-3.0 全文）。
- 对外分发二进制（exe）时，请同时提供对应源码（本仓库）与本 `THIRD_PARTY.md` / `assets/licenses/` 全文。
- 本应用运行时 **不引入** `material_ui` / `cupertino_icons`（`pubspec.yaml` 的直接依赖：`prism_ui`、`dartssh2`、`multicast_dns`、`window_manager`、`screen_retriever`）。
