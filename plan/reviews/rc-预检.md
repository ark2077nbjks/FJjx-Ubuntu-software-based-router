# rc 预检（PLAN §18.2 / §18.3 第 2 条）

- 日期：2026-12-06 21:50–22:00
- 执行：代码审核
- 对象：独立基线工作树 `E:\Ai laptop work\Orca workplace\ruanluyou\connectinternetplan-baseline`
- 快照：tag `rc-baseline-20261206`，提交 `d10c67b`（detached HEAD）
- 结论：**冻结基线全绿**。Debug / Release 均 0 错误，`test-ctl-validate` 82/82，`dotnet test` 56/56，`precheck` EXIT 0。放行核对中仍属流程未闭合的项（复核改判、打包冒烟、文档同步）见第 5 节。

## 0. 为什么在基线工作树跑

PLAN 第 20.1 节（2026-12-06 所有者指示）已写明：冻结基线提交 `d10c67b` 并打标签 `rc-baseline-20261206`，代码审核在独立工作树 `..\connectinternetplan-baseline` 上跑 rc 预检，整理在主工作树进行。

核对时主工作树确实在并行整理：`Windowsfile/src/MainWindow.xaml.cs`、`DeployWindow/DiagnoseWindow`、各 `*Dialog.cs` 等在 21:51–21:55 被移动/修改（G2+G1，未提交）。因此本报告**只对 `d10c67b` 基线生效**，不把主工作树当时的状态当冻结件。整理完成、提交后按 PLAN 20.1 重出 rc.2，并重跑本预检。

## 1. 构建（全量 Rebuild）

`NetPanel.exe`（PID 4664）当时仍占用主工作树的默认输出；为不打断它，基线构建输出到仓库外目录，未覆盖或结束任何进程。

| 配置 | 命令 | 结果 | 输出 |
|---|---|---|---|
| Debug | `dotnet build Windowsfile/src/NetPanel.csproj -c Debug -t:Rebuild -o <仓库外>` | **EXIT 0，0 错误 / 36 警告** | `%TEMP%\opencode\rc-baseline\bin\Debug` |
| Release | `dotnet build Windowsfile/src/NetPanel.csproj -c Release -t:Rebuild -o <仓库外>` | **EXIT 0，0 错误 / 36 警告** | `%TEMP%\opencode\rc-baseline\bin\Release` |

警告全部为既有类别，无新增：`CS8604 / CS8601 / CS8602 / CS8619 / CS8625`（可空性）、`CS0414 / CS8321`（未用字段/函数）、`WFO0003`（app.manifest 高 DPI）、`NU1903`（SSH.NET，所有者已定暂不升级）。完整日志在 `%TEMP%\opencode\rc-baseline\debug-build.log`、`release-build.log`。

说明：主工作树在 21:49 也先跑过一轮 Debug/Release Rebuild（同样 0 错误，36 警告），源码与基线相同（当时主树尚未开始 G2/G1 整理，HEAD `3991019` 相对 `d10c67b` 只有 PLAN 文档改动）。上面以基线工作树的结果为准。

## 2. 脚本与测试

| 项 | 命令 | 结果 |
|---|---|---|
| 遥控助手夹具 | `bash tools/test-ctl-validate.sh` | **EXIT 0，all 82 checks passed** |
| 单元测试 | `dotnet test Windowsfile/tests/NetPanel.Tests/NetPanel.Tests.csproj -c Debug` | **EXIT 0，通过 56 / 失败 0 / 跳过 0** |

偶发项（如实记录，不是源码回归）：主工作树第一次跑 `test-ctl-validate` 时出现 1 条失败 `C blank static fallback defaults`（81/82），同树立即复跑即 82/82；基线工作树首次运行即 82/82。相同用例在相对路径下手工复跑可稳定通过，判断是 MSYS/Cygwin 下该用例对含空格绝对路径环境的偶发问题，建议复核者后续留意可复现性；不影响本次 82/82 的结论。

## 3. 预检门

| 项 | 命令 | 结果 |
|---|---|---|
| 全量预检 | `bash tools/precheck.sh` | **EXIT 0，「预检通过：可以交复核」**（shell 语法、py_compile、test-ctl-validate、Debug build 全 OK） |

基线工作树内直接 Debug build 通过，说明此前的输出占用只影响主工作树默认目录，未影响预检门本身。

## 4. 发布包现状（未做冒烟）

- 基线工作树在 21:58:01 出现 `release-test/NetPanel-1.52.0-rc.1`：`NetPanel.exe` 187,612,867 字节，ProductVersion `1.52.0-rc.1+d10c67bb…`；`versions.json` 为面板 `1.52.0-rc.1`、嵌入脚本包 `1.51.4`；`rescue/` 5 个文件；`data/` 仅 `README.md`。静态布局与版本符合预期（S7-必改-1 已是 `rescue/` 子目录）。
- 这个包**不是本次预检命令产生的**，来源未核实；按总指挥指示，`make_release.py` 打包冒烟要等 GPT代码 停写 `tools/` 后再做，本次**没有运行**、没有双击启动。
- 主工作树里旧的 rc.1 已由他人改名为 `release-test/NetPanel-1.52.0-rc.1.bak_invalid_20261206_213614`（12-05 23:16 产物，早于前端-19 修复，作废正确）。
- 因此放行第 5 条仍记「未核」：需要一次可追溯的 `make_release.py` 冒烟 + 双击打开确认。

## 5. 对放行核对 7 条的本次改判

| # | 本次结论 | 依据 |
|---|---|---|
| 1 | **不通过（流程项）** | `待测清单.md` 仍有未关闭的必须改/不通过：T4-1（rc.1 与源码同步，待 rc.2 重出）、B8（0/8 接线，后端脚本复核判不通过）；M5-1、SU-1、B6-1 源码已按复核建议修好（见 `2026-12-06-后端脚本复核.md` 第 9 节），但清单尚未由复核者改判关闭。不是编译或测试失败。 |
| 2 | **通过（基线 `d10c67b`）** | 本报告第 1–3 节：Debug/Release 0 错误、82/82、56/56、precheck EXIT 0。整理后的 rc.2 需重跑。 |
| 3 | **不通过（流程项）** | 前端复核（`2026-12-06-前端复核.md`）通过；代码审核 S7 已出；安全复核 T2 编号覆盖仍未通过（`2026-12-06-安全复核.md`，S3 更正为通过）；后端脚本复核 B8 不通过、T4-1 未关闭。四份未同时为「通过」。 |
| 4 | **通过（记录层面，基线）** | T1 13 页（向导 2 步 + 12 导航页）均有截图，视觉统一标「未目视」，交所有者翻 `T1-shots/` 签字。整理后按 PLAN 20.1 需用整理前/后截图逐页对照。 |
| 5 | **未核** | 见第 4 节：包存在但冒烟未做、来源未核实；需 rc.2 重出后确认双击可开、版本一致。 |
| 6 | **未核** | `2026-12-05-安全复核.md` §5：更新编排假环境通过，但真实 `grayrouter-restore-scripts.sh` 归档恢复仍未在假根执行，S5 只算部分通过。 |
| 7 | **未核** | 版本：面板 `1.52.0`、`Ubuntuflie/VERSION` `1.52.0`、嵌入包 `1.51.4`（既定）；README 仍写 `1.50.1`，CHANGELOG/HANDOFF 未做最终同步，推送归所有者。 |

## 6. 下一步（按顺序）

1. 主工作树 G2+G1 整理提交后，用 `tools/make_release.py` 重出 **rc.2**，再在本报告同一套命令上复测（Debug/Release、test-ctl-validate、dotnet test、precheck）。
2. 整理前后 T1 截图逐页对照（前端复核），确认「只挪位置、行为不变」。
3. 复核者改判 `待测清单.md`：关闭 M5-1/SU-1/B6-1（源码证据已具备），对 B8 给出「延后/已知问题」或补接线，关闭 T4-1。
4. GPT代码 停写 `tools/` 后，跑 `make_release.py` 冒烟并双击确认，再改判放行第 5 条。
5. 所有者翻 `T1-shots/` 做视觉签字；CHANGELOG/HANDOFF/README 最终同步后改判第 7 条。

## 附：原始日志位置

`C:\Users\adminzyfy\AppData\Local\Temp\opencode\rc-baseline\`
- `debug-build.log`、`release-build.log`
- `test-ctl-validate.log`、`dotnet-test.log`、`precheck.log`
