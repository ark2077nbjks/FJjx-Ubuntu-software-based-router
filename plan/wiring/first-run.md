# 首次设置向导接线说明

## 页面入口

- 新页面为 Windowsfile/src/Views/FirstRunView.xaml，代码后置类为 FirstRunView.xaml.cs。
- 当前应用在 Windowsfile/src/App.xaml.cs 的 App.OnStartup 中创建 MainWindow。主代理在创建主窗口前检查首次设置状态，并在需要设置时创建 FirstRunView。本次不改启动入口或 MainWindow。
- 页面通过 FirstRunView(FirstRunViewModel viewModel) 接收主程序创建的 ViewModel。Debug 构建另有无参数预览构造函数，Release 不提供该构造函数。
- 主程序可监听 ViewModel 的 State 属性变化，在 Completed 时关闭向导并打开主窗口。

## ViewModel 依赖

FirstRunViewModel 继承 ViewModelBase，使用现有 AsyncCommand 和 Result<bool>，并注入本文件声明的最小接口：

    Task<Result<bool>> SaveAsync(FirstRunCredentials credentials, CancellationToken cancellationToken)

生产实现为 NetPanel.Services.FirstRunSettingsStore，复用 AppPaths.RemoteFile 与 AppPaths.DataDir 下的 campus.json，保留现有 RemoteConfig 与 CampusCreds JSON 格式；地址、软路由登录名和校园网用户名以明文配置值保存，校园网密码使用现有 Dpapi 封装加密，原生 DPAPI 标志 0 对应当前 Windows 用户范围。写入采用同目录临时文件，只有两个配置文件均写入后才返回成功，第二个文件写入失败时会尝试恢复先前的软路由配置。

保存方法签名为：

    Task<Result<bool>> SaveAsync(FirstRunCredentials credentials, CancellationToken cancellationToken)

读取方法签名为：

    Task<Result<FirstRunStoredSettings>> LoadAsync(CancellationToken cancellationToken)

当校园网密码为空或当前 Windows 用户无法解密时，LoadAsync 会保留其他已读配置，并在 FirstRunStoredSettings.RequiresPasswordReentry 中标记需要重新输入；对应提示通过 PasswordErrorReason、PasswordErrorCause、PasswordErrorSolution 提供。解析或文件读取错误返回 Result 失败，错误文本不包含异常详情。

密码不使用 XAML 绑定。PasswordBox 的变更通过页面代码后置传给 ViewModel，仅由保存接口接收；失败文案使用固定三段式文字，不呈现保存服务的任意错误详情。

## 页面状态

FirstRunWizardState 包含四个主状态：

1. RouterDetails：填写软路由地址和登录名。
2. CampusCredentials：填写校园网用户名和密码。
3. Saving：调用注入的保存接口，表单不可编辑。
4. Completed：显示保存完成提示。

必填校验和保存失败显示在当前表单内，不增加第五个向导状态。必填缺失会标出对应字段并展示“发生了什么 / 可能原因 / 怎么解决”三段式提示。保存失败后回到校园网凭据步骤，保留字段供重试。

## Debug 与 Release

- Debug 的无参数 ViewModel 使用纯内存假保存实现和通用预填数据，不访问文件或设备。密码输入框仍使用掩码显示，调试保存不会写入凭据。
- Release 没有假数据默认构造函数，向导可注入 FirstRunSettingsStore 执行真实保存。主代理仍需在 App.OnStartup 前后按首次设置状态创建页面并注入服务，本次不改启动入口。
- 为避免在未授权的设备环境中触发操作，向导当前仅写入设置，不测试软路由连接，也不自动登录校园网。

## 设计稿与验证

- 对照稿：ui-design/v2/首次设置-浅色-v2.html。本目录和仓库搜索中没有找到对应的首次设置 Markdown 设计稿。
- 页面使用现有浅色动态令牌，不写入机器地址、IP 或颜色常量。
- 本次未运行 dotnet build，按任务要求由主代理统一构建；也未连接设备。主程序接线与设计稿目视复核仍待完成。

待复核

- 待复核：App.OnStartup 读取 FirstRunSettingsStore.LoadAsync；软路由/校园网用户名或密码缺失、密码需重输时显示向导，成功完成后才显示 MainWindow，关闭向导则退出。Debug 使用内存预览存储，Release 使用 FirstRunSettingsStore。Debug build 0 errors；bash tools/precheck.sh 通过。未运行桌面启动与表单场景验证。