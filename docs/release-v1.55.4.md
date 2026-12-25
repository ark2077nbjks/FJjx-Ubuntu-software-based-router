# Ubuntu Soft Router 1.55.4 · 客户端 + 脚本包 1.56.0（测速页：网速 / 网站连通性 / 游戏延迟）（2026-12-24）

在 `v1.55.3` 的基础上：客户端 1.55.4 左侧导航新增「测速」页（网速测试 / 网站连通性 / 游戏延迟，测量全在路由器上执行，客户端只发 ctl 调用与展示）；脚本包 1.56.0 新增 `comp-call` 组件调用协议、随包组件机制与 `speedtest` 组件。其余 6 页（连接 / 总览 / 设备 / 无线 / 组件 / 系统）与 1.55.3 一致。

## 下载

| 文件 | 说明 |
|---|---|
| `UbuntuSoftRouter-1.55.4-windows-x64.zip` | 客户端（白名单打包，不含任何本机配置）；解压后双击 `ubuntu_soft_router.exe` |
| `GrayRouter-1.56.0.zip` | 脚本包 1.56.0（已签名；`SHA256SUMS.sig` Ed25519，签名包另托管在 `scriptpack-v1.56.0`） |
| `SHA256SUMS` | 上面两个 zip 的 SHA256（`sha256sum -c SHA256SUMS` 可直接校验） |

- Windows 校验：`certutil -hashfile UbuntuSoftRouter-1.55.4-windows-x64.zip SHA256`（数值见附件 `SHA256SUMS`）。
- 脚本包 1.56.0 会随「系统 → 脚本更新」自动验签并拒绝降级；更新脚本包后测速组件随包铺装，无需手工拷贝。
- **从 ≤1.55.0 升级注意**：旧版 `scriptpack.py` 不认识随包组件，第一次更新只替换脚本本体（`VERSION` 会变 1.56.0，但 `/opt/grayrouter/components/speedtest/` 还没出来）；**再执行一次脚本更新**（校验清单会列出 `components/…` 与 `components.d/speedtest.json`）才会铺装组件。1.56.0 之后升 1.57+ 不再需要两遍。
- 客户端 zip 不含任何本机配置（`config.json` / `known_hosts.json` / `window.json` / `speedtest_custom.json` 都不含，首次运行自动生成）。

## 这一版有什么（1.55.3 → 1.55.4 / 脚本包 1.55.0 → 1.56.0）

**客户端「测速」页（新导航项，连接页顺延为第 7 项）**

- **网速测试**：预设清华 TUNA / 腾讯云 / 华为云 / 阿里云 / Cloudflare（有上传接口的会顺带测上传）；自定义支持填下载地址（必填）与上传地址（可选）。路由器侧 10 秒窗口 + 75MB 预算，总时限 55 秒。
- **网站连通性**：预设 bilibili / baidu / GitHub / ChatGPT；只请求首页面首部，依次测 DNS → TCP → TLS → HTTP 首字节（不下载整页），识别认证页/劫持页；ChatGPT 等只看连通性与状态码。
- **游戏延迟**：预设 CS2 完美世界（`pvp.wanmei.com`，auto）/ CS2 Steam（香港社区服，TCP）/ 完美平台；自定义可填 host / port / 探测方式（auto / icmp / tcp / a2s）；输出平均延迟、抖动、丢包、方式、解析 IP。
- 运行中显示阶段进度（排队 / 下载 / 上传 / DNS / TCP / TLS / HTTP / ICMP / A2S）并可「取消」；结果不做历史，只保留本页最近一次；自定义目标存本机 `speedtest_custom.json`（每类最多 5 条）。
- 兜底：组件缺失 / 已关闭 / 异常 / 脚本包太旧都有状态卡与一键去处（去组件页 / 去系统页 / 重新检查）；轮询失败重试 3 次、90 秒无终态兜底取消并报超时；错误码映射中文说明。
- **先升级脚本包**：旧脚本包点测速页会提示升级；更新后（系统页「脚本更新」到 1.56.0）即可用。

**脚本包 1.56.0**

- 新增 `ctl comp-call <id> <子命令> [参数…]`：白名单校验（参数只许 `[A-Za-z0-9_.:@+=/-]`，不含空格/分号），分派到 `/opt/grayrouter/components/<id>/cli.sh`（root 普通文件、非软链，否则 error 66）。
- 随包组件机制：`Ubuntuflie/components/<id>/` 随安装 / 脚本更新 / 回滚 / 卸载自动托管（`_template/` 模板不部署）。
- 新组件 `speedtest`（按需工具型，无常驻进程）：`cli.sh targets/run/poll/cancel`、`engine.py`、`targets.json` 12 条预设、`manifest.json` 与 `status/enable/disable/reinstall/remove.sh`；`run` 经 `systemd-run` 独立单元执行，单实例锁，取消会停单元并补写 `canceled`。
- 文档：`Ubuntuflie/docs/组件清单规范.md` 追加随包组件 / 模板 / `comp-call` 协议 / `speedtest` 章节。

## 已知限制

- **真机验收进度（2026-12-25 补）**：后端已真机实测通过 —— 脚本包 1.56.0 更新后 `comp-list` / `comp-detail speedtest` 显示 `INSTALLED=1 ENABLED=1 VER=1.56.0`；网站连通性 `web-baidu` = 可访问 HTTP 200（首字节 30ms、TLS 78ms）；游戏延迟 `game-cs2-pw` = ICMP 10.5ms / 抖动 0.8ms / 0% 丢包；网速 `speed-tuna` = 下载 77.5Mbps（该源只测下载、无上传接口）。客户端页面目视、取消、组件关闭/重装状态卡待主人点验；预设失效可直接用「自定义…」换地址（`targets.json` 是纯文本可改）。
- **旧脚本包升级要跑两遍**：见下载说明；1.55.0 → 1.56.0 首遍只换脚本本体（旧 scriptpack 不部署 components），第二遍才铺 `speedtest` 组件。
- 上传测速依赖测速源接受 POST（Cloudflare 等）；只接受 GET 的源上传会标「未测（该源只测下载）」。
- 游戏延迟：ICMP 可能被目标屏蔽，auto 会依次试 ICMP → TCP → A2S，都不通报 `E_UNREACH`；A2S 目前针对 Source 引擎查询（端口 27015 等），预设过期时用自定义改 host/port。
- 测速会消耗流量（一次约几十 MB；单方向上限 75MB）；不做历史与趋势、不做定时计划。
- 客户端 `comp-call` 不参与只读超时自动重试（避免 `run` 重复起任务）；测速页轮询自带 3 次重试。

## 验证

- 已自动验证：`engine.py selftest` 14/14；`bash -n`（改动的 shell 全过）；`tools/test-ctl-validate.sh` 136 passed（8 条失败均为旧 NetPanel 用例，与本次无关）；`tools/test_release_contract.py` 10/11 通过（1 条因 sparse 缺 `Windowsfile/src/NetPanel.csproj`）；`flutter analyze` 0；`flutter test` 51/51（新增 `test/speedtest_test.dart` 7 条）；`python tools/check_versions.py --line ubuntu --tag v1.55.4` 通过。
- 真机已验（2026-12-25）：脚本包 1.56.0 更新 + 组件铺装 + 三板块各 1 条预设后端实测（见已知限制）。
- 仍待真机目视：客户端测速页界面、取消按钮、组件关闭/重装/旧脚本包状态卡。
