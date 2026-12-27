# GrayRouter OpenWrt Lite v0.9.1.3（纯前端版本 · 桌面端）

纯前端版本：**只更新 Windows 桌面端（GrayRouter Desk）**，路由器端组件包保持 v0.8.5 不变、无需重新部署 / 无需推送 tar.gz。

## 变更

- **防重复开启（单实例）**：GrayRouter Desk 已在运行时再次双击图标 / 快捷方式，不会再开出第二个窗口——新进程会找到已运行的窗口（最小化则还原），把它切到前台后自己退出。实现：新增 `desktop/lib/core/single_instance.dart`（Windows 会话级命名互斥体 `Local\GrayRouterDesk.SingleInstance.v1` + `EnumWindows` 按窗口标题 `GrayRouter Desk` 找主窗口并排除本进程 PID；任何失败按放行启动，不影响主流程），`desktop/lib/main.dart` 启动第一步先获取互斥体、已被占用则 `exit(0)`。预览入口 `main_preview.dart` 不加锁，可与正式版同时开。
- **测试**：新增 `desktop/test/single_instance_test.dart` 3 项（互斥体二次获取失败、释放后可再次获取、不同互斥体名互不影响、默认互斥体名与窗口标题）。
- **验证**：`flutter analyze` 0 issues、`flutter test` 96 项全部通过；Windows release 构建通过；路由器端脚本 / 配置零改动。
- **版本**：`kAppVersion=0.9.1.3`（pubspec `0.9.1+12`），纯前端版本，`openwrt-lite/VERSION` 保持 0.8.5。

## 已知事项

- 已装旧版（0.9.1.2 及更早）的安装版可在「设置 → 软件更新 → 桌面端更新」里检查到本版并一键静默更新，配置与外观偏好保留。
- 本版 Release 不包含路由器端 `tar.gz`；路由器端 0.8.5 已于 `openwrt-lite-v0.8.5` 发布，无需升级。
- 单实例只作用于同一登录会话（`Local\` 互斥体）；非 Windows 平台直接放行。旧版（≤0.9.1.2，无互斥体）与 0.9.1.3 混开时旧版不受约束。
- 本版无新增页面 / 导航 / 依赖，无界面与功能改动。

## 资产

- `grayrouter-desk-0.9.1.3-windows-x64-setup.exe`：安装版（推荐；覆盖安装旧版，保留配置与外观偏好）。
- `grayrouter-desk-0.9.1.3-windows-x64.zip`：便携版（解压即用；内置路由器端组件包 0.8.5）。

每个资产均附同名 `.sha256`（`<64位hex>  <文件名>`），桌面端下载更新时自动校验。
