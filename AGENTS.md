# AGENTS.md

给进入本仓库的 AI 代理和人。**先读本文件顶部「当前状态」**（两条独立产品线），再读各自产品线的 README；`docs/PLAN.md` 等是旧 NetPanel 时期文档，仅作历史参考。

## 当前状态（2026-12-23 起，最优先）

本仓是 monorepo：**两条互相独立的产品线**，各改各的目录、各发各的 Release，可并行开工、并行发版，互不打扰。

| 线 | 只改这些目录 | tag 前缀 | CI / 发布 workflow | 版本源 | CHANGELOG |
|---|---|---|---|---|---|
| **Ubuntu 线**（Ubuntu Soft Router 客户端 + GrayRouter 脚本包） | `UbuntuClient/`、`Ubuntuflie/`、`tools/`、`docs/` | `v*`（如 `v1.55.3`） | `ubuntu-client.yml`（CI）/ `release-ubuntu.yml`（推 `v*` tag 自动发布） | 客户端 `UbuntuClient/pubspec.yaml` + `lib/core/app_version.dart`；脚本包 `Ubuntuflie/VERSION` | `UbuntuClient/CHANGELOG.md` |
| **OpenWrt 线**（GrayRouter OpenWrt Lite 路由器端 + GrayRouter Desk 桌面端） | `openwrt-lite/` | `openwrt-lite-v*`（如 `openwrt-lite-v0.8.4.1`） | `openwrt-lite.yml`（CI + 推 `openwrt-lite-v*` tag 自动发布） | 桌面端 `openwrt-lite/desktop/lib/core/config.dart` 的 `kAppVersion`；路由器端 `openwrt-lite/VERSION`（与桌面端有意解耦，纯前端版本只升桌面端） | `openwrt-lite/CHANGELOG.md` |
| 旧 NetPanel（历史，≤1.52.x） | `Windowsfile/` | — | `ci.yml` | — | 根 `CHANGELOG.md` 历史段 |

规矩：

1. **目录边界**：只改自己线的目录；不要顺手改另一条线的文件。两条线都在 `main` 上开发。
2. **根文件只做索引**：根 `README.md` 不写具体版本号（版本以各线 README / Release 为准）；根 `CHANGELOG.md` 只留历史、不再追加（新条目写各线 CHANGELOG）。
3. **发布 SOP（各自独立）**：
   - Ubuntu 线：改 `UbuntuClient/pubspec.yaml` + `lib/core/app_version.dart` → 写 `docs/release-v<ver>.md` → 更新 `UbuntuClient/CHANGELOG.md` → commit push `main` → `git tag -a v<ver> -m "…"` → `git push origin v<ver>` → `release-ubuntu.yml` 自动构建、打包、写 SHA256SUMS、建 Release。
   - OpenWrt 线：改 `openwrt-lite/desktop/lib/core/config.dart` 的 `kAppVersion`（路由器端有变再改 `openwrt-lite/VERSION`）→ 写 `openwrt-lite/releases/release-notes-<ver>.md` → 更新 `openwrt-lite/CHANGELOG.md` → commit push `main` → `git tag -a openwrt-lite-v<ver> -m "…"` → `git push origin openwrt-lite-v<ver>` → `openwrt-lite.yml` 自动发布。
   - 发布前跑 `python tools/check_versions.py --line ubuntu|openwrt`（CI 发布前也会跑）；发布 tag 一律 annotated（`git tag -a`）。
4. **并行 / 本地**：一任务一分支一 worktree（`git worktree add -b feat/<line>-xxx <目录> origin/main`）；同一分支不能同时在两个 worktree 检出；Ubuntu 线工作目录 `Desktop\Ubuntu soft router\repo`（sparse，不签出 openwrt-lite），OpenWrt 线主工作目录 `E:\Ai laptop work\Orca workplace\ruanluyou\connectinternetplan`；push 前先 `git fetch && git rebase origin/main`。
5. **GitHub Latest 只有一个**：会在两条线之间跳（谁最后发版谁是 Latest）；更新器/脚本一律按 tag 前缀过滤（`v*` / `openwrt-lite-v*`），不要用 `/releases/latest` 判断某个产品的版本。
6. **谁可提交**：2026-12-23 起取代 2026-12-07 的「不提交、不推送」旧口径——经所有者授权后，可 commit / push / 打 tag（只动自己线的目录）；未经授权仍按「先方案、后动手」。
7. **Ubuntu 线发版节奏（2026-12-25 起）**：小改动先合 `main` 并记入 `UbuntuClient/CHANGELOG.md` 的「未发布」段，不随每次改动打 tag。固定每月最后一个周五为发版窗口；未发布的用户可见改动满 3 项才发版，不足则顺延并入下月。只有 P0 问题（数据错误 / 连不上 / 会断网 / 安全）可热修单独发版；纯文档改动随窗口或并入下一批，不单独发版。
8. **版本号格式（2026-12-27 定，2027-01-01 00:00 起启用）**：新发布一律用 `YY.M.B.P`（年两位.月.当月正式版序号.补丁号，如 2027-01-01 首个正式版 `27.1.1.0`、补丁 `27.1.1.1`；补丁到第 10 个进位为 `27.1.2.0`，`.10` 不出现；第三段是正式版序号不是日期、不补零、不跳号）。已发布旧版本与 tag 不追溯；2027-01-01 前继续旧版本号。各产品线独立编号、沿用各自 tag 前缀；Flutter `pubspec.yaml` 仍写合法三段 `x.y.z+build`（取新版本前三段），版本真源 `kAppVersion`/`VERSION` 写完整四段；`tools/check_versions.py` 已按新格式校验。规则全文见档案库 `60-规则-版本号-2027-01-01启用.md`。

> 以下「接手第一步」「项目是什么」是 2026-12-07 NetPanel 时期的旧口径，**已不适用**，保留仅作历史参考。

### 旧：接手第一步（2026-12-07 NetPanel 时期，已不适用）

1. 先读 **`docs/RESUME-GUIDE.md` 顶部**的「最新暂停点」：当前做到哪、恢复后按什么顺序做、所有者当前的明确要求。
2. 再读 `docs/README.md`（文档地图：每份文档的用途、谁写、更新时机）与 `plan/reviews/待决.md`（需要所有者决定的事）。
3. 只认**主工作树** `E:\Ai laptop work\Orca workplace\ruanluyou\connectinternetplan`：门禁、复核、提交、发布都以它为准；别的工作树（如 `connectinternetplan/seasnake`、`adapter-kind-rules`）的成果必须合并进主工作树才算数。

**红线速查（违反即停手并告诉总指挥）**
- 不连软路由，不在本机跑救援工具，不推送，不提交（保存点提交只有总指挥做）。
- 未经所有者明确同意，不启动 NetPanel、不操作桌面/窗口/对话框、不运行 UIA/截图/点击脚本；系统文件对话框一律取消，不点其中的「新建文件夹」。
- 不在桌面或仓库外新建文件夹；临时物只放 `tmp/<任务名>/` 或 `E:\Ai laptop work\Orca workplace\_scratch\<任务名>\`；备份放 `tmp/backup-<任务>-<时间>/`，不再往源码目录放 `.bak`/`.pre-*`。详见 `docs/ARCHITECTURE.md` §7。
- 脚本调用 PowerShell 一律 `-NoProfile -NonInteractive -WindowStyle Hidden`，不用 `-NoExit`，不开可见终端。
- 给所有者的话、报告、文档一律中文。
- 发给另一个 bot 的消息，若它的原会话卡在失败状态会被自动开成**新会话**；要停止或改口径，须用 `--chat <会话 id>` 直接发给仍在 working 的会话，并用 `orca worktree ps` 核对。

### 旧：项目是什么（2026-12-07 NetPanel 时期）

GrayRouter（NetPanel 时代）：

- Windows 面板：`Windowsfile/src/`，WPF，.NET 10（`net10.0-windows`）。
- Ubuntu 脚本：`Ubuntuflie/`（bash、systemd 单元、nftables、netplan）。
- 界面设计稿：`ui-design/`（令牌、信息架构、组件规范、页面稿）。
- 工具与测试脚本：`tools/`。测试项目：`Windowsfile/tests/NetPanel.Tests/`。

## 常用命令

在对应目录下执行。这些命令只构建和测试，不连软路由。

| 目的 | 命令 |
|---|---|
| 构建面板 | `dotnet build Windowsfile/src/NetPanel.csproj` |
| 单元测试 | `dotnet test Windowsfile/tests/NetPanel.Tests` |
| ctl 校验测试 | `bash tools/test-ctl-validate.sh` |
| 脚本语法 | `bash -n Ubuntuflie/bin/<脚本>.sh` |
| 推送前自检 | `bash tools/pre-push-check.sh` |
| 脚本静态检查 | `bash tools/shellcheck-baseline.sh`（需要本机装有 shellcheck，未装则不能当作已通过） |

## 分层规则（违反就是 bug）

```
View (XAML) -> ViewModel -> Service 接口 -> 外部命令 / SSH / 文件
```

1. Service 不引用任何 WPF 类型（`Window`、`Dispatcher`、`MessageBox`）。已知例外：`Services/TrayIcon.cs`、`Services/LucideIcons.cs` 是历史遗留，属界面，迁移时挪出。
2. ViewModel 只依赖 Service 接口，不引用 WPF 控件。
3. Service 公开方法一律 `Task<T>`、带 `CancellationToken`，失败返回 `Result<T>`（`Models/Result.cs`），不抛给界面。
4. 任何 `Process.Start`、SSH、文件 IO 都不能在 UI 线程跑。用 `Services/Proc.cs` 的带超时、可取消、并行读 stdout/stderr 的实现，不要再造一套。
5. 失败提示用三段式：现象、可能原因、怎么解决。
6. 界面层不写死个人信息：用户名、IP、SSID、网口名一律先检测，检测不到给三段式提示，不静默回退到别人的值。
7. 不写没有来源的数字常量（阈值、间隔、上限）。要么沿用现有配置，要么注释写明来源。

## 安全红线

- 不保存、不打印、不写入日志任何密码或密钥（校园网密码用 Windows DPAPI；SSH 优先密钥）。
- 软路由侧 `grayrouter-ctl.sh` 以 root 运行。凡来自请求文件的参数必须白名单校验，不拼进 shell，不被 `source`。请求文件和 `/run/grayrouter/` 权限为 root 属主、面板账号属组、660/750，不得出现 666/777。
- 断网、禁用硬件、重启、删除、改路由：必须二次确认，默认按钮是「取消」。
- 不碰 TTL、IPID、UA3F 这类伪装规则的逻辑；改动前先问项目所有者。
- 不做自动登录校园网（README 已声明）。

## 工作规矩

1. **动手前先给方案**（一页以内），等所有者说「可以」再改。
2. **改任何已有文件前先备份**：同目录 `原名.bak_功能名_时间戳`。
3. **提交 / 推送**：2026-12-23 起，经所有者授权可 commit / push / 打 tag（只动自己线的目录，见顶部「当前状态」）；未经授权仍不提交、不推送、不回退。工作区里可能有所有者未提交的改动，不要动别人的文件。
4. **不新增 NuGet 依赖**，要加先说明理由并等批准。当前只批准过：测试项目里的 xUnit 三个包。SSH.NET 有 2 个已知漏洞（NU1903），所有者决定软路由上线前不升级。
5. **不连软路由，不 SSH**，除非所有者明确指示。真机才能验证的项写进「需要真机验证」清单，不要说成已验证。
6. 每完成一个里程碑，更新 `docs/HANDOFF.md` 的状态表，并在 `CHANGELOG.md` 追加一节。

## 文件归属（多个代理并行时）

| 范围 | 负责角色 |
|---|---|
| `ui-design/**` | UI 设计 |
| `Windowsfile/src/Themes/**`、`Windowsfile/src/Views/*.xaml`（页面外观：布局、样式、模板、状态动画） | UI 设计（待所有者确认 v2 方向后启用，启用前仍归前端；见下方「视觉对齐」） |
| `Windowsfile/src/` 下的 `ViewModels/`、`Views/*.xaml.cs`、`Controls/`、`*Window.cs`、`*Dialog.cs`，以及 `MainWindow` 接线 | 前端 |
| `Windowsfile/src/Services/`、`Windowsfile/src/Models/`、`Ubuntuflie/**`、`tools/**`、`Windowsfile/tests/` | 后端 |
| `Windowsfile/src/MainWindow.xaml.cs` | 已交接给前端，后端不再改 |
| `docs/**`、`AGENTS.md` | 谁改了行为谁更新，协调者复核 |

## 文档单写者规则（2026-12-03，多代理并行后启用）

依据：状态写在多处会悄悄过期；多个代理同时写同一份文档会互相覆盖。成熟做法是每份文档只有一个负责人，状态只有一个来源。

1. **状态的唯一来源**是 `docs/HANDOFF.md` 第 2 节。`docs/PLAN.md` 里的状态列只供参考，两者不一致时以 HANDOFF 为准。
2. **各代理只写自己的部分**：HANDOFF 第 2 节只改自己那一行；`CHANGELOG.md` 只追加自己的一节；其他人的行和节不动。
3. **并行子代理不直接写共享文档**：每页或每条线把说明写进自己的小文件（如 `plan/wiring/<页>.md`、`plan/reviews/<日期>-<线>.md`），由负责人或协调者汇总进 HANDOFF。
4. **`docs/RESUME-GUIDE.md` 只放「现在到哪」一页**：当前阶段、谁在做什么、下一个检查点。由协调者每轮更新，别的代理不改。
5. **过期文档要标出来**：确认过期的就在文首标「已过期，见 xxx」，不要留着让人误读；删除要经所有者同意。

## 视觉对齐（设计稿与实际程序一致）

目的：设计稿和运行出来的界面不走样，令牌不漂移。依据：WPF 的样式模型本来就把外观和逻辑分开，并行代理按文件划分归属；令牌漂移多来自设计和工程交接断了。

1. **令牌只有一个来源**：`ui-design/tokens.json`（含版本号）。`Themes/Tokens.*.xaml` 由它生成或逐项对照，不得手改出第二套值。令牌升版本时，设计方要在 `01-设计令牌.md` 顶部列出「旧版本到新版本」的清单：改值的键、新增的键、删除或改名的键。实现方照清单改值、加键；**删除或改名**必须在清单里标注并先通知实现方，不得悄悄改。设计稿里不得出现 `tokens.json` 没有的写死色值，页面稿的 CSS 令牌应由 `tokens.json` 生成，不要手抄。
2. **外观和逻辑的边界**：外观（`Themes/`、`Views/*.xaml`）和逻辑（`ViewModels/`、接线、Service 对接）按上面的归属表分文件。页面绑定的 ViewModel 属性名由前端定，改名要先通知 UI 设计。
3. **每页实现后做一次对照**，写在 `Windowsfile/src/迁移清单.md` 对应页的记录里：
   - 对照对象：该页的设计稿（`ui-design/04-页面稿/` 或 `v2/`）。
   - 对照项：布局网格与尺寸、令牌取值（颜色、字号、间距、圆角）、各交互状态（悬停、按下、聚焦、禁用、选中、执行中、成功、失败）、空态与出错态、1000×640 和 125%、150% 缩放下不截断。
   - 取证：运行该页的设计时数据（仅 Debug 版，不连软路由）截图，与设计稿并排。截不到图的，写「未目视」，不得写成已对齐。
   - 差异：逐条列出，标明「有意偏离（附理由）」或「待修」。
4. **设计方复核**：UI 设计看对照记录和截图，给出「通过」或「必须改（具体到值）」，写在同一页记录里。没有这一步，该页不算完成。
5. **偏离走流程**：实现方发现设计稿在 WPF 里做不了，先发消息给 UI 设计，由它改稿并更新 `06-WPF实现备注.md`，不要悄悄改成别的样子。

## 完成的定义

一项工作算完成，需要同时满足：编译 0 错误；相关测试通过；改动处有测试或写明为什么没有；没有引入分层违规；`CHANGELOG.md` 已追加；真机才能验证的部分已列出，且没有被说成已通过。界面页面另需完成上面的「视觉对齐」对照并通过设计方复核。

## 审核流程

后端和前端的里程碑交付后，由独立的审核角色只读复核，意见写进 `plan/reviews/`（所有者工作区里的协调文件夹，不在本仓库）。「必须改」的条目先于新功能处理。代理自报「测试全过」不算验收，以复核为准。
