# GrayRouter OpenWrt Lite v0.8.3.1（纯前端版本 · 桌面端）

纯前端版本：**只更新 Windows 桌面端（GrayRouter Desk）**，路由器端组件包保持 v0.8.3 不变、无需重新部署 / 无需推送 tar.gz。

## 新增

- **仪表盘上传/下载实时流量曲线（FlClash 同款）**：使用已集成的 `prism_ui` 同源 `LineChart`（与 FlClash 仪表盘曲线同一组件：2px 描边 + 14% 填充 + 高斯平滑、30 点滚动窗口、8 KiB/s 最小满量程、贴底基线），走现有 SSH 通道 1Hz 读取 `/proc/net/dev` 差分（路由器端零改动）。
  - 仅在仪表盘可见时采样（离开页面/断开/忙碌时自动停表，不影响其他操作），窗口内显示「峰值 X/s」、实时速率、累计流量与出口接口。
  - 卡片右上角「>」详情面板同步加入「窗口峰值」与实时速率（1Hz），并注明采样窗口。
- **纯前端版本机制**：`kAppVersion=0.8.3.1` 与路由器端组件包版本 `openwrt-lite/VERSION=0.8.3` 解耦；`pack_release.py --desktop-only` 只打桌面端资产（setup / zip + sha256）；在线更新识别 3~4 段版本号 tag（`openwrt-lite-v0.8.3.1`）。

## 已知事项（重要）

- **已装 0.8.3 及更早的客户端看不到本版**：旧版客户端的版本解析只认三段 tag（`x.y.z`），`openwrt-lite-v0.8.3.1` 会被忽略。请手动下载本页 `grayrouter-desk-0.8.3.1-windows-x64-setup.exe` 覆盖安装一次（`AppId` 不变，配置与深澜账号保留在 `%APPDATA%\GrayRouterDesk\config.json`）。
- **从 0.8.3.1 起**：后续四段纯前端版本（0.8.3.2…）和三段版本（0.8.4 / 0.9.0）都能在「设置 → 软件更新 → 桌面端在线更新」里直接检查到并一键静默更新。
- 本版 Release 不包含路由器端 `tar.gz`，桌面端「软件更新 → 路由器端更新」仍显示包版本 0.8.3（与路由器上一致即可，不需要操作）。

## 资产

- `grayrouter-desk-0.8.3.1-windows-x64-setup.exe`：安装版（推荐；覆盖安装 0.8.3，保留配置）。
- `grayrouter-desk-0.8.3.1-windows-x64.zip`：便携版（解压即用；内置路由器端包仍为 0.8.3）。

每个资产均附同名 `.sha256`（`<64位hex>  <文件名>`），桌面端下载更新时自动校验。
