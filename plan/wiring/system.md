# 系统页接线说明

## 目标 TabItem

- 目标位置是 `Windowsfile/src/MainWindow.xaml` 中 `AutomationProperties.Name="系统"` 的顶层 `TabItem`，当前约在第 2572 行。
- 接线时保留顶层导航项，把旧 TabItem 内容替换为 `<ContentControl x:Name="SystemHost" />`，由主代理在 `MainWindow.xaml.cs` 构造 `SystemView` 并注入 `ISystemUpdateService` 与生命周期 `CancellationToken`。
- 本批没有改 `MainWindow.xaml`、`MainWindow.xaml.cs`、`App.xaml` 或主题资源。

## 页面文件

- `Windowsfile/src/Views/SystemView.xaml`：浅色 v2 的救援卡、更新卡，数据区使用实色资源，未使用玻璃效果。
- `Windowsfile/src/Views/SystemView.xaml.cs`：绑定 `SystemViewModel`，接入现有 `ConfirmDangerDialog` 三段确认，并在本地打开发布目录旁的 `rescue` 文件夹。
- `Windowsfile/src/ViewModels/SystemViewModel.cs`：只依赖 `NetPanel.Services.ISystemUpdateService`，包含未知版本显示、错误三段式、可取消操作和 A 类确认回调；Debug 假服务由 Services 的默认工厂提供。

## 旧 MainWindow 内容接线后删除

接线完成后，主代理应删除系统页旧 XAML 控件及其引用，避免同一操作保留两套入口。

- 系统状态与实时负载字段：`_sysBusy`、`_sysStream`、`_rtCores`、`_rtMemTotal`、`_rtLoad`、旧 `SparkChart` 绑定和 `DgServices`、`TxtSvcEmpty`、`TxtUpd*`、`TxtOpt*`、`TxtRt*` 控件。
- 系统状态与实时流 handler：`OnSysRefresh`、`RefreshSysAsync`、`StartSysStream`、`StopSysStream`、`OnSysStreamLine`、`PushRt`、`Kb`。
- 旧服务和电源 handler：`OnSvcRestart`、`OnSysPower`、`OnOptApply`、`OnOptRollback`，以及旧系统调优、服务表和电源卡片的 XAML。
- 旧版本更新字段与 handler：`_upd`、`InitUpd`、`OnCheckUpdate`、`OnDoUpdate`，以及 `BtnUpdCheck`、`BtnUpdGo`、`TxtUpdCur`、`TxtUpdLatest`、`TxtUpdTip`。
- 旧系统页中用于配置备份的入口若一并迁移到新契约，应由主代理按实际保留范围清理 `OnSnapshotDiff`、`OnExportBackup`、`OnRestoreBackup`、`OnDriftCheck` 和对应旧控件。日志、关于页仍使用的同名通用 handler 不要误删。

## ViewModel 依赖

- `Windowsfile/src/Services/ISystemUpdateService.cs` 定义接口与 `SystemVersions`、`ScriptPackPreview`、`RescueKind`。`SystemVersions` 的六个字段分别是面板、脚本包、数据 schema 的当前值和可用值；空值统一显示「未知」。
- ViewModel 调用契约签名 `GetVersionsAsync(ct)`、`UpdatePanelAsync(ct)`、`ListPanelVersionsAsync(ct)`、`SwitchPanelVersionAsync(version, ct)`、`PreviewScriptPackAsync(ct)`、`ApplyScriptPackAsync(ct)`、`RollbackScriptPackAsync(targetVersion, ct)`、`ListDataBackupsAsync(ct)`、`RestoreDataBackupAsync(backup, ct)`、`RunRescueAsync(kind, ct)`。全部返回 `Task<Result<T>>`；服务提供三段式失败信息并在取消时重抛。
- 面板版本旧目录来自 `ListPanelVersionsAsync`。数据备份列表由 `IReadOnlyList<string>` 提供，恢复使用备份名调用 `RestoreDataBackupAsync`，服务应在恢复前备份当前 `data`。
- `PreviewScriptPackAsync` 是 C 类，结果显示 `FromVersion`、`ToVersion`、`ChangedFiles` 与布尔 `RoutesAffected`。脚本回退目标使用预演的 `FromVersion`。
- 面板更新、旧目录切换、脚本包更新与回退、数据恢复、`rescue`/`panic`/`restore-scripts` 均经 `ConfirmActionAsync` 进入现有 A 类三段确认。
- 数据行「更新」按钮按协调决定置灰并标注「接口未接入」，不自造数据更新方法。`SystemUpdateServiceDefaults.Create()` 在 Debug 返回接口文件内的假服务，包含 `1.51.9`/`1.52.0`、ChangedFiles、路由影响布尔值和 `data.bak` 字符串示例；Release 返回未连接服务。两种路径都不连接软路由或网络。

## 四态

| 页面文件已出 | 已接线 | 已 build | 已被代码审核测过 |
|---|---|---|---|
| 是 | 否，待主代理替换目标 TabItem | 否，按任务要求未运行 | 否，待复核 |

本轮已将 ViewModel 与 XAML 切换为 `Services/ISystemUpdateService.cs` 的类型和签名，并同步 bool 路由影响与字符串备份列表。

待复核
