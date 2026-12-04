# 现在到哪（一页纸）

更新：2026-12-04 00:25，由协调者（总指挥克劳德）维护，别的代理不改。本次为**全线暂停**（所有者关机），保存点提交 `f84d685`（分支 `main`，未推送）。详细状态看 `docs/HANDOFF.md` 第 2 节，任务看 `docs/PLAN.md`，规则看 `AGENTS.md`。

## 暂停时的真实状态
- 所有 bot 和子代理已停，无写到一半的文件。`dotnet build` 0 错误（暂停前前端补了 `ConnectionView.xaml.cs` 缺的 `using NetPanel.Services;`），`tools/test-ctl-validate.sh` 82/82。
- 全部在本地，**未推送、未连软路由、未做真机验证**。`tmp/` 与测试项目 `bin/obj` 未提交。备份 `.bak` 约 180 个未清理。

## 能看什么、在哪里看
- **设计稿（最直观）**：`ui-design/v2/` 下 14 个 HTML 加 13 张 PNG，浏览器双击即可，点按钮能看灵动岛和三段确认。总览是 `总览-浅色-v2.html`，另有 `首次设置-浅色-v2.html`、`系统-救援与更新-浅色-v2.html`。这是**设计目标，不是已实现程序**。
- **新版调试版程序**：`Windowsfile/src/bin/Debug/net10.0-windows/NetPanel.exe`（00:13 编出）。能看到总览、日志、设备扫描列表。**没有人运行过它，不保证能启动，视觉从未目视。**
- `Windowsfile/NetPanel.exe`（10 月 30 日）是旧版，不是这一轮成果。

## 四态（做完才算）
| 项 | 文件已出 | 已接线 | 已 build | 已被代码审核测过 |
|---|---|---|---|---|
| 总览、日志、设备扫描列表 | 是 | 是 | 是 | 是 |
| 流量、校园网、诊断、无线、连接、测速、关于、网卡与分流（View+ViewModel） | 是 | **否** | 是（0 错误） | **否** |
| 系统页、首次设置向导、数据迁移 | **否** | 否 | 否 | 否 |
| 后端脚本（除 R9） | 是 | 是 | 语法通过 | 是（bash -n、82 项） |
| R9 dnsmasq 白名单 | 否（`grayrouter-restore.sh:314-318` 仍整体 `cp -a`） | 否 | 否 | 否 |
| B4 设备动作真实实现 | 刚落盘 `DeviceService.cs` | 否 | 是 | 否 |
| B8、M5、M6、M7、T1、T2、T4 | 否 | 否 | 否 | 否 |

## 已定的关键决定（不要再问所有者）
v2 方向已确认，图标保留 Lucide；数据不复制，所有者手动填；旧版桌面目录只读保留；外观先不转 UI设计；真机测试所有者亲自做；GPT代码不做测试，测试归代码审核；发布版本 1.52.0；推送以本工作区为准；保存点提交已做，备份清理要先列清单给所有者看。

## 红线
不在本机运行救援工具；不连软路由；不推送；文档日志里不出现密码密钥个人地址；改前备份；各 bot 只写自己的文档部分。

## 恢复时的第一步（按顺序）
1. 前端设计师：把流量、校园网、诊断、无线、连接、测速、关于、网卡与分流的 View 批量接进 `MainWindow`（单线，每步 build）。网卡页线1 曾占着 `MainWindow`，恢复时先核对它有没有改完，`MainWindow.xaml.cs` 当前约 6676 行。
2. 前端：系统页、首次设置向导、数据迁移（M2）开子代理，子代理只新增文件。
3. GPT代码：先 R9 白名单（代码审核标的唯一未实现的后端安全项），再 R1-b/R8 最终重跑，然后 B4 余下部分、B8、M5 到 M7。
4. 代码审核：复核前端接线后的 build、34 对 32 警告差异、F6 日志页独立复核。
5. 恢复后我再列可清理备份清单给所有者看。

## 恢复前注意
- 这一轮并行产生大量文件，恢复时先读 `docs/HANDOFF.md` 自己那一行的恢复点，不要凭 PLAN 表的状态列行动（以 HANDOFF 为准）。
- 代码审核本地工具通道曾掉线，会话会返回 `Unknown tool`；遇到时开新会话，并把任务缩小成「每做一步追加一行」。
- 报告中文被写成乱码的问题已解决：用 .NET `UTF8Encoding($false)` 显式写盘。

---

# 以下是 2026-12-02 暂停点的记录（已过期，仅供追溯）

# 项目暂停与续作指南

更新：2026-12-02。本文记录本次全项目暂停点、成熟方案查证和恢复顺序。计划仍以 `docs/PLAN.md` 为准，进度以本文件和 `docs/HANDOFF.md` 最新状态为准。不要改计划、重置工作区或清理未提交文件来“恢复干净”。

## 当前暂停状态

- 前端、后端均已停止实现并更新了 `docs/HANDOFF.md` 与 `CHANGELOG.md`。UI设计保持暂停。
- F6 日志页已完成，Debug/Release build 0 错误、test 24/24。日志视觉尚未目视。
- F6 网卡与分流页尚未实现。本轮仅做只读盘点和备份，恢复点列在 HANDOFF 的「F6 网卡页恢复点」。Debug build 0 错误、Debug test 24/24。Release 本轮未重跑。
- R1-b/R8 实现已写入，但最终改动后的脚本验证未完成。最近一次 80/80 临时树测试早于新增 `readlink -f` 路径解析与 `install.sh` 目录登记改动，不能作为当前工作树的最终通过结果。R8 对真实 `/usr/local/bin` 兼容符号链接入口的测试也尚缺。
- 本轮交给代码审核的 F6 日志页和 R1-b/R8 复核未完成。审核代理上游流中断，没有产出复核结论或报告。
- 软路由没有连接。救援工具未运行。没有提交或推送。

## 恢复前保护

- 主代码仓库为 `E:\Ai laptop work\Orca workplace\ruanluyou\connectinternetplan`，当前 `main`，HEAD `25c5ae2`。工作区包含多条线的未提交修改，且有未跟踪文件、`tmp/` 和测试 `bin/obj`。这些状态不是本次暂停新建的清单，不得用 `git clean`、reset 或批量删除处理。
- 前端工作区为其原有 `ruanluyou` 工作区。按 HANDOFF 所列的 `.bak_f6nic_20261202_220408_383` 备份范围核对，不覆盖其他线修改。
- 桌面旧版目录只读保留。不得在桌面目录写入、移动或删除文件。
- 不连接软路由，不运行 `恢复网络默认.ps1` 或 `一键恢复网络.bat`。文档、日志和提交里不得出现密码、密钥或个人账号地址。
- 不提交、不推送。发布版本仍按 PLAN 统一为 1.52.0。

## 各工作段与恢复顺序

| 工作段 | 暂停时状态 | 下次恢复时的第一步 | 完成条件 |
|---|---|---|---|
| F7 灵动岛 | 功能实现和状态订阅已做，视觉未目视 | 不重复实现。后续 T1 做截图核对 | T1 记录视觉结果，或者明确记录未目视原因 |
| F6 日志页 | 双 UI 和旧日志事件路径已清理，日志归档/删除确认/导出回归已接入 | 当前保持完成状态。代码审核恢复后单独复核本页 | Debug/Release build 与 test 24/24 已有记录，视觉仍待核对 |
| R1-b/R8 | 备份意图、共享路径和隔离测试实现已写入；最近一次 `80/80` 早于最后两处改动 | 按 HANDOFF 后端恢复步骤，先对 5 个 shell 文件运行 `bash -n`，再跑 `bash tools/test-ctl-validate.sh`、`dotnet build Windowsfile/src/NetPanel.csproj`、`dotnet test Windowsfile/tests/NetPanel.Tests`。记录退出码和最新计数 | 最后工作树验证通过，补真实符号链接入口夹具，更新 HANDOFF/CHANGELOG，然后交代码审核独立复核。真机仍由 T2 验收 |
| F6 网卡与分流 | 仅只读盘点和备份，源码未改。入口为 `CanReachInternetVia`、`OnApplySplitRoute`、`OnResetRoutes`、`ToggleAdapterAsync` | 先读 HANDOFF「F6 网卡页恢复点」和迁移清单。先写 C1/C2/C3 回归测试，再将同步探测/netsh 移出 UI 路径，复用现有 `StatusGather.GetPhysicalAdaptersAsync(CancellationToken)`、`Proc.CmdAsync`、`AdapterOps`、`DangerConfirm.RunAAsync`、`NetworkGate.RunAsync` | Debug/Release build/test 通过，更新视觉对齐状态，交代码审核复核 |
| F6 剩余页面 | 尚未迁移 | 按 PLAN §10 次序：流量 → 校园网 → 诊断 → 系统 → 无线 → 连接 → 测速 → 关于。每页先对照已有 v2 稿及 Service，再按该页任务抽 VM、接 Service、清理旧代码和补测试 | 页面迁移和 Debug/Release 验证完成，视觉核对有记录。设备动作仍等 B4，守卫界面 F9 等 B5 |
| 代码审核 | 本次针对日志页和 R1-b/R8 的复核未产出结论 | 审核代理可用时重新发独立只读复核，分别记录每项已检查文件、测试证据和未覆盖范围 | 报告写入 `plan/reviews/`，结论为通过或列出具体改动要求。不得把代理自报测试通过当作复核结论 |

## 后续阶段

1. **恢复 P1**：先完成 R1-b/R8 最终本机验证和代码审核。再依 PLAN §9 处理 R9、B3。S1 已完成。PLAN §17.5 记录 S2/S3 优先于 S4，按该依赖安排救援工具带入和通用化。
2. **推进 P2**：后端按 B2 → B6 → B4 → B7。F5 设备动作接入等待 B4 签名与实现。F6 页面迁移可按 PLAN §10 继续。
3. **推进 P3**：后端完成 B5、B8。前端 F9 等 B5。完成 F6 所有页面和逐页复核。UI设计的向导、救援卡片、更新卡片稿目前不作为本次续作前提，恢复该线须由主人另行决定。
4. **推进 P4**：F6 完成后做 T1 桌面逐页自检；B 系列完成后做 T2 验收脚本；T2 后做 T3 部署手册；T1/T3 后由前端与后端完成 1.52.0 自包含发布 T4；代码审核做 T5 全量复核；保存点提交与同步 T6 按主人统一安排。
5. **推进 P5**：软路由上线后由主人安排 T2 真机验收。Bot 不连接软路由，不代主人运行网络恢复工具。结果逐项写回 HANDOFF。

每个工作项按 PLAN §10 的通用步骤执行：读任务、备份、先测试、实现、验证、更新 HANDOFF/CHANGELOG，最后交代码审核并抄送协调者。不同工作线使用各自已确定的工作区，不新开重复任务，不覆盖其他人的未提交改动。

## 成熟方案查证

查证时间为 2026-12-02。GitHub 星数、最近推送和 issue 数是当日 API 快照，不单独代表质量。只参考做法，不复制代码或新增依赖，符合 PLAN §13–14 与所有者已定约束。

| 主题与来源 | 查证结果 | 项目采用方式 |
|---|---|---|
| pfSense 官方备份恢复文档（[文档](https://docs.netgate.com/pfsense/en/latest/backup/configuration.html)） | 官方文档可访问，包含按配置区域备份和跨版本恢复章节 | 与 R1-b 版本化 intent、区域隔离恢复思路一致。本项目具体行为仍以本地测试和代码审核为准 |
| OpenWrt firewall4（[官方文档](https://openwrt.org/docs/guide-user/firewall/firewall_configuration)） | 官方页面可访问。UCI 页面本次请求连接中断，未据此核实其细节 | 只借鉴 UCI/fw4 配置管理思路，不拷脚本；UCI 页面需要后续再查 |
| MetaCubeX/metacubexd（[仓库](https://github.com/MetaCubeX/metacubexd)） | MIT，4,798 stars，11 open issues，最近推送 2026-12-01，未归档 | 活跃且与状态面板相关，继续只作信息架构与可观测性参考，不拷代码 |
| lepoco/wpfui（[仓库](https://github.com/lepoco/wpfui)） | MIT，9,788 stars，454 open issues，最近推送 2026-11-17，未归档 | 可参考主题、卡片、对话框与控件组织。不引 NuGet 包，符合既定依赖边界 |
| dynamic-island-on-windows（[仓库](https://github.com/sadeeshasathsara/dynamic-island-on-windows)） | MIT，10 stars，最近推送 2026-03-22，1 open issue，未归档 | 项目规模和采用度有限，只参考事件驱动胶囊交互，不作为实现依赖。F7 已有本地实现 |
| WPF-Liquid-Glass-Effect（[仓库](https://github.com/dragosniamtu/WPF-Liquid-Glass-Effect)） | MIT，32 stars，最近推送 2026-09-27，未归档 | 专项效果项目采用度较低。继续用现有 DWM 材质及降级方案，不加 shader 或包 |
| nlbwmon（[仓库](https://github.com/jow-/nlbwmon)） | ISC，228 stars，最近推送 2025-06-02，28 open issues，未归档。按项目维护新鲜度规则，超过 3 个月未推送视为高风险 | 只留作按周期分库/按天汇总的架构参考，不引入实现或依赖 |

成熟方案结论：PLAN §13–14 已给出足够的实现方向，本次没有新增依赖候选。继续采用版本化恢复意图、失败可观测、按设备/区域处理、统一控件样式及事件驱动状态展示。更新数据仅来自项目元数据和官方文档可访问性查证。

## 文档与交接

- 项目计划：`docs/PLAN.md`，由主人维护，本次未改。
- 当前各线状态和细粒度恢复点：`docs/HANDOFF.md`。
- 每个已完成阶段的验证记录：`CHANGELOG.md`。
- 本文件是跨工作线的暂停总览。恢复时先核对工作区是否仍在 HEAD `25c5ae2` 附近及未提交变更，再按上表的暂停验证顺序行动。
