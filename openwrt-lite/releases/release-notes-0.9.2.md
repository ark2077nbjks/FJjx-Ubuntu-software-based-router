# GrayRouter OpenWrt Lite v0.9.2（纯前端版本 · 桌面端 + 安卓端）

纯前端版本：**只更新 GrayRouter Desk 客户端（Windows 桌面端 + 安卓端）**，路由器端组件包保持 v0.8.5 不变、无需重新部署 / 无需推送 tar.gz。

## 变更

- **连接设备显示名字**：AP 模式下路由器端拿不到 DHCP 租约主机名、连接设备长期显示 IP 的问题，本版在客户端补上：后台用纯 Dart UDP 向上级网关（同网段 `.1`）与路由器自身发 DNS PTR 反查，解析到可用名字后，仪表盘设备卡与「连接设备 · 详情」的标题直接显示名字（如 `LAPTOP-HS7JNVG9`），详情里追加一行「· 名字来自反查」标注来源；失败、超时或只回 `bogon` 时静默保持原来的 IP / MAC 显示，不弹任何提示。
  - 桌面端与安卓端共用 `desktop/lib`，两端同享本功能；安卓端 0.9.1.4 及以上可在更新页一键更新到本版（versionCode 14）。
- **实现要点**（新增 `desktop/lib/core/device_names.dart`，改 `desktop/lib/core/app_state.dart`、`desktop/lib/ui/pages/overview_page.dart`）：单 IP 800ms 硬上限、4 并发、不阻塞界面；单个候选不可达不影响另一个候选（每个候选独立 socket，并处理 Windows 下 ICMP 端口不可达导致下一次发送失败的情况）；名字经清洗（去控制符 / 零宽字符 / `.lan` 后缀，过滤 `bogon`、`localhost` 等，超长截断）；缓存 30 分钟 / 失败 5 分钟，512 条上限，按 `(IP, MAC)` 绑定避免 IP 换设备后串名；断连 / 切换路由器 / 退出时作废在途查询；不新增依赖、不落盘、不发额外 SSH 命令。
- **测试**：新增 `desktop/test/device_names_test.dart` 26 项（真实报文 golden、解析边界与压缩指针、名字清洗、展示优先级、缓存 TTL / 失效 / 容量、通知合并、生命周期与超时 / 端口关闭 / 双候选），全部本机回环假 DNS，离线可跑。
- **验证**：`flutter analyze` 0 issues、`flutter test` 123 项全部通过；真机只读探针走真实 `DeviceNameBook` + 当前 R4AC 设备表：`192.168.60.52 → LAPTOP-HS7JNVG9`，其余 `bogon` / 不可达设备回退 IP 或 MAC，6 台设备一轮只触发 1 次合并通知。
- **版本**：`kAppVersion=0.9.2`（pubspec `0.9.2+14`，安卓 versionCode 14），纯前端版本，`openwrt-lite/VERSION` 保持 0.8.5。

## 已知事项

- 是否显示名字取决于上级网关 DNS 是否保留了该设备的反向记录：电脑名（如 `LAPTOP-…`）通常能稳定反查到；手机使用随机 MAC / 休眠时，网关可能只回 `bogon`，此时仍显示 IP，最多 5 分钟后会自动重查。
- `IP` 为 `-` 的无线站点（未拿到地址）没有可反查的 IP，显示 MAC；名字只用于展示，不改变任何连接 / 认证逻辑。
- 本版无新增页面 / 导航 / 依赖；本版 Release 不包含路由器端 `tar.gz`，路由器端 0.8.5 已于 `openwrt-lite-v0.8.5` 发布，无需升级。
- 桌面端在线更新逻辑不变：Windows 安装版可一键静默更新，便携版打开发布页；安卓端从 0.9.1.4+ 可一键更新（首次需允许「安装未知应用」）。

## 资产

- `grayrouter-desk-0.9.2-windows-x64-setup.exe`：Windows 安装版（推荐；覆盖安装旧版，保留配置与外观偏好）。
- `grayrouter-desk-0.9.2-windows-x64.zip`：Windows 便携版（解压即用；内置路由器端组件包 0.8.5）。
- `grayrouter-desk-0.9.2-android.apk`：安卓安装包（CI 固定发布签名构建；0.9.1.4+ 可一键更新）。

每个资产均附同名 `.sha256`（`<64位hex>  <文件名>`），客户端下载更新时自动校验。
