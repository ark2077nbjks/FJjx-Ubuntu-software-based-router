# 交接记录（当前状态）

更新：2026-12-07 18:30（第五次全线暂停；R2-1 网段探测与网卡类型已落盘并通过复核；今日各线暂停点见 `docs/RESUME-GUIDE.md` 顶部）。每个里程碑后由完成者更新对应行。**各线行的日期和内容新鲜度不一，读到「截至 12-0x」要先核对，以 `docs/RESUME-GUIDE.md` 顶部的 18:25 暂停点为准。**
读法：先读 `AGENTS.md`、`docs/PLAN.md` 和 `docs/RESUME-GUIDE.md`，再读 `docs/ARCHITECTURE.md` 与本文件。标「自报」的是代理自己的说法，未经独立核实。

## 0. OpenWrt Lite 适配（2026-12-19，Release `openwrt-lite-v0.3.1`）

- 新增目录 `openwrt-lite/`（仅新增，未改原 Ubuntu 后端与 Windows 面板）：面向小米 R4AC（`mipsel_24kc`，OpenWrt 25.12.6）的独立轻量后端/适配层，使用 `uci` / `nftables` / `procd` / `sysntpd` / UA2F / bitsrun，不依赖 systemd/NetworkManager/apt；不是 LuCI 插件。
- 深澜认证（0.2.0）：内置上游 bitsrun（BitSrunLoginGo v1.6.8 `linux_mipsle_softfloat`，gzip 3.1 MB，解压 9.4 MB 临时存 `/tmp`）；`/etc/init.d/grayrouter-srun` 值守 + `grayrouter-owrt srun status|check|set|login|auto on|off`；配置 `/etc/grayrouter-owrt/srun.yaml`（600，可复制原 Ubuntu `~/Config.yaml`）。自动模式仅在 router 模式 + WAN 有 IPv4 时每 60 秒检查 204 后按需登录；one-shot，不常驻 guardian。许可 AGPL-3.0（`licenses/BitSrunLoginGo-AGPL-3.0.txt`）。
- 填写助手（0.2.1）：路由器 `srun check`（首行机读 `CHECK ...` + 中文体检/建议，只读）；`srun set --domain D --username U --user-type T --password-stdin`（仅改 `form:` 字段，双引号 YAML 转义，旧文件备份 `srun.yaml.bak`，权限 600）；电脑侧 `openwrt-lite/tools/srun-setup.ps1`（PowerShell 5.1 + Windows OpenSSH：自动探测 `192.168.60.2`/`192.168.168.1`、显示体检、菜单选运营商、密码不回显、写入、router 模式测试登录/`--auto` 重试、询问开启 auto；非交互 `-Yes`）；`form_val` 支持双引号转义解析。
- 组件化与组件管理器（0.3.0）：程序拆为 `base` / `camo` / `srun` 三个组件；`install.sh --component all|camo|srun|base`、`uninstall.sh --component ... [--purge-config] [--force-all]`；总控新增 `component status|install|remove`（中文状态 + 机读 `COMPONENTS ...`；`remove srun` 默认保留 `srun.yaml`）；`camo`/`srun` 组件缺失时 `camo on`/状态命令给出中文提示；修正 3 处残留旧命令名。电脑侧新增 `tools/manage.ps1`（全中文菜单：伪装/深澜组件安装、卸载、填账号[运营商 1 移动/2 联通/3 电信/4 其他]、测试登录、自动认证开关、日志/诊断；`-Action` 非交互入口）+ 桌面 `组件管理器.cmd`；安装时打包上传到 `/tmp/gr-pkg` 调 `install.sh --component`，卸载直接调总控。
- 组件管理器系统检测修订（0.3.1）：`tools/manage.ps1` 的 `Find-Router` 改为读取 `/etc/openwrt_release` 并要求 `DISTRIB_ID='OpenWrt'`（不再只 `grep OpenWrt`），横幅新增 `系统: OpenWrt 25.12.6（r33311-981c978eff，mipsel_24kc）` 一行，目标有响应但非 OpenWrt 时拒绝操作并在错误提示第 4 条说明；探测命令用 `printf` 逗号分隔输出 `GR_OS=...`（规避 PowerShell 5.1 对 ssh 丢双引号）。实测：语法 0 错误，`-Action status` 横幅显示正确，伪造 `DISTRIB_ID='NotOpenWrt'` 验证拒绝分支；路由器端文件无改动；未接真实非 OpenWrt 设备做端到端验证。
- 已实现并实测（当前 AP `192.168.60.2/24`、未切 router）：UA2F 明文 HTTP REDIRECT 代理；nft TTL=128；nft 未分片 IPv4 随机 IPID；sysntpd NTP 服务器与 123/udp DNAT；HTTP Date 校时；`camo on/off/status/rules`；开机 init 恢复 nft 表（模拟验证）；`deploy.sh` 电脑侧一键部署；`bootstrap.sh` 路由器侧从 Release/局域网 HTTP 校验 sha256 后安装；srun 的二进制兼容、配置解析、失败路径（假门户 rc=1/6s）、临时文件清理、auto 服务启停与 watch 检测；0.2.1 的 `srun check`、`srun set`（含特殊字符假密码写入 + bitsrun 解析）、`srun-setup.ps1` 非交互 AP 模式全流程（测试后恢复模板、auto=off）；0.3.0 的 `component status`、`remove srun`（保留 yaml / `--purge-config` 删除）、`remove camo`（删 UA2F/表/恢复 NTP、`camo on` 拒绝）、通过 `manage.ps1 -Action install-srun/install-camo/camo-on/remove-srun/srun-fill` 重装与写假账号（显示运营商 中国电信 ctcc），测试后恢复模板（md5 一致）、auto=off、camo on，overlay 余 4.3 MB。
- 未实现：反 Flash Cookie（需 AC 抓包定向）；srun 注销、PPPoE、802.1X。
- 未真机验证：真实学校 srun 门户登录成功与自动重连；`router on/off/confirm`（改 LAN 为 192.168.168.1、180 秒自动回滚）、真实重启、router 模式下下游客户端端到端、上游 NTP 同步（当前 UDP 123 出站不可达，NTP 回复 `LI=3/Stratum=16` 未同步）；`srun-setup.ps1` 的 router 模式测试登录分支。
- 已知限制：UA2F 保持包长导致短 UA 截断；AP 桥接模式不经过本机 L3 规则，仅本机发起流量生效；下游需 router 模式；bitsrun 运行 RSS 约 8 MB + `/tmp` 9.4 MB，64 MB 设备只适合低频 one-shot；Windows 自带 ssh 要求私钥 ACL 仅当前用户（`icacls <key> /inheritance:r /grant:r <user>:F`）；`manage.ps1` 交互菜单未做人工逐项点击（安装/卸载/填账号/体检函数已 `-Action` 同路径实测）；`component install` 需要路由器本地已有安装包（电脑组件管理器会自动上传到 `/tmp/gr-pkg` 并在安装后删除）。
- 依赖：`libnetfilter-queue1` / `libnetfilter-conntrack3` / `libnfnetlink0` / `kmod-nf-conntrack-netlink` 已离线装入 R4AC；`openwrt-lite/deps/` 保留对应离线 APK（内核/R4AC 绑定）；`install.sh` 只保留最近 1 份安装备份。
- 发布：GitHub Release `openwrt-lite-v0.3.1`，资产 `grayrouter-openwrt-lite-0.3.1.tar.gz` + `.sha256`；旧版 `openwrt-lite-v0.3.0`、`v0.2.1`、`v0.2.0`、`v0.1.0` 保留；改前文档备份在 `tmp/backup-openwrt-lite-20261219-192900/`。

## 1. 基线

- 仓库基线（2026-12-07 18:30 核对）：分支 `main`，HEAD `9945f5d`「docs: PLAN 20.6 虚拟网卡处理策略」，冻结基线标签 `rc-baseline-20261206`（提交 d10c67b），**未推送**。工作树有约 63 个未提交文件（今日各线改动），**尚未做 1.52.0 保存点提交**：`.gitignore` 还没忽略 `tmp/`、测试项目 `bin/obj`、`*.pre-*`，修好前严禁 `git add -A`。不要回退任何提交。旧的 11-28 保存点 `e33f533` 与基线 `66f98da` 是历史记录。
- 软路由**不在线**，所有者要求不要连接。下面所有内容都没有在真机上验证过。
- `Windowsfile/src/MainWindow.xaml.cs`：约 7276 行（后端交接时的数字；LF 换行，用 PowerShell `Get-Content` 数会得到不同数字，别被口径差误导）。已交接给前端，后端不再改。

## 2. 各线状态

| 线 | 角色 | 已完成 | 进行中 | 下一步 |
|---|---|---|---|---|
| 界面设计 | UI 设计 | （2026-12-03 新增，v2 浅色稿，未目视、未经主人确认）M1 首次设置向导（`ui-design/v2/首次设置-浅色-v2.html`，含必填校验与三段式错误两态）；S6 救援卡片、M6 更新卡片（`ui-design/v2/系统-救援与更新-浅色-v2.html`，更新卡三部分分开、脚本包含预演结果）；源在 `v2/_src`（`p-wizard.*`、`p-system-rescue.*`），由 `build-v2-m.ps1` 生成；未改 `Windowsfile/`，未提交；2026-12-06 新出 `ui-design/旧窗口令牌化键值表-N4-2026-12-06.md`（DeployWindow.xaml / DiagnoseWindow.xaml 硬编码色与字号 → tokens 1.4 键；主色 #2F6FED 统一到 accent.fill #1F6FEB；字号 11/11.5/13.5/16/19 归并到 caption/body/subtitle/title），2026-12-07 新出 `ui-design/深色令牌补充-2026-12-06.md`（深色玻璃/标题栏正式值：glass.*、shell.micaFrom/micaTo、nav.*，正文对比度 ≥4.5:1），`tokens.json` 已升至 1.4.1 并补全 color.dark 缺失键，`ui-design/01-设计令牌.md` 顶部已插入 v1.4.1 改动表，`ui-design/v3-1.53.0-FlClash规格-2026-12-07.md` 已完整写出（一期令牌补键与卡片外壳规格、二期总览 2/4 列网格与三档密度版式，每页改动范围表标出只改外观不动 Services）；未改 `Windowsfile/`，未提交未推送；全体暂停，恢复点：等所有者恢复通知后，再继续按 N4 表监督前端对 DeployWindow/DiagnoseWindow 做令牌化并复核。12 页浅色稿 + 1 张状态稿（总览·恢复上网：外网异常 + 三段确认第 1 步）；总览/设备/流量 3 页深色稿（下阶段）；00 参考笔记（含第 13 节入口调研）、令牌、信息架构、组件规范、新增数据需求、WPF 备注；入口调整（看门狗/内存优化 → 系统；总览只留只读摘要 +「去处理」）；总览「恢复上网」快捷动作；D2 图标/布局调研已写 00 第 14–16 节（建议保留 Lucide，换库待所有者定）；D1-r v2 三页已改（精简、按钮两档、两端对齐、灵动岛、指示条滑动，规则在 03 第 17 节、WPF 做法在 06 第 14 节），所有者 12-02 已确认 v2 方向、图标保留 Lucide；D3 已做（玻璃只在外壳层、过程动画、A/B/C 确认分级，03 第 18 节、06 第 15 节、tokens 1.3 只加 glass.* 键）；D5 已出 9 页：网卡、校园网、诊断、日志、系统、无线、连接、测速、关于（12-02，v2 共 12 页浅色稿齐）；设备近 7 天按天流量：已按所有者决定改回 7 天柱状（2026-12-02），05 第 8 条改为 summary 每设备加 `days7`、旧稿与 v2 设备稿已重出；tokens 1.2：v2 稿 4 个散色（#FFE7C2/#F9D7D3/#98A2B3/#F4B4AE）已在 tokens.json，01 清单标「（新）」；2026-12-05 新增 `ui-design/实施后偏差-2026-12-05.md`（对照 `偏差前10-2026-12-04.md` 与 tokens 1.3 静态比对 Themes/Views：前 10 条未修 6、未做 1、待 B4 1、已按空态实现 1、待定 1；Tokens.Light.xaml 9 个键值与 tokens.json 1.3 不一致且注释仍写 v1.0；App.xaml:23-37 旧键仍在且 Views 大量引用；字号 10/11/11.5 低于 12，页标题 20 与 22 混用；圆角 10/15/11/3 不在令牌内）；2026-12-06 暂停收尾复跑 Debug build：0 错误 / 36 警告（工作树含前端外观修正；本轮未改源码） | 后端：`grayrouter-traffic.py` summary 加 `days7`（05 第 8 条） | D6 外观转交（先报总指挥，主人点头后才改 AGENTS.md「待启用」）。2026-12-04 补充：新增 `ui-design/v2/补充状态-v2.md`、`ui-design/v2/状态补充-浅色-v2.html`（截图 `v2-状态补充.png`）、`ui-design/偏差清单-向导与系统.md`、`ui-design/深色稿说明.md`、v2 深色 3 页（总览/设备/流量）；均未经主人确认，数值为建议值，未改 `Windowsfile/`；2026-12-06 暂停点：静态比对已交，未改源码，未提交未推送；主人已定字号＝页标题 28 / 正文 13 / 次级 22 / 小字 12（tokens 键名不变），外观转交暂缓、仍归前端设计师；恢复第一步＝先改 tokens 字号值，再重跑 `ui-design/实施后偏差-2026-12-05.md` 的比对（外观修正已落地，第二节表格会变），然后按该文第六节统一旧键 → 字号归并 → 补第 1/2/9 条与设备抽屉 → 补截图目视。 |
| 前端 | 前端设计师 | **文件已出**：R3-1..R3-10 逐项记录见 plan/reviews/2026-12-07-视觉-R3第三轮.md。**已接线**：校园网登录 AskB 默认取消且确认后才进网络门禁，注销 AskA 三段确认。**已 build**：Debug/Release 0 错误，各 30 个警告，bash tools/precheck.sh 通过。**已被复核测过**：路由排序源码、XAML XML 解析、git diff --check 通过。 | R3 源码项已处理，相关页面运行时外观未目视。未启动面板、操作窗口或截图。 | 获准恢复桌面复核后，目视检查本轮涉及页面及 1000×640 布局。 |
| 后端 | GPT代码 | S2/S3 文件已出并接入现有救援入口，历史假环境 22/22，当前 S3 修改未重新 build、测试或复核。B2 文件已有并已接线，历史单测 46/46，当前轮未重跑。R9 文件已出、restore 路径已接，build 未跑，假根复核 5/5。B4 文件已出、后端 DeviceService/RouterCtl/ctl/限速脚本已接，前端未接，build 未跑，兼容修订后的独立复核未完成。R1-b/R8 文件已出、导出恢复脚本内部已接，build 未跑，最新复核未闭环。B5 文件已出、ctl 已接、F9 未接，build 与审核未做。B6 窗口 SSID/LAN 默认留空，先读远端 config.env；空值由 install.sh 使用设备 MAC 后缀热点名和 LAN 自动选择。B7 文件已出、Script/Service 已接，UI 接线未核实，build 与审核未做。B8 八个 Service 文件已出，未核实接线，build 未跑。健康服务修复暂停，新增两项定向测试在旧实现下 0/2。M6 文件已出、后端 RouterCtl/ctl 已接、前端 VM 待接，build 与审核未做。M7/S5 文件已出并由 M6 路由接入，build 与审核未做。T2 文件已出，bash -n 曾通过，Windows 执行与审核未做。T4 基于冻结基线 d10c67b 重建 1.52.0-rc.1，含 rescue/、data/README.md 和 versions.json；仅执行 make_release.py 打包，未运行测试或解析器，独立复核待做。 【2026-12-07 事项 38 分类与网段门禁】 HardwareInterface=true 优先于隧道类型及名称标记判物理，保留 Tunnelvision 原测试期望并新增非硬件 Ethernet 的 Tunnel 名称反例。按总指挥追加要求显式排除 198.18.0.0/15、169.254.0.0/16，扫描 CIDR 限 /16 到 /30，补充 172.16/172.31 与单网卡链路本地边界用例，并记录多网卡跃点读取失败原因。原分类失败已复现，改后定向 28/28、全量 dotnet test 99/99，Debug 0 错误 4 警告、Release 0 错误 17 警告，三条最终命令退出码均为 0，日志在 tmp/adapter-kind-rules/。代码审核 17:47 独立门禁为 99/99，Debug/Release 均 0 错误，precheck 退出码 0，ctl 82/82，见 plan/reviews/2026-12-07-门禁.md。保留既有 SSH.NET NU1903 等警告，实际网卡与网段行为待真机验证。 【DPAPI 合并暂停恢复点 2026-12-07】主工作树已合入 DataMigration 旧密码 DPAPI 迁移、五条隔离合成回归及 Windows CI 入口，改前已复现四条迁移用例失败，收到恢复通知后核对差异并运行两个测试项目的 dotnet test 及 Debug、Release 构建，通过后通知总指挥、代码审核、后端脚本复核和安全复核。 | 未完成项为 B8 健康服务隔离修复、T4 RC 独立复核、DEPLOY 手册补充 B4/B5/R9/M6 操作说明、B4/B5/B6/B7/M6/M7/S5 的统一预检与独立复核、前端系统页消费 M6 契约。M5 Path 类型错误、解析器 stderr 隐藏及悬空提示已修；本轮未运行导入或回滚用例。 | 暂停恢复点见 plan/reviews/2026-12-04-GPT代码-暂停点.md。下次开工第一步：继续发布目录 SHA256SUMS 任务。先核对主树与 V2 工作树现状，再按原任务备份 tools/make_release.py 和届时最新的 docs/HANDOFF.md 到项目既有 E 盘备份目录；只改这两份文件，生成并打印覆盖 NetPanel.exe、versions.json、rescue/ 全部文件的清单，保留嵌入包哈希强校验顺序与失败行为，并按原要求静态复核。完成后通知 V2 负责人接续。release-test/NetPanel-1.52.0-rc.1 已生成，等待独立发布复核。M5 本轮已完成源码静态收尾，导入与回滚用例未运行。未提交、未推送、未连接软路由或 SSH，未清理备份。 本轮 2026-12-05：B5 fire() 现仅在回滚成功后删除状态与快照。失败会保留两者，写入 rollback_failed 状态及手动重试命令，并返回非零。按要求未测试。 本轮 2026-12-05：`tools/field-test.ps1` 中 Invoke-ApplyResult 的 catch 与第 4–6 项 if/elseif/else 分支已按复核报告所指位置调整为同行闭合结构。按要求未运行 PowerShell 解析或测试，解析结果待后续复核。 本轮 2026-12-05 S7 静态核对与修正：rollback 已识别 pre-rollback 时间戳；`救命(SSH)` 名称、SSH 离线说明及键盘显示器兜底已存在，命令路径指向安装软链；panic/set-band 改为读取 LAN_CON/LAN_IF，panic 缺项时停止并提示本机恢复；更新快照纳入脚本、Python、配置、UA3F 与 systemd unit/drop-in；活跃源码中的 grayrrouter 拼写已修正。按要求未运行任何测试、脚本或软路由命令。 本轮 2026-12-05 M5 静态收尾：导入器按 R1-b 的 intent.json 与 dnsmasq-shared.d/10-static-leases.conf 成员读取，经白名单校验，只写允许的目标配置；失败路径保留快照并尝试回滚；limits.conf 依当前导出白名单跳过。脚本由标准 grayrouter-* 安装通配符部署。未运行测试。 本轮 2026-12-05 T4：`make_release.py 1` 成功生成 `release-test/NetPanel-1.52.0-rc.1`，版本为面板 1.52.0-rc.1、嵌入脚本包 1.51.4。SHA256SUMS 的 1.51.4 值与归档计算值一致。未运行测试。发布包已静态核对含 exe、rescue/ 下五个救援文件、data/README.md 和 versions.json，未包含 bin/obj。另发现 `SystemViewModel.RescueFolderDisplay` 仍显示 `Windowsfile/rescue/`，而按钮回调打开 `<exe目录>/rescue`，显示文案与发布目录不一致，归前端线处理。 2026-12-06 暂停收尾：Debug build 退出码 0，0 错误、17 警告；未运行测试。恢复后先继续 B8 NetworkHealthService.ReadAsync 单项异常隔离，运行定向测试，再运行 tools/precheck.sh。未提交、未推送。 2026-12-06 G3/G5/G6 主工作树合并记录：根目录 `.editorconfig` 与 `.gitattributes` 已按主树现有规则保留并补齐编码约定，#32 仅覆盖 10 个活动源码 `.ps1`，归档 `ui-design/v2/_src/.bak_D1r_20261202/gen-tokens.ps1` 保持原样；`.github/workflows/ci.yml` 已含 dotnet build、dotnet test、bash tools/precheck.sh；B8 七个 Service 的调用点与 `B8ServiceCallpointTests.cs` 测试代码已在主树，测试、构建和 precheck 尚未运行。 2026-12-06 收尾：SU-1 改用程序集内嵌 deploy.zip 临时解包到 data/tmp，预演和版本读取后清理；field-test 编号静态统一，ID 1/2/3/7/8/9 为软路由脚本，ID 4/5/6/10 为 Windows，ID 5 收二级与三级恢复，离线 install.sh --verify 为 ID 9。1.51.4 的 SHA256SUMS 条目与归档哈希一致。RC.1 仍缺 grayrouter-rollback.sh 与 grayrouter-restore-scripts.sh，见第 6 节。 2026-12-06 export_layout.py：无既有脚本可备份；新增三种布局和 --import-data 六文件白名单。唯一自检为 python3 tools/export_layout.py --dry-run --import-data，stdout 仅列六个白名单文件名；目标根目录原已存在，三个布局目录前后均不存在，未生成 D: 目标文件。 【2026-12-07 阶段性收尾】主树 HEAD 为 962fb8b。Debug 构建 `dotnet build Windowsfile/src/NetPanel.csproj --configuration Debug --no-restore -v:minimal` 退出码 0、0 错误、2 条 SSH.NET NU1903 警告。发布目录 SHA256SUMS 仍进行中，本轮未修改 tools/make_release.py，停在该任务备份及源码写入前。V2 独立工作树尚未合入，定向 4/4、全量 60/60、WPF build 0 错误为协作者报告。此次未运行 dotnet test、precheck 或发布脚本，未提交、未推送、未连接软路由。文档改前备份：docs/HANDOFF.md.bak_wrapup_20261207_155033、CHANGELOG.md.bak_wrapup_20261207_155033、plan/reviews/2026-12-04-GPT代码-暂停点.md.bak_wrapup_20261207_155033。 2026-12-07 R2-1：统一扫描与网卡类型数据。`StatusGather.GetAdapterInventoryAsync` 返回全部可见/隐藏适配器及 Kind，`GetPhysicalAdaptersAsync` 仍只返回物理项；PowerShell 失败时按名称/描述标记回退。扫描只接受在线物理网卡、有 IPv4 默认网关及 RFC1918 IPv4，过滤回环、APIPA、198.18/15 和其他非私有地址；多候选按默认路由总跃点选择，无足够跃点信息时不猜。`LocalAdapterInfo` 与 `RouteNicRow` 已增加 Kind，虚拟/隧道网卡保持可见且不可启停；MainWindow 并发修改由前端应用补丁，见 `plan/wiring/nic-kind.md`。新增 FlClash 198.18.0.1、WLAN、断开以太网、多网关最低跃点、PowerShell 失败回退及 Kind 单测；按要求未运行测试或构建。路径及差异已静态核对，独立复核待做。 2026-12-07 SHA256SUMS LF 修复：仅将清单写入改为 `write_bytes(checksums.encode("utf-8"))`，哈希算法、文件名与双空格条目格式不变。改前备份：`tmp/backup-sha256sum-lf-20261207-164740/tools/make_release.py` 与 `tmp/backup-sha256sum-lf-20261207-164740/docs/HANDOFF.md`。在 Windows Python 3.12.10 假目录执行原清单代码块，先复现 3 行 CRLF；修复后实执行当前代码块得到 3 行 LF、CR=0、末尾 LF。GNU coreutils 8.32 的 `sha256sum -c SHA256SUMS` 三项 OK。命令：设置 `PYTHONDONTWRITEBYTECODE=1` 后运行 `python3 -B tmp/sha256sum-lf-check-20261207-164740/verify_manifest.py before` 与 `python3 -B tmp/sha256sum-lf-check-20261207-164740/verify_manifest.py after`；在 `tmp/sha256sum-lf-check-20261207-164740/after/` 执行 `sha256sum -c SHA256SUMS`。WSL 未安装发行版，GNU 校验在 Windows 执行。验证与备份工件均在项目 tmp。未运行测试、构建、预检、打包、导出或发布。 2026-12-07 交付目录个人标识清理已完成。改前已同目录备份 6 个目标文件并核对哈希。docs/PLAN.md、docs/RESUME-GUIDE.md 中的本机用户目录改为通用占位。tools/shellcheck-baseline.sh 使用脚本相对默认目录与 TMPDIR/TEMP，tools/export_layout.py 使用 NETPANEL_EXPORT_ROOT、NETPANEL_OLD_DATA_DIRECTORY，并排除 plan/reviews。4 份本地复核原件保留。临时源布局自检覆盖两个源代码副本，6 个文本命中为零，8 个复核记录路径未进入副本。bash tools/precheck.sh 退出码 0。正式交付目录尚未重建，导出器读取 HEAD，而本轮遵守不提交规则。campus.json 等数据文件未修改，未提交或推送。 |
| 审核 | 代码审核 | 基线审查；总览里程碑审查；ctl 加固复核；接手文档核对；**2026-12-01** 复核 GPT代码第二轮：R1/R2/R3/R5 复核通过，M2 后端+前端已接，R6 已核销；追加复核前端总览收尾：C6 默认取消/回车不误触/失败三段式通过，后台继续不碰已释放控件（RV-F1–RV-F4 建议改，见 `plan/reviews/`）；**2026-12-02 V1 复核**：B1/R2（`install.sh` -x→-f，ctl 71/71，回归测试可区分旧/新）通过；RV-F1、RV-F3 通过（无残留）；RV-F2/F4 复核通过；S6「异常/取消必释放」测试通过（dotnet test 15/15）；F10 导航改名/TrayIcon 移位通过；R9 只读评估已出（`plan/reviews/20261202-R9只读评估.md`） | **2026-12-03/04 独立基线复核**：`dotnet build -c Debug` 退出码 0、0 错误 / 4 警告（全为既有 NU1903 SSH.NET）；`dotnet test` 51/51 通过（含 B2 `CampusNetworkRulesTests`、S6 锁内核）；`bash -n` 64 个脚本 0 语法错；`tools/test-ctl-validate.sh` 80/80；`Ubuntuflie/bin`+`tools` 全部纯 LF（CRLF=0）；B5 `bash -n grayrroutter-guard.sh` rc=0、B7 `python3 -m py_compile` rc=0、B6 `bash -n install.sh`/`router-up.sh`/`router-down.sh` rc=0。**R9 白名单未实现**：`Ubuntuflie/bin/grayrouter-restore.sh:314-318` 仍整体 `cp -a dnsmasq-shared.d/.`，`dhcp-script`/`conf-file`/`log-facility` 注入仍成立 → 必须改。**阻断**：`Windowsfile/src/Views/ConnectionView.xaml.cs:30,37` 用 `RemoteConfig` 但缺 `using NetPanel.Services;`，Debug/Release 均编译失败，未修前不能出包 | R1-b/R8 本机实现与隔离测试完成，等待独立复验（80/80 早于最后两处脚本改动）；真机导出→恢复验收列入 T2。R9 白名单实现待 GPT；F6 日志页、R1-b/R8 的独立复核因工具通道中断未产出；V2–V4 按任务 handoff 复核；**2026-12-04 复核**：R9 白名单通过（假包 5/5：dhcp-script/conf-file/log-facility 各拒，合法包与旧包放行）；B4 上下行限速静态通过（DeviceService.cs:141-166，ctl.sh:301 映射 limit-set <ip> <down> <up>）；B5/B6/B7 bash -n 与 py_compile 通过；B2 单元测试受整体编译失败阻断；阻断：dotnet test 编译失败（NetPanel.Tests.csproj:26 引 CampusViewModel，缺 CampusService 与 NetworkGate.RunAsync）；前端 FirstRun 已出未接线、DataMigration 仅 Service 无 View、System 未交付，批量接线仅 Overview/Campus/Log 三个 Host。四态：R9/B4 已测通过；前端 8 页未接线未测；系统页/迁移页未交付；**2026-12-04 收尾**：预检复测通过（全量 EXIT 0；失败路径如实打印 `dotnet: command not found`），旧 `/tmp/precheck.out` 互踩已改为按 PID 的临时文件；`tools/make_release.py` 只读预审通过（产出 release-test/NetPanel-1.52.0-rc.N、救援工具同级、versions.json 面板 rc.N/脚本 1.51.4、不含 bin/obj、不碰桌面旧版）；已建 `plan/reviews/放行核对.md`（7 条全部未核）；全量 bash -n 68/68、test-ctl-validate 82/82、Debug 0 错误 17 警告；R9 假包 5/5、B4 双向限速静态通过、B5/B6/B7 通过；dotnet test 仍编译失败（NetPanel.Tests.csproj:26 引 CampusViewModel，缺 CampusService 与 NetworkGate.RunAsync）。**2026-12-05 复核**：新建 `plan/reviews/S7-救援链复核.md`（五种情形各有出路，逐条给文件:行）；填 `plan/reviews/放行核对.md`（7 条按现有证据先填、全部「未核」，冻结后复测改判）；预演证据 Debug 0 错误/19 警告、Release 0 错误/36 警告、test-ctl 82/82、dotnet test 56/56、precheck EXIT 0。**必改** S7-必改-1：`tools/make_release.py:100-101` 把救援工具放发布根，`SystemView.xaml.cs:51-57` 找同级 `rescue/`，发布包「打开救援工具文件夹」必失败。**如实报告** S7-如实报告-1：1.51.4 嵌入包不含 rollback/restore-scripts，rc.1 版本化脚本回退不成立。**2026-12-06 收尾（暂停）**：本线无写到一半的文件；未提交、未推送、未连软路由、未清理 .bak。恢复第一步：冻结后在 rc 发布构建上重跑 Debug/Release build+test-ctl+dotnet test+precheck，复核 S7-必改-1 修复并补打包冒烟，再把放行核对 7 条逐条改判。；**2026-12-06 收工**：预览成品已交付 D:/Users/adminzyfy/Desktop/Claudx net（1-源代码 1306 文件、2-GitHub source+release、3-本机使用含 exe/versions.json/rescue/data 六文件/使用说明.txt），rc.2 基于 main 提交 962fb8b；rc 预检与打包均改在基线工作树 connectinternetplan-baseline，主工作树不再构建；Debug build（基线 962fb8b）0 错误、全量 34 警告（含 wpftmp 重复 NU1903，增量口径 17）。下一步：明天先按 plan/reviews/放行核对.md 逐条核（冻结后），并继续待测清单 B 队列——dotnet test 编译阻断待修、B2 单测待补跑、B4 的 DeviceViewModel 接线后测真实调用；**2026-12-07 暂停恢复点**：门禁与网段探测复核已落盘（plan/reviews/2026-12-07-门禁.md、2026-12-07-网段探测复核.md）。当前阻断：AdapterKindRules.cs 把 tunnel 标记判断放在 hardwareInterface==true 之前，导致 AdapterKindRulesTests 1 例失败（Expected 物理 / Actual 隧道），dotnet test 88/89；Debug/Release build 0 错误、precheck 0、test-ctl 82/82。恢复后第一步：确认 GPT代码 修好该优先顺序（hardwareInterface==true 优先，仅 null 用名称/描述回退），再重跑 Debug+Release+precheck+dotnet test+test-ctl 并追加「门禁全绿+时间点」。未提交、未推送、未连软路由、未清理备份 |
| 前端复核 | 前端复核 | 四态（截至 2026-12-06 暂停）：文件已出＝复核记录 `plan/reviews/2026-12-04-前端复核.md`（前端-0～19）与 `plan/reviews/T1-桌面自检.md`；已接线＝A 队列 Traffic、Campus、Diagnose、Wireless、LocalAdapters、FirstRun、System、SpeedTest、About、Connection 共 10 页＋DataMigration 服务级，总览/灵动岛此前里程碑已复核；已 build＝2026-12-06 暂停时 `dotnet build -c Debug` 退出码 0、0 错误 / 4 警告（NU1903×2，增量构建；停写前前端-19 记录 `-p:NoAdmin` Debug 0 错误 / 18 警告）；已被复核测过＝上述页面 View/VM 配对、`#if DEBUG` 设计时入口、绑定根、资源键静态复核通过。T1 逐页＝2026-12-05 23:13 修复后重跑，12 个导航页全部能打开并渲染（截图 `T1-shots/03`～`14`），前端-13 关闭。 | 无在写文件。前端-19 已由前端修复并复测通过（`plan/reviews/2026-12-06-前端复核.md`：12 页可开、诊断页不再弹「出错了」）。【2026-12-07 阶段性收工】本会话无在写文件；复核 `dotnet build Windowsfile/src/NetPanel.csproj -c Debug` 退出码 0、0 错误 / 4 警告（NU1903×2，增量构建）。网卡远端线路收口（A 队列第 14 项）复核未开始。视觉终审 道1～道4 由前端设计师落盘（Themes/App/MainWindow/Overview/Traffic/LocalAdapters），未做统一 build；待前端复核按 `视觉终审-待办.md` 第 2 步重拍浅/深/1000×640 三套截图复核。 | 【2026-12-07 全体暂停】本会话无在写文件，停在已保存状态；恢复点：等所有者恢复通知后按下列继续，A 队列第 14 项（网卡远端线路收口，plan/wiring/nic.md）复核尚未开始。恢复点/明天第一步：1) 视觉终审道1～道4 完成后，按 `plan/reviews/视觉终审-待办.md` 第 2 步重拍浅色/深色/1000×640 三套截图并逐页复核（模型不能读图，截图交所有者把关）；2) 按 `plan/reviews/待测清单.md` A 队列第 14 项与 `plan/wiring/nic.md` 复核网卡远端线路收口（不发真命令、不连真机）。只读不改源码，不提交、不推送、不连软路由、不清理 .bak。 |
| 安全复核 | 安全复核 | R1-b/R8、B4 脚本与 ctl、B5 失败回滚已有通过记录。12-07 主项目 Debug 构建通过，0 错误、2 条既有 NU1903 警告。 | 已暂停，无源码改动进行中。B4 专项 C# 行为、T2、S3 主流程、M6/M7 行为、S5 归档假根复测未完成。 | 下次先用 Windows PowerShell 5.1 只解析 tools/field-test.ps1，再补 S3 假环境主流程。详见 plan/reviews/2026-12-07-安全复核.md。 已暂停。收到恢复通知后，先确认 DataMigration 修复已合入主工作树，再用合成数据核查明文清除、原子写入失败及备份残留。 |
| 后端脚本复核 | 后端脚本复核 | 四态（截至 12-07 阶段性收尾）：记录文件已出（`plan/reviews/2026-12-04-后端脚本复核.md`、并入 `plan/reviews/2026-12-06-后端脚本复核.md`）；复核只读，不接线源码；Debug build（增量）0 错误 / 4 警告（既有 NU1903 SSH.NET）；`dotnet test` 56/56 已通过（2026-12-04 22:27，12-06 复跑确认）；`bash tools/precheck.sh` EXIT 0「预检通过：可以交复核」；B6/B7 已通过，B2 四条路径静态通过；S7 `rollback_snapshots` 只认 `scripts-<版本>` 与 `scripts-<时间>_pre-{install,update-N}` 两类文件名。 | 无写到一半的文件，无在跑测试。未完成：B4 三处兼容修订（旧 `lease-set` 参数、旧 `limit-set` IP+速率、`SetStaticIpAsync` 后 `lease-apply`）的假环境复测；数据迁移失败回滚的安全面二次核对；M6 Updater.cs 逐行审阅；M6 SystemUpdateService.cs 两项已记问题（ApplyScriptPackAsync 干跑却写版本标记；FindChangedScriptFilesAsync 13 个非 grayrouter- 前缀脚本误报）仅记文件:行与改法，未由本线修改（只读）。T4 rc.1 独立发布复核归代码审核。 | 下次开工第一步：复跑 `dotnet test Windowsfile/tests/NetPanel.Tests`（应 56/56），据实更新 `plan/reviews/待测清单.md` 的 dotnet test 一项；随后按 B 队列补 B4 兼容三修订的假环境验证。B6/B7 两条 nit（DeployWindow 旧默认值、`days7` 与 PLAN 旧 `daily` 命名）等后端/所有者定口径。不连软路由、不真跑救援工具、不改源码、不提交不推送、不清理 `.bak`。2026-12-07 恢复点：G6/B8 七项服务与 DataMigration 只读复核已写入 plan/reviews/2026-12-07-G6复核.md，dotnet test 98/98 通过，已抄送总指挥克劳德（messageId=msg_62665f24c956）。等待恢复通知后再继续 B 队列工作（B4 三处兼容修订假环境验证等）。 |
| 协调 | 总指挥克劳德 | 12-07：定 1.52.0 首版流程（PLAN 20.5）、网卡/扫描策略（20.6）、目录约定（ARCHITECTURE §7）；派并跟踪各线；亲自看图做视觉终审（R2/R3 共 10 张，记录在 `plan/reviews/视觉终审-待办.md` 第三轮）；维护 `docs/RESUME-GUIDE.md`、`docs/README.md`、`plan/reviews/待决.md`。 | 第五次全线暂停（所有者要求）。未提交、未推送。 | 恢复按 RESUME-GUIDE 顶部「恢复后按此顺序」：核对停写 → 修 `.gitignore` → DataMigration 5 项 → 界面 R4/R4b → 视觉终审 → 提交与打包。 |

### 2.1 各线 12-07 18:30 最新状态（总指挥依据各线记录与自己核对的事实代补；与上表冲突时以本节为准）

上表里 UI设计、代码审核、前端复核等行停在 12-01 到 12-06，原因是各线按规则只写自己的行、而全线暂停前没来得及补。下面是 12-07 当天的事实，来源都在 `plan/reviews/`，未逐项重做的标「自报」。

| 线 | 12-07 最新事实 | 来源 | 未完成/待核 |
|---|---|---|---|
| UI设计 | 出了 1.53.0 FlClash 风格规格 `ui-design/v3-1.53.0-FlClash规格-2026-12-07.md`（17:43，只出文档，未实现，总指挥未逐条核对）；此前有 `v3-一期令牌与卡片规格.md`。令牌仍是 1.4.1 | `ui-design/` | 1.52.0 之后才实现 |
| 前端设计师 | **文件已出**：R3-1..R3-10 逐项结果见本轮记录。**已接线**：校园网登录先 AskB，注销保留 AskA。**已 build**：Debug/Release 0 错误，各 30 个警告，`bash tools/precheck.sh` 通过。**已被复核测过**：XAML XML 解析、路由排序源码、`git diff --check` 均通过。 | `plan/reviews/2026-12-07-视觉-R3第三轮.md`、`plan/reviews/视觉终审-待办.md` 第三轮 | 未目视相关页面与 1000×640 窗口，遵守未启动面板、不操作窗口、不截图要求 |
| GPT代码 | 文件已出：`.gitignore`、`Windowsfile/src/Services/DataMigration.cs`、`Windowsfile/tests/CampusDataSecurity.Tests/`、`tmp/test-rescue.ps1`；已接线：保留 `DataMigration.MigrateAsync` 既有入口，测试项目链接主源码，既有密文同时校验解密值与旧密码，救援测试入口未改；已 build：Debug/Release 主项目均 0 错误，保留既有 SSH.NET NU1903 等警告；已被复核测过：`NetPanel.Tests` 99/99、`CampusDataSecurity.Tests` 12/12、PowerShell 解析 0 错误，`.gitignore` 目标路径与功能脚本跟踪状态已核对，五项 DataMigration 已完成只读自查。改前备份均在主树 `tmp/backup-*`，未读真实 campus.json。 | 主工作树源码、合成测试与脚本检查输出；备份路径见 `tmp/backup-*` | 安全复核会话未返回结论，本线已在主工作树完成五项只读自查并回报总指挥；本线不提交、不推送。恢复点：独立安全复核可用后确认结论，再由总指挥继续 R4/R4b。
| 代码审核 | 门禁记录 `plan/reviews/2026-12-07-门禁.md`：16:45 86/86 全绿（已作废）→ 17:13 88/89（AdapterKindRules 失败）→ 17:40 98/98 全绿 → **17:47 全绿：Debug/Release 0 错误、precheck 0、test-ctl 82/82、dotnet test 99/99**；之后代码有改动，已过期 | 同上 | 恢复后重跑 |
| 后端脚本复核 | 复核 SHA256SUMS（发现 CRLF，已修）、网段探测六点（通过）、G6 七服务（有调用点通过）；指出主工作树当时缺迁移 | `2026-12-06-后端脚本复核.md` 第 11 节、`2026-12-07-G6复核.md` | 迁移合并后复核 |
| 安全复核 | `2026-12-07-交付目录安全核查.md`：14 个个人标识文件已清理并复扫；campus.json 为 DPAPI 密文，原「明文」判定已撤回；DataMigration 5 个必须修（在 seasnake 工作树报告） | 同上 | 5 项修复后在主工作树重核 |
| 前端复核 | **该 bot 已被所有者停用（12-07 18:26），记忆已删，bot 本身待所有者在 Orca 删除**。当天做了 R2/R3 重拍（图在 `plan/reviews/R2重拍shots-20261207/`、`R3重拍shots-20261207/`）；10 页点扫第一轮造成桌面空「新建文件夹」、校园网「登录」无确认被点 | `2026-12-07-前端复核.md` | 点扫与重拍改由新建 bot 做，见 `plan/reviews/待决.md` Q1 |
| 协调 | 见上表协调行 | — | — |



- **当前进度**：总览、设备、日志页已有成果均保留。本轮只读核对网卡页与设计稿、创建 `.bak_f6nic_20261202_220408_383` 备份，没有新增/修改源码或测试，也没有迁移网卡页。网卡稿静态参考 `ui-design/v2/网卡-浅色-v2.html`、`ui-design/v2/网卡-v2.md`、`ui-design/v2/v2-网卡.png`；实际程序未目视，视觉状态为「未目视」。
- **入口位置**：`MainWindow.xaml` 的网卡 `TabItem` 在约 1320 行，本机网卡卡片仍用 `PanelNics`/`OnRefreshNics`；`MainWindow.xaml.cs` 的本机列表链为 `RefreshNicsAsync`（5538）→`BuildNicRows`（5547）→`ToggleAdapterAsync`（5739）。当前没有 `OnToggleNic` 方法，禁用入口实际经动态行按钮调用 `ToggleAdapterAsync(name, false)`。
- **C1**：`CanReachInternetVia`（4126）通过同步 `RunTool` 暂时添加/删除测试路由并做 TCP 探测；`OnApplySplitRoute`（4830）在 UI 线程直接调用它两次（4878、4880）。应移到可取消的后台执行路径，并保留 finally 删除临时路由及失败检查。
- **C2**：`OnResetRoutes`（5107）在 UI 线程调用 `LoadRouteDivState`（4620）、`File.Exists`、`RunToolOk("netsh", "-f ...")`、`SoftResetNetwork`（4391）和删除守卫任务；`RestoreFromState` 分支已有 `Task.Run`。恢复时把其余同步文件/外部命令工作移出 UI，并保留当前的状态文件/快照/基础重置恢复顺序。
- **C3**：`OnApplySplitRoute` 与 `OnResetRoutes` 是 `async void`，当前有 `try/finally` 但没有覆盖整段操作的 `catch`。应补异常记录和三段式失败提示，确保 `_netBusy`/按钮在 finally 复位。
- **禁用网卡**：`AdapterOps.SetEnabledAsync(name, enable)` 当前在 `AdapterOps.cs`，尚未接收 `CancellationToken`；禁用前目前是双按钮 `MessageBox.YesNo`，没有 `NetworkGate.RunAsync`。恢复时按 03 §18 改为 A 类三段确认并走全局锁；任务明确的 A 类例子是禁用网卡。
- **可复用依赖**：`StatusGather.GetPhysicalAdaptersAsync(CancellationToken)` 已支持取消；`Proc.CmdAsync` 支持超时与令牌；`AdapterOps` 负责启停；`DangerConfirm.RunAAsync` 与 `NetworkGate.RunAsync` 已存在。恢复时先从这些入口提取本机网卡列表 View/VM/Service，不复制另一套进程执行器，不改变现有分流快照与回滚算法。
- **本轮验证**：`dotnet build Windowsfile/src/NetPanel.csproj --configuration Debug` 成功，0 错误、4 个既有 NU1903 警告；`dotnet test Windowsfile/tests/NetPanel.Tests --configuration Debug` 24/24。Release 本轮未重跑；上一轮日志页里程碑记录 Release build 0 错误、tests 24/24。本轮未连接软路由/真机，未提交/推送。
- **恢复步骤**：保留当前共享工作树与已有未提交改动，不要把备份自动覆盖回去。先检查 `git status --short`，从 `MainWindow.xaml:1320`、`MainWindow.xaml.cs:4126/4830/5107/5538/5547/5739` 和 `Services/AdapterOps.cs` 接续；先迁出本机网卡卡片，按取消令牌和三段失败状态接好扫描，再处理 C1/C2/C3 与禁用操作；每页 Debug/Release build 与全量 test 后更新 HANDOFF、CHANGELOG、ARCHITECTURE。待网卡页完成后顺序是校园网→诊断→系统→无线→连接→测速→关于，流量页不在本轮要求的后续顺序内。
- **备份范围**：`Windowsfile/src/MainWindow.xaml`、`MainWindow.xaml.cs`、`Services/AdapterOps.cs`、`迁移清单.md`、测试 `.csproj`/`OverviewServiceTestStubs.cs`，以及 `docs/HANDOFF.md`、`docs/ARCHITECTURE.md`、`CHANGELOG.md`；同目录备份后缀为 `.bak_f6nic_20261202_220408_383`。
### R1-b/R8 当前状态（2026-12-03，待独立审核）

- 工作区仍为 E:/Ai laptop work/Orca workplace/ruanluyou/connectinternetplan，HEAD 25c5ae2；保留工作区内并行未提交改动。
- 本批已有文件备份（同目录）：Ubuntuflie/bin/grayrouter-configbackup.sh.bak_R1bR8_resume_20261202_211257、Ubuntuflie/bin/grayrouter-restore.sh.bak_R1bR8_resume_20261202_211257、Ubuntuflie/install.sh.bak_R1bR8_resume_20261202_211257、tools/test-ctl-validate.sh.bak_R1bR8_resume_20261202_211257、docs/HANDOFF.md.bak_R1bR8_resume_20261202_211257、CHANGELOG.md.bak_R1bR8_resume_20261202_211257。
- 已验证基线（发生在最后一轮改动前）：bash tools/test-ctl-validate.sh 退出码 0，80/80；dotnet build Windowsfile/src/NetPanel.csproj 退出码 0、0 错误、4 条既有 SSH.NET NU1903 警告；dotnet test Windowsfile/tests/NetPanel.Tests 退出码 0、24/24。脚本语法检查在最后新增 readlink -f 和安装目录 track_dir 后未复跑，以上测试数不能作为最后工作树的最终通过声明。
- 未完成验证：恢复 Ubuntuflie/bin/grayrouter-configbackup.sh 与 grayrouter-restore.sh 最近改动后，逐个运行五个 shell 文件的 bash -n，再运行 bash tools/test-ctl-validate.sh、dotnet build/test 并记录最新结果。ctl 集成用例目前走脚本源码路径，尚未验证实际 /usr/local/bin 兼容符号链接入口。
- 已修复测试根模式下把 getent 家目录直接拼到假根目录的路径逃逸。独立复核发现原拒绝用例指向的根外目录实际不存在，本轮改为假根的已存在兄弟目录，并要求输出匹配「超出临时根目录」。
- R8 集成夹具从 configbackup 实际输出中解析 bundle 路径，确认其规范化路径位于临时根内；save/export/restore 经 fake `/usr/local/bin` 符号链接入口执行，脚本与共用路径清单位于 fake `/opt/grayrouter/bin`。独立复核发现默认 MSYS 会将 `ln -s` 降级为普通文件，本轮固定 `MSYS=winsymlinks:lnk` 并断言入口为符号链接。
- 审核代理本轮实测：默认环境全量脚本首个 R1-b 保存用例失败；设置 MSYS 符号链接模式后 R1-b/R8 用例全部通过，但全量脚本仍有一个 `limit-set valid IP` 失败，属于 ctl 参数格式与另一条线测试不一致，不在本任务范围内。本轮遵守当前 no-testing 约束，没有运行测试或构建；已请审核代理对修订后的夹具复验并给出明确结论。明确通过前不算完成。真机导出→恢复由 T2 验收；未开始 R9。不得连接软路由、提交或推送。

## 3. 未关闭的审核意见

全文在协调者工作区 `plan/reviews/`（不在本仓库，见 `AGENTS.md`）。摘要：

| 编号 | 内容 | 归属 | 状态 |
|---|---|---|---|
| R1 | `restore.sh` 仍复制包内整个 `etc-grayrouter/`，`wanfail.env`、`config.env` 被 root 读取执行 | 后端 | 临时树隔离测试 80/80 曾通过（待复验与独立审核）：归档里的 `ctl.conf`、`*.env`、`cron.conf`、`limits.conf` 不恢复，现有值保留；生成区域按意图白名单处理，旧包逐项跳过。其后修改脚本真实路径解析及安装目录卸载登记，尚无新验证证据。未做软路由真机验证 |
| R2 | `install.sh` 曾以 `-x` 跳过 Git 模式 100644 的 `install-extras.sh`；其余 tmpfiles / 看门狗权限修复见 N1 | 后端 | 代码审核通过并已合入主工作区（2026-12-02）：安装器改用 `-f`；非执行位回归测试 71/71，相关 `bash -n` 通过；`dotnet build` 0 错误，首次完整构建 34 个警告（含 NU1903、CS8625/CS8321/CS8601/CS8602/CS8604/CS0414、WFO0003）；`dotnet test` 16/16。未连接软路由，未做真机安装 |
| R3 | 面板内嵌的 systemd 单元是旧版，缺 `StartLimitIntervalSec=0` | 后端 | 复核通过（2026-12-01）：`.service`/`.path`/tmpfiles 均改为嵌入资源，DLL 中可见 `StartLimitIntervalSec=0` |
| R5 | `valid_iface_list` 未加引号，glob 展开后放行 | 后端 | 复核通过（2026-12-01）：改为 `read -r -a` + 引号循环，`wans ????`/`wans *`/`prio ????` 实测被拒 |
| R6 | `AsyncCommand` 静态订阅 `CommandManager.RequerySuggested` 未退订 | 前端 | 已复核关闭（2026-12-01）：`AsyncCommand.cs` 已移除静态订阅 |
| M2 剩余 | `OverviewViewModel`、`MainWindow` 仍传 `CancellationToken.None`；`StatusGather` 的 catch 吞取消异常 | 后端/前端 | 已复核关闭（2026-12-01）：`Proc`/`StatusGather` 透传 ct、取消时 Kill 并重抛；`OverviewViewModel` 用生命周期令牌建 linked token，`MainWindow` `Closed` 取消 |
| C1、C2、C3、C6 | UI 线程跑 `CanReachInternetVia`、`OnResetRoutes` 直接 `netsh`；`async void` 无兜底；危险操作默认「是」 | 前端 | 2026-12-02 更新：C6 已复核关闭；RV-F1（恢复上网单道三段确认 + `_rescuing` 到执行结束才复位 + 完成/失败提示）、RV-F2（对话框关窗不写控件）、RV-F3（模式卡 `_modeBusy` 防重入 + 整段 try/catch）、RV-F4（去诊断先关窗）均已落地；剩余 A 类 handler 已升级三段确认并走 `NetworkGate.RunAsync`（清单 §14 除 restore-scripts 入口未定位外已完成）。C1/C2（`CanReachInternetVia`、`OnResetRoutes` 的 UI 线程 netsh）随网卡页迁移处理，C3 同类待随页迁移；`_netBusy` 仍为本地防重入，未并入全局锁；2026-12-02 V1 复核：M1 一键部署已包进 `NetworkGate.RunAsync`，M2 把拿锁/执行/finally 释放收进 `NetworkGateCore.RunAsync` 并补异常/取消必释放测试（`dotnet test` 16/16）；复审后再把 `onEntered` 回调移进 try 第一行（回调异常也释放）并加 1 条测试；`Services/Diagnose.cs:104/253/306` 三处用户可见「状态」文案属后端文件，未动，交 GPT代码 一并改「总览」 |
| R8 | `configbackup` 导出包（`etc/grayrouter`、`manifest.json`）与 `restore.sh` 白名单（`./etc-grayrouter`）格式不匹配，导出后恢复很可能被拒 | 后端 | 独立复核确认导出路径实现逻辑通过，指出测试夹具在 MSYS 下可能把 `ln -s` 降级成普通文件，且根外拒绝用例的目标目录不存在。本轮已固定 MSYS 符号链接类型并加 `[ -L ]` 断言；根外目录改为假根的已存在兄弟目录，且必须匹配「超出临时根目录」错误。已请审核代理复验，明确通过前不算完成；真机验收列入 T2 |
| R9 | restore 的 `dnsmasq-shared.d` 里 `dhcp-script` 注入风险 | 后端 | 待改 |
| 文档 | `ARCHITECTURE.md` 写「取消令牌一路传到 Proc 和 SSH」「总览 View/ViewModel 通过审核」，代码审核认为是目标未达成；`RouterCtl.cs` 的 `.service/.path` 同源也要核对 | 协调 | 待核对后改 |
| 其他 | `RouterCtl.cs:191-192` echo 单引号拼接可逃逸；`SplitCidrs` 不切 `\n`；restore 链接检查放行 FIFO/设备文件 | 后端 | 待改 |

## 4. 需要真机验证的项（软路由上线前全部未验证）

1. ctl 请求文件改 660 后，面板登录账号能否写入、命令是否仍可用。
2. ctl 加固后各命令正常放行、攻击输入被拒（本机假输入已测，真机未测）。
3. 第六道验证门（外网连通加 DNS 解析）。
4. `一键恢复网络.bat`。
5. 二级恢复（json 丢了用 netsh 快照回放）、三级恢复（软重置）。
6. 计划任务自愈。
7. 验证门失败分支（自动回滚是否真生效）。
8. `rescue`、`panic`、`restore-scripts` 各跑一次。
9. 离线时 `install.sh` 里 curl 自检失败的表现。
10. 新总览页在真实数据下的显示。

## 5. 所有者已做的决定

- 深色主题本期不做，只做浅色，深色下阶段；令牌的深色那套保留。
- 看门狗安装和内存优化挪到系统页；重启 AP 和模式切换留在总览；「恢复上网」放总览健康条旁，确认对话框默认「取消」。
- 设备近 7 天按天流量：所有者最终决定改 `grayrouter-traffic.py` 做 7 天柱状（覆盖此前降级为 30 天合计的决定）。
- SSH.NET 暂不升级，软路由上线再说。
- 测试项目允许 xUnit 三个包，仅限测试项目。
- 通用化：不写死个人信息，靠自动检测，检测不到给三段式提示。范围定为 A 类（备份账号、看门狗连接名、WAN fail 回退、校园网识别）加 B 类（安装默认值），C 类注释示例和 D 类公共探测地址不做。
- 发布自包含版，不动桌面上的旧版，放单独文件夹；时机是总览和设备页迁完并过审核之后。

### 5.0 2026-11-28 其他决定

- 视觉对齐：截图先标「未目视」，后补；`MainWindow.xaml`、`DeployWindow.xaml` 等窗口 `.xaml` 随 `Themes/`、`Views/` 在 v2 后一起转 UI 设计；`Themes/` 整体在 v2 后转交，转交前前端先把通用模板做在 `Themes/Styles.xaml`。
- tokens v1.1 做不到「键名不变只改值」：新增键照清单加，删改键名（如 motion 的 fast/base/slow 换成 hover/state/enter）须在清单标注并先通知实现方。规则文字尚未改进 `AGENTS.md`，待所有者同意。
- 收进 tokens 1.2 之前，前端不要照 v2 稿里的 `#FFE7C2`、`#F9D7D3`、`#98A2B3`、`#F4B4AE` 实现。
- 参考成熟项目只借鉴思路，不拷代码（LuCI 等为 GPL）。

### 5.1 视觉重做与视觉对齐（2026-11-28 新增）

- 所有者看过现有设计稿，认为整体风格不行，要求：有对比；悬停、点击、点击后都有明确反应；考虑成熟 UI 的防卡死（执行中态、可取消、超时、骨架或占位、刷新保留旧数据、数据过期标记、长表分页或虚拟化、危险操作默认取消、软路由不在线时整页降级）。
- UI 设计正在做 v2：先出总览、设备、流量三页，放 `ui-design/v2/`，旧稿保留。**等所有者确认方向后**才铺其余 9 页。
- 所有者同意：v2 方向确认后，`Themes/` 和 `Views/*.xaml` 的归属从前端转给 UI 设计，ViewModel、接线、Service 对接仍归前端。转交要同时更新 `AGENTS.md` 文件归属表（已写好，标「待启用」）。
- 视觉对齐规则见 `AGENTS.md`「视觉对齐」：令牌单一来源、每页做设计稿对照加截图、设计方复核后才算完成。

## 6. 已知问题

- 版本现状：`Ubuntuflie/VERSION` = 1.52.0，发布面板嵌入脚本包 1.51.4；`Ubuntuflie/` 旧 zip 1.51.2~1.51.7 保留，留待 PLAN 20 的 G4 清理（经所有者同意才删）。
- 重建后的 RC.1 仍嵌入 `GrayRouter-1.51.4.zip`，不含 `grayrouter-rollback.sh` 和 `grayrouter-restore-scripts.sh`，因此版本化脚本回退不可用；新版救援脚本将在复核通过后按既定安排另做 1.52.x 脚本包，不阻塞 rc.1。
- 本机没有 shellcheck，`tools/shellcheck-baseline.sh` 无法当作已通过。
- `tmp/` 已于 2026-12-02 清理，两份代理报告移到 `plan/reports/`。
- 保存点 `e33f533` 只在本地，未推送。推送：所有者的 `推送代码到GitHub.bat` 指向桌面仓库，不是本工作区仓库。推送前先决定推哪一份。
- 对外：GitHub 远端 `ark2077nbjks/FJjx-Ubuntu-software-based-router`。

## 7. 接手检查清单（新代理第一次进来）

1. 读 `AGENTS.md`、`docs/ARCHITECTURE.md`、本文件。
2. 跑 `dotnet build Windowsfile/src/NetPanel.csproj` 和 `dotnet test Windowsfile/tests/NetPanel.Tests`，确认基线是绿的，记下警告数。
3. 看 `git status`，认出哪些是别人的未提交改动，不要碰。
4. 在第 2 节找到自己的线，只改自己的文件范围。
5. 动手前给出一页方案，等所有者同意。
6. 做完更新第 2、3 节，并在 `CHANGELOG.md` 追加。
7. 改界面的，完成后做 `AGENTS.md`「视觉对齐」的对照，别只看编译通过。
## 8. 2026-12-07 网段探测与发布校验

- V2：已接入物理 IPv4 网段筛选，优先默认路由物理网卡并排除 FlClash、TUN 和虚拟网卡；既有三段式失败提示保留。新增 4 条选择器测试，未运行。
- 发布：	ools/make_release.py 为包内全部普通文件生成包内相对路径的 SHA256SUMS，排除清单自身并打印清单；嵌入包哈希校验顺序保留。
- 备份：	mp/backup-v2-scan-subnet-20261207-155426/；4 个既有目标文件已通过 SHA256 核对，两个新增文件在主树原先不存在。
- 静态复核：核对差异和文件范围；按要求未运行 build、test、precheck 或发布脚本，未提交或推送。
