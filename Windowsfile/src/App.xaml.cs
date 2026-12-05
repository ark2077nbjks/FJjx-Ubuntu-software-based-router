using System.Linq;
﻿using System.Windows;
using System.Windows.Threading;
using NetPanel.Services;
using NetPanel.ViewModels;
using NetPanel.Views;

namespace NetPanel;

static class Ver
{
    public static string Text()
    {
        var v = System.Reflection.Assembly.GetExecutingAssembly().GetName().Version;
        if (v == null) return "?";
        // MC 式：没有补丁号就只显示 主.次（v1.35），有补丁才 v1.35.1
        return v.Build > 0 ? $"v{v.Major}.{v.Minor}.{v.Build}" : $"v{v.Major}.{v.Minor}";
    }
}

public partial class App : Application
{
    // 单实例锁：两个面板同时跑会把流量统计算两遍、日志互相打架
    private static System.Threading.Mutex? _single;

    /// <summary>--page=名字：启动后直接切到指定页（截图/自检用）</summary>
    public static string? StartPageName;

    /// <summary>--deploywin=主机：启动后直接打开一键部署窗口（截图/自测用）</summary>
    public static string? DeployWin;

    /// <summary>--page=网卡：启动后直接切到某个页面（截图/自测用）</summary>
    public static string? StartPage;

    protected override async void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        // 调试用：设 NETPANEL_MULTI=1 可以无视单实例锁（方便一边跑正式版一边测调试版）
        // 命令行 --multi 等价于 NETPANEL_MULTI=1（提权启动时环境变量会丢，所以留个参数口）
        var bypassLock = Environment.GetEnvironmentVariable("NETPANEL_MULTI") == "1"
                         || Environment.GetCommandLineArgs().Any(a =>
                                a.Equals("--multi", StringComparison.OrdinalIgnoreCase));
        _single = new System.Threading.Mutex(true, "Global\\NetPanel_SingleInstance", out var isFirst);
        if (!isFirst && !bypassLock)
        {
            MessageBox.Show("网络面板已经开着了。\n\n如果窗口看不见，它可能缩在右下角托盘里 —— 双击那个蓝色路由器图标就能打开。\n（同一时间只能开一个：不然流量会重复统计，日志也会乱。）",
                "网络面板", MessageBoxButton.OK, MessageBoxImage.Information);
            Shutdown();
            return;
        }

        // .NET 默认只有 UTF-8/UTF-16；写中文 bat、读 GBK 输出都要这张表
        try { System.Text.Encoding.RegisterProvider(System.Text.CodePagesEncodingProvider.Instance); }
        catch (Exception ex) { AppPaths.Log("注册编码表失败: " + ex.Message); }


        // 隐藏参数：--page=无线频段 启动后直接切到那一页（截图核对用）
        var pageArg = e.Args.FirstOrDefault(x => x.StartsWith("--page="));
        if (pageArg != null) StartPage = pageArg.Substring("--page=".Length);

        var depArg = e.Args.FirstOrDefault(x => x.StartsWith("--deploywin"));
        if (depArg != null) DeployWin = depArg.Contains('=') ? depArg.Split('=', 2)[1] : "";

        // 隐藏自检：NetPanel.exe --memtest 跑一次内存优化，把结果写日志后退出（用于验证权限/命令是否正常）
        if (e.Args.Contains("--memtest"))
        {
            var r = MemOptimize.Run(m => AppPaths.Log("[内存自检] " + m));
            AppPaths.Log($"[内存自检] 权限={r.PrivilegeOk} 命令成功={r.Steps}/3 可用 {r.BeforeGB:F2} GB → {r.AfterGB:F2} GB，释放 {r.FreedMB:F0} MB，错误={r.Error}");
            Shutdown();
            return;
        }


        // 隐藏自检：NetPanel.exe --movelog=D:\某目录 把日志搬过去，验证剪切迁移
        var moveArg = e.Args.FirstOrDefault(x => x.StartsWith("--movelog=", StringComparison.OrdinalIgnoreCase));
        if (moveArg != null)
        {
            var target = moveArg["--movelog=".Length..];
            var (ok, msg) = AppPaths.MoveLogTo(target);
            AppPaths.Log($"[日志迁移自检] ok={ok} {msg}");
            Shutdown();
            return;
        }

        AppPaths.Ensure();
        AppPaths.Log("=== NetPanel 启动 ===");

        using var startupLifetime = new CancellationTokenSource();
        var migrationResult = await DataMigration.MigrateAsync(startupLifetime.Token);
        if (!migrationResult.IsSuccess)
        {
            MessageBox.Show(
                $"发生了什么：{migrationResult.Reason}\n可能原因：{migrationResult.PossibleCause}\n怎么解决：{migrationResult.Solution}",
                "数据迁移失败",
                MessageBoxButton.OK,
                MessageBoxImage.Warning);
            Shutdown();
            return;
        }

        var settingsStore = new FirstRunSettingsStore();
        var settingsResult = await settingsStore.LoadAsync(startupLifetime.Token);
        if (!settingsResult.IsSuccess || settingsResult.Value is null)
        {
            var failure = settingsResult;
            MessageBox.Show(
                $"发生了什么：{failure.Reason}\n可能原因：{failure.PossibleCause}\n怎么解决：{failure.Solution}",
                "首次设置",
                MessageBoxButton.OK,
                MessageBoxImage.Warning);
            Shutdown();
            return;
        }

        var settings = settingsResult.Value;
        var setupComplete = !string.IsNullOrWhiteSpace(settings.RouterAddress)
            && !string.IsNullOrWhiteSpace(settings.RouterUsername)
            && !string.IsNullOrWhiteSpace(settings.CampusUsername)
            && !string.IsNullOrEmpty(settings.CampusPassword)
            && !settings.RequiresPasswordReentry;
        if (!setupComplete)
        {
#if DEBUG
            var viewModel = new FirstRunViewModel();
#else
            var viewModel = new FirstRunViewModel(settingsStore);
#endif
            var view = new FirstRunView(viewModel);
            var wizard = new Window
            {
                Title = "NetPanel · 首次设置",
                Width = 1000,
                Height = 640,
                MinWidth = 900,
                MinHeight = 600,
                WindowStartupLocation = WindowStartupLocation.CenterScreen,
                Content = view,
            };
            viewModel.PropertyChanged += (_, args) =>
            {
                if (args.PropertyName == nameof(FirstRunViewModel.State) && viewModel.IsCompleted)
                    wizard.DialogResult = true;
            };
            if (wizard.ShowDialog() != true)
            {
                Shutdown();
                return;
            }
        }

        // 没有 StartupUri，窗口在这里手动开，第二个实例就不会闪一下窗口
        DispatcherUnhandledException += OnUnhandled;
        AppDomain.CurrentDomain.UnhandledException += (_, args) =>
            AppPaths.Log("未处理异常(域): " + args.ExceptionObject);
        MainWindow = new MainWindow();
        MainWindow.Show();
    }

    private void OnUnhandled(object? sender, DispatcherUnhandledExceptionEventArgs e)
    {
        AppPaths.Log("未处理异常(UI): " + e.Exception);
        MessageBox.Show("出错了，详情已写入日志：\n" + AppPaths.LogFile + "\n\n" + e.Exception.Message,
            "网络面板", MessageBoxButton.OK, MessageBoxImage.Error);
        e.Handled = true;
    }
}
