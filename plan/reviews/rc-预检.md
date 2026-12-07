# rc 预检（PLAN §18.2 / §18.3 第 2 条）

- 日期：2026-12-06 22:16–22:22（G1/G2 整理后复测）
- 执行：代码审核
- 对象：独立基线工作树 `E:\Ai laptop work\Orca workplace\ruanluyou\connectinternetplan-baseline`
- 快照：tag `g1g2-done-20261206`，提交 `7abb2e6`（detached HEAD；G1/G2 整理后基线）
- 结论：**整理后基线全绿**。Debug / Release 均 0 错误、36 警告，`test-ctl-validate` 82/82，`dotnet test` 56/56，`precheck` EXIT 0。S7-必改-1 源码已修（救援工具进 `rescue/` 子目录）；发布包冒烟、复核改判等流程项见第 5 节。

## 0. 本轮更新与两轮基线

- 第一轮（21:50–22:00）：冻结基线 `d10c67b`（tag `rc-baseline-20261206`），当时主工作树正在做 G1/G2 整理、尚未提交。结果同样全绿。
- 本轮（22:16 起）：G1/G2 已提交为 `7abb2e6` 并打 tag `g1g2-done-20261206`。按总指挥指示，把独立基线工作树检出到该提交后重跑全部命令。
- 主工作树 HEAD 已有 `7abb2e6` 之后的文档提交（`96ad6b4`、`7bb4ff3`，只改 PLAN 文档）。本报告以 tag `g1g2-done-20261206` = `7abb2e6` 为准，与总指挥给的基线一致。
- 基线工作树检出后仅保留本机 `tmp/`（未入库）；`Ubuntuflie/bin/__pycache__/*.pyc` 因上一轮 `py_compile` 变脏，已恢复；`release-test/` 现为空目录，本轮没有生成新包。

## 1. 构建（全量 Rebuild）

构建输出到仓库外目录，未覆盖或结束任何进程。

| 配置 | 命令 | 结果 | 输出 |
|---|---|---|---|
| Debug | `dotnet build Windowsfile/src/NetPanel.csproj -c Debug -t:Rebuild -o <仓库外>` | **EXIT 0，0 错误 / 36 警告**（4.18s） | `%TEMP%\opencode\rc-baseline-7abb2e6\bin\Debug` |
| Release | `dotnet build Windowsfile/src/NetPanel.csproj -c Release -t:Rebuild -o <仓库外>` | **EXIT 0，0 错误 / 36 警告**（2.34s） | `%TEMP%\opencode\rc-baseline-7abb2e6\bin\Release` |

警告全部为既有类别，无新增：`CS8604 / CS8601 / CS8602 / CS8619 / CS8625`（可空性）、`CS0414 / CS8321`（未用字段/函数）、`WFO0003`（app.manifest 高 DPI）、`NU1903`（SSH.NET，所有者已定暂不升级）。完整日志见第 8 节。

## 2. 脚本与测试

| 项 | 命令 | 结果 |
|---|---|---|
| 遥控助手夹具 | `bash tools/test-ctl-validate.sh` | **EXIT 0，all 82 checks passed** |
| 单元测试 | `dotnet test Windowsfile/tests/NetPanel.Tests/NetPanel.Tests.csproj -c Debug` | **EXIT 0，通过 56 / 失败 0 / 跳过 0** |

偶发项（如实记录）：上一轮在主工作树第一次跑 `test-ctl-validate` 出现过 1 条 `C blank static fallback defaults` 失败（81/82），立即复跑即 82/82；本轮在整理后基线首次即 82/82，未复现。仍建议后续留意该用例对含空格绝对路径环境的偶发敏感性。

## 3. 预检门

| 项 | 命令 | 结果 |
|---|---|---|
| 全量预检 | `bash tools/precheck.sh` | **EXIT 0，「预检通过：可以交复核」**（shell 语法、py_compile、test-ctl-validate、Debug build 全 OK） |

## 4. 发布包现状（未做冒烟）

- 基线工作树 `release-test/` 现在是空目录，本轮没有生成新包；上一轮 21:58 见过的 rc.1 产物已不在。
- 主工作树里旧的 rc.1 仍是作废件（已改名 `release-test/NetPanel-1.52.0-rc.1.bak_invalid_20261206_213614`，12-05 23:16 产物，早于前端-19 修复）。
- `tools/make_release.py:100-103` 已把救援工具复制到 `staging/rescue/` 子目录，与 `Windowsfile/src/Views/SystemView.xaml.cs:53` 的 `<exe目录>/rescue` 一致，**S7-必改-1 源码层已修**。
- 按总指挥指示，`make_release.py` 打包冒烟等 GPT代码 完成 G3/G5/G6、产出 rc.2 后再做。本次**没有运行打包、没有双击启动**，因此放行第 5 条仍记「未核」。

## 5. 对放行核对 7 条的本次改判

| # | 本次结论 | 依据 |
|---|---|---|
| 1 | **不通过（流程项）** | `待测清单.md` 仍有未关闭的必须改/不通过：T4-1（rc.1 与源码同步，待 rc.2 重出）、B8（0/8 接线，后端脚本复核判不通过）；M5-1、SU-1、B6-1 源码已按复核建议修好（见 `2026-12-06-后端脚本复核.md` 第 9 节），但清单尚未由复核者改判关闭。不是编译或测试失败。S7 行已按最终状态对账（S7-必改-1 源码已修、如实报告已进 HANDOFF）。 |
| 2 | **通过（整理后基线 `7abb2e6`）** | 本报告第 1–3 节：Debug/Release 0 错误、82/82、56/56、precheck EXIT 0。 |
| 3 | **不通过（流程项）** | 前端复核（`2026-12-06-前端复核.md`）通过；代码审核 S7 已出；安全复核 T2 编号覆盖仍未通过（`2026-12-06-安全复核.md`，S3 更正为通过）；后端脚本复核 B8 不通过、T4-1 未关闭。四份未同时为「通过」。 |
| 4 | **通过（记录层面，基线）** | T1 13 页（向导 2 步 + 12 导航页）均有截图，视觉统一标「未目视」，交所有者翻 `T1-shots/` 签字。整理后按 PLAN 20.1 需用整理前/后截图逐页对照。 |
| 5 | **未核** | 见第 4 节：rc.2 未产出、打包冒烟未做；需 rc.2 重出后确认双击可开、`rescue/` 与版本一致。 |
| 6 | **未核** | `2026-12-05-安全复核.md` §5：更新编排假环境通过，但真实 `grayrouter-restore-scripts.sh` 归档恢复仍未在假根执行，S5 只算部分通过。 |
| 7 | **未核** | 版本：面板 `1.52.0`、`Ubuntuflie/VERSION` `1.52.0`、嵌入包 `1.51.4`（既定）；README 仍写 `1.50.1`，CHANGELOG/HANDOFF 未做最终同步，推送归所有者。 |

## 6. 下一步（按顺序）

1. GPT代码 完成 G3/G5/G6 并停写后，从最新基线重出 **rc.2**，在本报告同一套命令上复测（Debug/Release、test-ctl-validate、dotnet test、precheck）。
2. 在 rc.2 上跑 `tools/make_release.py` 打包冒烟并双击确认，核对 `rescue/` 子目录、版本三处、SHA256SUMS，再改判放行第 5 条。
3. 复核者改判 `待测清单.md`：关闭 M5-1/SU-1/B6-1（源码证据已具备），对 B8 给出「延后/已知问题」或补接线，关闭 T4-1；安全复核修正 T2 覆盖。
4. 整理前后 T1 截图逐页对照（前端复核），确认「只挪位置、行为不变」。
5. 所有者翻 `T1-shots/` 做视觉签字；CHANGELOG/HANDOFF/README 最终同步后改判第 7 条。

## 7. 边界

只做编译、夹具与预检命令；未连软路由、未真机验证、未运行救援工具、未运行打包脚本、未改源码、未提交未推送。构建输出与日志都在仓库外。

## 8. 原始日志位置

`C:\Users\adminzyfy\AppData\Local\Temp\opencode\rc-baseline-7abb2e6\`（本轮，`7abb2e6`）
- `debug-build.log`、`release-build.log`
- `test-ctl-validate.log`、`dotnet-test.log`、`precheck.log`

`C:\Users\adminzyfy\AppData\Local\Temp\opencode\rc-baseline\`（上一轮，`d10c67b`）
- `debug-build.log`、`release-build.log`
- `test-ctl-validate.log`、`dotnet-test.log`、`precheck.log`
