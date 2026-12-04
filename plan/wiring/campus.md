# 校园网页接线

## 目标 TabItem

保留 `MainWindow.xaml` 中 `AutomationProperties.Name="校园网"` 的 `TabItem`，将原页面内容替换为 `<ContentControl x:Name="CampusHost" />`。在 `MainWindow` 构造时创建 `CampusViewModel` 和 `CampusView`，然后赋给 `CampusHost.Content`。

```csharp
_campusVm = new CampusViewModel(
    _lifeCts.Token,
    () => Task.FromResult(DangerConfirm.AskB(
        this,
        "校园网注销",
        "注销会结束校园网会话，接在软路由下的设备会断开外网。")));
CampusHost.Content = new CampusView(_campusVm);
```

在 `MainWindow.Closed` 的现有生命周期清理中保留 `_lifeCts.Cancel()`。无需改 `App.xaml`、主题或样式资源，页面使用当前字典中的资源键。

`CampusViewModel` 提供不接收 Service 的构造重载：Debug 编译使用 `DesignTimeCampusService` 返回演示账号、状态和操作结果，不读取本机凭据、不发网络请求；Release 编译使用 `CampusService`。显式传入真实 `CampusService` 时，Debug 也会在 ViewModel 内替换为假服务，测试自定义 `ICampusService` 则继续使用注入的对象。MainWindow 现有接线无需改动；Release 中传入的真实服务行为保持不变。

## 要移除的旧校园网页代码

- 从 `MainWindow.xaml` 的校园网 `TabItem` 中删除旧内容，保留 TabItem 和导航名称。
- 删除 `OnNavChanged` 对 `PrefillCampusUserAsync`、`RefreshCampusIfacesAsync` 的调用。
- 删除 `LoadCampusUi()` 及其构造调用。
- 删除 `RefreshCampusIfacesAsync`、`PrefillCampusUserAsync`、`OnCampusLogin`、`OnCampusLogout`、`OnCampusStatus`。
- 删除字段 `_cifStamp`、`_campusPrefilled`，以及取代页面输入控件后的 `CampusIface`、`CampusUserType`、`CampusIspName` 访问器。
- 删除旧 XAML 自动生成的校园网页控件字段 `BtnCampusStatus`、`TxtCampusUser`、`PwdCampus`、`CmbCampusIsp`、`TxtCampusIspCustom`、`CmbCampusIf`、`BtnCampusLogin`、`BtnCampusLogout`、`TxtCampusHint`、`TxtCampusLog`。
- 新增 `_campusVm` 字段和 `CampusHost` 接线。若其他页面没有引用上述成员，再一并移除旧校园网控件的字段引用。

## ViewModel 依赖

- `CampusLogin.LoadCreds`、`UnprotectPassword`、`SaveCreds`、`LoginAsync`、`LogoutAsync`、`StatusAsync`。这些是当前已有签名；`CampusLogin` 是静态类，尚无校园网服务接口。
- `NetworkGate.RunAsync` 串行化登录和注销操作。
- 注销确认由 `MainWindow` 注入回调并调用 `DangerConfirm.AskB`。按设计稿 03 第 18 节和校园网稿，注销为 B 级，登录与状态查询为 C 级。原 handler 对登录/注销使用的确认等级与当前稿不同。
- 生命周期令牌来自 `MainWindow._lifeCts`。查询状态接收令牌，登录与注销的现有方法没有取消参数。
- 本机账号及加密密码通过现有 `CampusLogin` 读写；页面不记录密码日志，密码控件使用 `PasswordBox`。认证调用和凭据文件操作在后台执行。

## 接线注意事项

- 登录不向 `CampusLogin` 传入机器固定网卡名，使用空接口值让现有校园网逻辑按远端默认路由识别接口，避免原 handler 回退到 `eno1`。
- `CampusLogin.LoginAsync` 会把 bitsrun 完整输出写入应用日志。接线前需确认该输出不会回显密码；若无法保证，应在服务日志处先遮盖当前密码，再将此项标为已解决。ViewModel 只对界面和 NetworkGate 返回消息做密码遮盖，无法约束 Service 内部日志。
- 现有 Service 没有认证历史查询 API，不能照设计图中示例填造最近认证记录。页面仅呈现当前状态及最近查询时间。
- `ui-design/06-WPF实现备注.md` 第 15 节只允许外壳层使用玻璃效果。校园网卡片属于正文内容，继续使用实色表面，不添加玻璃或 blur。
- 设计稿中尚未进入 tokens 的写死色不在页面中复用，颜色来自现有资源字典。

## 未完成验证

- 本任务没有改动主窗口接线，因此 TabItem 替换、确认回调及旧 handler 清理需由主窗口负责人完成。Debug 真假服务分流已在 ViewModel 内完成，当前主窗口仍可调用现有带 Service 构造函数。
- 未运行 `dotnet build`，也未连接软路由或真机。主代理完成接线后统一构建，并由设计负责人完成运行时尺寸和缩放对照。

- 2026-12-04：复用 CampusHost、现有 _campusVm 字段和 new CampusService() 接线；CampusViewModel 在 #if DEBUG 下改用 DesignTimeCampusService，Release 使用真实 CampusService；未删除旧 handler；Debug build 0 errors。