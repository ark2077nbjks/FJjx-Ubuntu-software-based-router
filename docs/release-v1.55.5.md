# Ubuntu Soft Router 1.55.5 · 客户端 + 脚本包 1.57.0（总览/侧栏/刷新修复 + 无线频段图）（2026-12-25）

在 `v1.55.4` 的基础上：总览在线设备口径与设备页统一（修复 7 与实际在线 3 / 总数 4 不一致）；右侧详情面板不再压暗左侧导航栏；总览「自动刷新 / 实时速率」合并为一个「自动刷新」开关；无线页新增周边 Wi-Fi 频段图（2.4/5 GHz 平面直角坐标），脚本包 1.57.0 新增只读 `wifi-scan` 能力。其余页面（连接 / 设备 / 组件 / 系统 / 测速）保持原有功能。

## 下载

| 文件 | 说明 |
|---|---|
| `UbuntuSoftRouter-1.55.5-windows-x64.zip` | 客户端（白名单打包，不含任何本机配置）；解压后双击 `ubuntu_soft_router.exe` |
| `GrayRouter-1.57.0.zip` | 脚本包 1.57.0（已签名；`GrayRouter-1.57.0/SHA256SUMS`，Ed25519 k1；另托管在预发布 `scriptpack-v1.57.0`） |
| `SHA256SUMS` | 上面两个 zip 的 SHA256（`sha256sum -c SHA256SUMS` 可直接校验） |

- Windows 校验：`certutil -hashfile UbuntuSoftRouter-1.55.5-windows-x64.zip SHA256`（数值见附件 `SHA256SUMS`）。
- 脚本包 1.57.0 会随「系统 → 脚本更新」自动验签并拒绝降级；1.56.0 → 1.57.0 一次更新即可生效（本次无随包组件结构变更）。
- 客户端 zip 不含任何本机配置（`config.json` / `known_hosts.json` / `window.json` / `speedtest_custom.json` 都不含，首次运行自动生成）。

## 这一版有什么（1.55.4 → 1.55.5 / 脚本包 1.56.0 → 1.57.0）

**总览与交互修复（P0，纯客户端、零网络影响）**

- **在线设备数修正**：总览与设备页统一使用同一份 `dev-list` 快照与统计口径（只增 1 次只读 ctl 调用），不再把 FAILED/STALE 邻居、跨网段 `192.168.50.x`、旁路由算进在线数；旧脚本包回退为只计 REACHABLE/DELAY/PROBE 的有效邻居。真机口径：在线 3 / 总数 4。
- **侧栏不再变暗**：右侧详情面板遮罩改为只覆盖内容区（`SideSheetHost`，FlClash 同款思路），左侧导航保持原亮度、可点击，切换页面自动关闭面板；保留 `prism_ui.showSheet` 作为宿主外兜底。
- **刷新开关合并**：删除「实时速率」独立开关，只留「自动刷新」总开关：开 = 15 秒状态刷新 + 2 秒实时速率采样，关 = 两个定时器全部停止；运行状态不写路由器。
- **发版节奏**：`AGENTS.md` 写入月度发版窗口规则（未发布用户可见改动 ≥3 项才发版，仅 P0 热修例外），本次 4 项 P0 + 1 项 P1 按攒批发版。

**无线频段图（P1）**

- 无线页新增「周边频段图」：2.4 GHz（信道 1–13）/ 5 GHz（36/40/44/48/149/153/157/161/165）页签；平面直角坐标（x=信道，y=dBm -100~0）；本机 AP 竖带标记；周边网络散点按 BSSID 派生颜色；隐藏 SSID 标「隐藏 SSID」；上次扫描遗留条目淡化；图下提供 SSID / 信道 / 信号 / 安全 / BSSID 明细。
- 进入无线页自动首扫（缓存 5 分钟）+ 手动「重新扫描」；旧脚本包（无 `wifi-scan`）提示升级 1.57.0；失败保留旧快照并显示错误。
- **注意（本机硬件限制）**：本机 RTL8821CE（rtw88）在 AP 模式下直接 `iw scan` 返回 `-EOPNOTSUPP`，仅支持单活动接口。脚本包 1.57.0 在扫描时会**短暂停 NetworkManager AP 连接（约 3–8 秒，随后自动恢复）**，扫描期间 WiFi 客户端会短暂断连，**有线 LAN 不受影响**；支持 AP 扫描的网卡走 `iw scan` 不中断。客户端 Source 字段会如实提示：`iw`（不中断）/ `iw-managed`（短暂切 AP 已恢复）/ `nmcli`（系统缓存兜底）。

**脚本包 1.57.0**

- 新 `bin/grayrouter-wifi-scan.sh` + ctl `wifi-scan`（空参校验、`DEVCAP=1`）：只读、不改任何持久配置；单行 JSON（schema=1），最多 80 条、同 BSSID 留最强、按信号降序；字段 `bssid/ssid/hidden/freq/channel/band/signal/security`；隐藏 SSID 清理；安全类型归一 `开放/WEP/WPA/WPA2/3`；freq→channel/band 校验 2g/5g/6g。
- 扫描顺序自动选择：1) `iw dev <AP> scan ap-force`；2) 单接口驱动短暂停 NM AP → 切 managed 等系统扫描缓存（或补发 `iw scan`）→ 立即恢复 AP（EXIT trap 兜底）；3) `nmcli` 缓存兜底。失败输出 `scan_failed` JSON。
- `release-ubuntu.yml` 脚本包版本改为 `1.57.0` / `scriptpack-v1.57.0`；`check_versions.py` 支持「未发布」无版本标题段；`test-ctl-validate.sh` 增加 wifi-scan 用例。

## 已知限制

- **扫描时 WiFi 短暂暂停**：仅影响本机单接口网卡（rtw88）；约 3–8 秒自动恢复，有线不受影响。能直接 AP 扫描的驱动不受影响。自动入口 5 分钟缓存以降低触发频率，手动「重新扫描」每次都会触发扫描路径。
- **客户端界面目视**：P0（总览在线数 3 / 侧栏不变暗 / 单开关）与 P1 无线频段图页面布局、断连实际体感仍待主人点验；后端脚本与客户端静态/单测/构建已通过。
- 周边扫描最多返回 80 条；6 GHz 数据会解析进模型，但当前图表页签先提供 2.4 / 5 GHz。
- 信道宽度梯形暂只画本机 AP 竖带，周边网络用散点表示。

## 验证

- 已自动验证：`flutter analyze` 0；`flutter test` 62/62（新增 `wifi_scan_test.dart` 7 条、`p0_zero_impact_test.dart` 3 条、`sampling_gate_test.dart` 1 条）；`flutter build windows --release` 成功；`bash -n` 修改脚本通过；`tools/test-ctl-validate.sh` 139 passed（8 条失败均为 sparse 未签出的旧 NetPanel 用例，与本次无关）；`python tools/check_versions.py --line ubuntu --tag v1.55.5` 通过（提交前本地验，CI 发布前再验）；脚本包 `sign_release.py verify` + `prepare_router_candidate.py --validate` 通过。
- 真机已验（2026-12-25，192.168.60.1，RTL8821CE/rtw88，AP `wlp2s0` ch36）：脚本包升级 1.57.0、签名包更新成功、`caps` 含 `wifi-scan`；`wifi-scan` 实测约 4.6 秒、`source=iw-managed`、`count=2`（`R4AC-OpenWrt` ch6 -39 dBm、`Xiaomi_4624` ch11 -40 dBm）；扫描后 `wlp2s0` 自动恢复 AP `Gray-Router` ch36，`nmcli` 为 `connected:GrayRouter-LAN`，未影响有线 SSH。
- 仍待主人目视：总览在线数/侧栏/刷新开关、无线频段图及扫描时 WiFi 断连体感。
