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

其余页（网卡与分流、流量、校园网、诊断、系统、无线、连接、测速、关于）仍是旧写法：界面和业务都在 `MainWindow.xaml(.cs)`。逐页清单和行号见 `Windowsfile/src/迁移清单.md`。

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
