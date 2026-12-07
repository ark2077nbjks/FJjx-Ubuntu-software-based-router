# 架构

编写日期 2026-11-28。内容来自读代码和各代理的汇报，没有在真机上验证。与代码不一致时以代码为准，并更新本文件。

## 1. 系统组成

```
Windows 面板 NetPanel (WPF)  --SSH-->  Ubuntu 软路由
  界面 + 业务                           ctl 通道 (root) + 脚本 + 服务
```

- 面板通过 SSH 登录软路由，读状态、下发命令、部署安装包。
- 软路由侧脚本装在 `/usr/local/bin/`，由 systemd 单元和定时器驱动。
- 面板往软路由写命令的唯一通道是 ctl：请求文件 `/run/grayrouter/request`，结果文件 `/run/grayrouter/result.json` 和 `res/<id>.json`。`grayrouter-ctl.path` 监听请求文件，触发 `grayrouter-ctl.service`，以 root 执行白名单命令。

## 2. Windows 面板分层

目标结构（总览页已按此完成，其余页迁移中）：

| 层 | 位置 | 职责 | 可以依赖 |
|---|---|---|---|
| View | `Views/*.xaml` | 只描述界面，绑定 ViewModel | ViewModel、`Themes/` |
| ViewModel | `ViewModels/*.cs` | 界面状态和命令（`AsyncCommand` 防重入） | Service 接口、`Models/` |
| Service | `Services/*.cs` | 业务：执行命令、SSH、读写文件、解析输出 | `Models/`、`Proc`、`Remote` |
| Model | `Models/*.cs` | 数据结构、`Result<T>` | 无 |

依赖方向只能向下。Service 不得引用 WPF。

### 已迁移的页

| 页 | View | ViewModel | Service 接口 | 状态 |
|---|---|---|---|---|
| 总览 | `Views/OverviewView` | `ViewModels/OverviewViewModel` | `IOverviewService` | 已接进 `MainWindow` 取代旧状态页（2026-11-28）；三段确认对话框、运行模式卡、M2 生命周期令牌已完成（2026-12-01）；F7 灵动岛已绑定 `NetworkGate.State`，含耗时、结果、取消；实时速率图/最近事件待补；v2 视觉未目视（2026-12-02） |
| 设备 | `Views/DeviceView` | `ViewModels/DeviceViewModel` | `IDeviceService`（扫描和静态租约） | 已接入扫描、设备列表、在线计数和静态租约；扫描任务后台运行并支持停止/生命周期取消；B4 动作 `ActionsReady=false` 占位（2026-12-02）；v2 视觉未目视 |
| 日志 | `Views/LogView` | `ViewModels/LogViewModel` | `ILogService` | `LogHost` 只挂载 `LogView`；归档/删除确认与导出使用 ViewModel 命令，异常显示三段式错误；旧日志控件和 code-behind 事件已移除（2026-12-02）；v2 视觉未目视 |

**2026-12-07 更新（以此为准）**：上表只列了早期三页。现在 13 个页面都已是 View + ViewModel 并接进主窗口：总览、设备、流量、校园网、诊断、无线、网卡与分流、测速、连接、日志、系统、关于，另有首次设置向导；`MainWindow` 已按 PLAN §20 的 G1/G2 拆成 `Views/Shell/MainWindow.*.cs`（分页宿主），窗口与对话框归入 `Views/Dialogs`、`Views/Windows`。网卡类型判定在 `Services/AdapterKindRules.cs`（物理/虚拟/隧道，物理判据以 `Get-NetAdapter -Physical` 为准），设备扫描网段选择在 `Services/LanScan.cs` + `LanScanSubnetSelector.cs`（PLAN 20.6）。下面「旧写法」那句是 2026-12-02 的历史描述，已过期；逐页行号清单 `迁移清单.md` 也是历史。

~~其余页（网卡与分流、流量、校园网、诊断、系统、无线、连接、测速、关于）仍是旧写法：界面和业务都在 `MainWindow.xaml(.cs)`。逐页清单和行号见 `Windowsfile/src/迁移清单.md`。~~（2026-12-02，已过期）

## 3. 公共约定

- **返回值**：`Result<T>`（`Models/Result.cs`）。成功带值；失败带中文的三段式信息（现象、可能原因、怎么解决）。
- **取消**：每个异步方法接收 `CancellationToken` 并一路传到 `Proc` 和 SSH。取消不得被 `catch` 吞掉（审核 M2）。现状（2026-11-28）：后端 `Proc`、`StatusGather` 已传播；前端 `OverviewViewModel`、`MainWindow` 调用点仍传 `None`，SSH 路径未核对。此条是目标，未全部达成。
- **进程**：`Services/Proc.cs` 提供带超时、可取消、并行读 stdout/stderr 的外部命令执行。UI 冻结的根因见 `CHANGELOG.md` 1.51.12。
- **异常**：不吞。记日志（类型加原始 Message，不含密码），再转成 `Result` 失败。
- **主题**：令牌在 `Themes/Tokens.Light.xaml`（`Tokens.Dark.xaml` 保留但本期不做深色）；样式在 `Themes/Styles.xaml`。令牌值来自 `ui-design/tokens.json`。组件资源键不得写死颜色。
- **图标**：Lucide，`Services/LucideIcons.cs`，不换库。
- **自绘控件**：`Controls/` 里的 `TrafficChart`、`SparkChart`、`Spinner`、`UiFeedback`。
- **数据目录**：跟着 exe 走（`AppPaths.DataDir`），日志、设置、流量记录都在 exe 旁的 `data\`。单实例锁 `Global\NetPanel_SingleInstance`；调试可设环境变量 `NETPANEL_MULTI=1`。

## 4. 软路由侧

```
Ubuntuflie/
  install.sh / uninstall.sh      安装、卸载（安装前存档，出错自动回滚）
  lib/                           common.sh、detect.sh（网卡与出口探测）
  bin/                           运行时脚本，装到 /usr/local/bin/
  etc/                           systemd 单元、ua3f.yaml
```

关键脚本：

| 脚本 | 作用 |
|---|---|
| `grayrouter-ctl.sh` | 面板遥控入口，root 执行白名单命令（见第 5 节） |
| `grayrouter-wanfail.sh` | 多线路故障切换，读 `/etc/grayrouter/wanfail.env` |
| `grayrouter-configbackup.sh`、`grayrouter-restore.sh` | 配置备份与恢复 |
| `grayrouter-snapshot.sh`、`grayrouter-restore-scripts.sh` | 配置快照、脚本回滚 |
| `grayrouter-rescue.sh`、`grayrouter-panic.sh` | 一键救网、回到 2.4GHz |
| `grayrouter-guard.sh` | 变更守卫：N 秒不确认自动回滚 |
| `grayrouter-watch.sh`、`grayrouter-beacon-watch.sh` | 看门狗，检测假在线 |
| `grayrouter-traffic.py`、`grayrouter-usage.sh` | 流量统计，按天存 `/var/lib/grayrouter/traffic/YYYYMMDD.csv` |

## 5. ctl 通道的安全模型

- 请求格式：`<id> <命令> [参数]`，由面板账号（`GR_USER`）写入请求文件。
- 信任边界：请求文件内容不可信。要求：
  1. 请求文件和 `/run/grayrouter/` 属主 root、属组 `GR_USER`，权限 660 和 750。任何脚本（含 `grayrouter-watch.sh`、`install-devmgr.sh`、`Watchdog.cs`）不得改回 666/777。
  2. `rid` 只允许 `^[A-Za-z0-9_-]{1,40}$`；结果文件原子写，不跟随符号链接。
  3. 每个命令的参数白名单校验；不拼进 shell；不被 `source`。
  4. 恢复备份包时，包内的 `ctl.conf`、`*.env`、`cron.conf`、`limits.conf` 这类会被 root 读取执行的文件必须排除，或改成不 `source` 的解析。
  5. 面板「安装遥控」部署的 ctl 脚本与 systemd 单元（`.service`、`.path`）都必须与仓库版同源，不得有内嵌旧版。
- 测试：`tools/test-ctl-validate.sh`。应包含全仓扫描：任何对 `/run/grayrouter` 下文件的 `chmod 666/777` 都失败。
- 高危命令（还原、重启、切模式）不自动重放。

## 6. 构建与发布

- 版本号：`Ubuntuflie/VERSION` 与安装包 zip 名应一致。截至 2026-11-28 两者不一致（zip 到 1.51.7，VERSION 写 1.51.9），发布前要核对。
- `tools/make_release.py` 打包；`tools/push_state.py` 用 REST 接口上传已提交的 HEAD（不是工作树）。
- 面板可发布为自包含单文件（带运行时，双击即开）。所有者要求：不覆盖桌面上正在用的旧版，发布到单独文件夹，数据目录复制而不是指向原件。时机是总览和设备页迁完并通过审核之后。

## 7. 目录约定（2026-12-07，所有者要求按成熟做法收口）

原则：源码树只放源码和文档；构建产物、临时文件、缓存、备份统一进一个被忽略的目录，备份靠 git 而不是散落副本。

| 位置 | 允许放什么 |
|---|---|
| 仓库内 `Windowsfile/src`、`Windowsfile/tests`、`Windowsfile/rescue`、`Ubuntuflie`、`tools`、`docs`、`plan`、`ui-design`、`.github` | 受 git 跟踪的源码、脚本、文档、设计稿、复核记录 |
| 仓库内 `tmp/<任务名>/` | 本任务的临时文件、缓存、测试输出、脚本草稿；整个 `tmp/` 必须被 `.gitignore` 忽略 |
| 仓库内 `tmp/backup-<任务>-<时间>/` | 改文件前的备份；不再往源码目录旁放 `.bak_*`、`.pre-*` 副本 |
| 仓库内 `plan/reviews/<类别>shots-<日期>/` | 正式的复核截图，按类别和日期命名 |
| 仓库外 `E:\Ai laptop work\Orca workplace\_scratch\<任务名>\` | 需要放仓库外的临时物（发布干跑输出、NuGet 缓存等）；不要在工作区上级另建目录 |
| 桌面 `Claudx net\` | 只在所有者放行后由 `tools/export_layout.py` 生成三文件夹；其它 bot 不得在桌面新建任何文件或文件夹 |

提交前检查：`git status` 不应出现 `tmp/`、测试项目 `bin/obj`、`*.pre-*`；删除任何非构建产物的文件须先列清单经所有者同意（PLAN §19.4）。**注意**：被跟踪的 `Ubuntuflie/bin` 与 `Windowsfile/rescue/bin` 是功能脚本目录，不是 .NET 构建目录，忽略规则不得误伤。
