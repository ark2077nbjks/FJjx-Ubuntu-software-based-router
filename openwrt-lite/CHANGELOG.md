# GrayRouter OpenWrt Lite 变更日志

> 本文件只记录 `openwrt-lite/`（路由器端组件包 + GrayRouter Desk 桌面端）。
> 0.8.3.1 起 openwrt-lite 的变更独立记录在这里；更早的 0.1.0–0.8.3 条目仍在仓库根 `CHANGELOG.md` 的 OpenWrt Lite 段落。
> 发布说明按版本存放在 `openwrt-lite/releases/`，GitHub Release tag 为 `openwrt-lite-v<版本>`。

## 0.8.4（纯前端版本）· 2026-12-23

### 设置 → 外观：液态玻璃与页面切换动画可选档位（FlClash 同款自定义强度）

- **液态玻璃档位**（`desktop/lib/core/ui_prefs.dart` `GlassMode`）：关闭 / 标准 / 极致（默认）。映射 `PrismApp(liquidGlass:)` → `null` / `LiquidGlassQuality.standard` / `LiquidGlassQuality.ultra`；关闭时 `GrCard(glass: true)` 退回实色卡片，`LiquidGlassHost` 停用，不运行 `liquid_glass.frag` 着色器。
- **页面切换动画档位**（`MotionMode`）：关闭 / 精简 100ms / 标准 200ms（默认）/ 柔和 320ms 淡入 + 轻微上移。关闭时向 prism_ui 注入 `MediaQuery(disableAnimations: true)`，外壳页签切换、详情面板（基准 250ms 按档位缩放）、侧栏展开与进度条动画时长归零。
- **持久化**：`%APPDATA%\GrayRouterDesk\ui_prefs.json`（设备本地偏好，不随 `config.json` 导出/导入，不含连接信息；文件损坏或未知值回落默认）。默认值 = 0.8.3.1 观感，老用户升级后观感不变。
- **界面**：设置页顶部由 5 段扩为 6 段（新增「外观」），含两个档位 `SegmentedControl`、当前档位说明、「默认 / 已自定义」状态胶囊与「恢复默认外观」按钮；`kAppVersion=0.8.4`（pubspec `0.8.4+6`），纯前端版本，路由器端组件包保持 0.8.3。
- **验证**：`flutter analyze` 0 issues、`flutter test` 42 项通过（UiPrefs 4 项：默认值 / JSON 往返与非法值回落 / 档位映射 / 写盘与恢复默认；发布后补充 `test/appearance_test.dart` 3 项界面装配测试：GrayRouterApp 档位映射与 disableAnimations 注入 / 设置→外观 点击切换与恢复默认 / Shell 切换时长，`UiPrefs.debugFilePath` 测试隔离）。

## 0.8.3.1（纯前端版本）· 2026-12-22

### 仪表盘上传/下载实时流量曲线（FlClash 同款）+ 纯前端版本机制

- **流量曲线**：仪表盘上传/下载卡复用 `prism_ui` 0.1.3 自带 `LineChart`（FlClash 同源：2px 描边 + 14% 填充 + 高斯平滑），参数对齐 FlClash `trafficSampleLength=30` / `_minSpeedScale=8 KiB/s`；独立 `TrafficMeter`（`desktop/lib/core/traffic_meter.dart`）经现有 SSH 执行 `cat /proc/net/dev` 做 1Hz 差分，只在仪表盘可见时采样，断开/忙碌清空，路由器端零改动。
- **界面**：卡片标题行加「峰值 X/s」、大号实时速率、「累计 · 接口」，`GrCard(clip: true)` 圆角裁切；详情面板实时速率改走同一计量并加「窗口峰值」行；1Hz 只局部重建卡片/已展开面板，不整页刷新。
- **纯前端版本**：`kAppVersion=0.8.3.1` 与 `openwrt-lite/VERSION=0.8.3` 解耦（pubspec `0.8.3+5`）；`pack_release.py --desktop-only` 只打桌面端 setup/zip + sha256、跳过 tar.gz；`desktopVersionFromTag` 放宽到 3~4 段（`openwrt-lite-v0.8.3.1`）。0.8.3 及更早客户端看不到四段 tag，需手动覆盖安装一次，0.8.3.1 起可在线升级。
- **工程**：新增独立 CI 工作流 `.github/workflows/openwrt-lite.yml`（sh -n / analyze / test / build / pack；`openwrt-lite-v*` tag 自动发布 Release）；仓库根 `LICENSE` 统一为 GPL-3.0；真机截图入 `openwrt-lite/docs/screenshots/`。
- **验证**：`flutter analyze` 0 issues、`flutter test` 35 项通过、Release 构建真机连 R4AC 截图确认上传/下载曲线与峰值显示正常。

## 0.8.3 · 2026-12-21

- 维护版本：桌面端在线更新新增排查日志 `%TEMP%\GrayRouterDeskUpdate\update-trace.log`；路由器端无功能改动，版本号同步 0.8.3。详见仓库根 `CHANGELOG.md`。

## 0.8.2 · 2026-12-21

- 维护版本：在线更新启动安装器时追加 `/LOG=<%TEMP%\GrayRouterDeskUpdate\install.log>`；路由器端无功能改动，版本号同步 0.8.2。

## 0.8.1 · 2026-12-21

- 维护版本：仅版本号同步（在线更新链路实测目标）。详见仓库根 `CHANGELOG.md`。

## 0.8.0 · 2026-12-21

- 桌面端在线更新（设置 → 软件更新 → 桌面端在线更新：检查 GitHub 正式版 → 下载 setup → sha256 校验 → 静默接替安装并重启）、Inno Setup 安装版、`pack_release.py`。

> 0.1.0–0.8.0 完整逐版记录见仓库根 [`CHANGELOG.md`](../CHANGELOG.md)。
