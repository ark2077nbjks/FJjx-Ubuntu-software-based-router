using System.IO;
using NetPanel.Models;
using System.Text.Json;
using System.Collections.Generic;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Threading;
using NetPanel.Services;
using NetPanel.Controls;
using NetPanel.Views;
using NetPanel.Views.Windows;
using NetPanel.Views.Dialogs;
using Microsoft.Win32;
using System.IO.Compression;

namespace NetPanel;

public partial class MainWindow : Window
{
    private readonly DispatcherTimer _timer = new() { Interval = TimeSpan.FromSeconds(15) };
    // 线路表自动刷新（10 秒；只在网卡页跑，离页停）
    private readonly DispatcherTimer _wanPoll = new() { Interval = TimeSpan.FromSeconds(10) };
    private readonly DispatcherTimer _sqmStatPoll = new() { Interval = TimeSpan.FromSeconds(2) };
    private long _sqmUpPrev = -1, _sqmDownPrev = -1;
    private DateTime _sqmPrevAt = DateTime.MinValue;
    private bool _wanLoading;

    // ---- 托盘常驻 ----
    private AppSettings _cfg = AppSettings.Load();
    private TrayIcon? _tray;
    private bool _reallyExit;
    private bool? _lastMiniOnline;
    private DateTime? _offlineSince;   // 远端从什么时刻开始不可达（用于算离线时长）
    private bool _busy;
    private readonly IOverviewService _overviewService = new OverviewService();
    private readonly IDeviceService _deviceService = new DeviceService();
    private readonly ILogService _logService = new LogService();
    private readonly NetPanel.ViewModels.OverviewViewModel _overviewVm;
    private readonly NetPanel.ViewModels.NetworkGateIslandViewModel _islandVm;
    private readonly NetPanel.ViewModels.DeviceViewModel _deviceVm;
    private readonly NetPanel.ViewModels.LocalAdaptersViewModel _localAdaptersVm;
    private readonly NetPanel.ViewModels.TrafficViewModel _trafficVm;
    private readonly NetPanel.ViewModels.WirelessViewModel _wirelessVm;
    private readonly NetPanel.ViewModels.DiagnoseViewModel _diagnoseVm;
    private readonly NetPanel.ViewModels.SystemViewModel _systemVm;
    private readonly NetPanel.ViewModels.SpeedTestViewModel _speedTestVm;
    private readonly NetPanel.ViewModels.AboutViewModel _aboutVm;
    private readonly NetPanel.ViewModels.ConnectionViewModel _connectionVm;
    private readonly NetPanel.ViewModels.CampusViewModel _campusVm;
    private readonly NetPanel.ViewModels.LogViewModel _logVm;
    private readonly CancellationTokenSource _lifeCts = new();

    // 无线频段页：2 秒一次 iw 读取（只读，离页即停）
    // 页面级自动刷新节拍：设备 3 分钟、连接 3 分钟、日志 10 分钟（只对当前页生效）
    private readonly DispatcherTimer _pageTick = new() { Interval = TimeSpan.FromSeconds(30) };
    private DateTime _devAutoStamp = DateTime.MinValue;
    private DateTime _connAutoStamp = DateTime.MinValue;
    private DateTime _logAutoStamp = DateTime.MinValue;


    // 代理检测：本地层 10 秒（零联网），出口/延迟 60 秒

    // ---- 游戏延迟 ----

    public MainWindow()
    {
        if (Environment.GetCommandLineArgs().Contains("--snapdiff"))
            Dispatcher.BeginInvoke(new Action(() => new SnapshotDiffWindow { Owner = this }.ShowDialog()));

        InitializeComponent();
        UpdateAppearance();
        SystemEvents.UserPreferenceChanged += OnSystemPreferenceChanged;
        _overviewVm = new NetPanel.ViewModels.OverviewViewModel(_overviewService, _lifeCts.Token);
        _deviceVm = new NetPanel.ViewModels.DeviceViewModel(_deviceService, RemoteConfig.Load, _lifeCts.Token);
        _localAdaptersVm = new NetPanel.ViewModels.LocalAdaptersViewModel(
            new LocalAdapterService(),
            _lifeCts.Token,
            ConfirmLocalAdapterToggleAsync,
            (label, action, cancellationToken) => NetPanel.ViewModels.NetworkGate.RunAsync(label, action, cancellationToken));
        LocalAdaptersHost.DataContext = _localAdaptersVm;
        _logVm = new NetPanel.ViewModels.LogViewModel(
            _logService,
            _lifeCts.Token,
            ExportLogFromViewAsync,
            OpenLogDirectoryFromViewAsync,
            ConfirmLogActionAsync);
        _islandVm = new NetPanel.ViewModels.NetworkGateIslandViewModel(
            NetPanel.ViewModels.NetworkGate.State,
            () => !_overviewVm.IsOnline && (_overviewVm.HasError || _overviewVm.StatusText == "尚未采集")
                ? "连接状态未知"
                : _overviewVm.IsOnline
                    ? "软路由在线 · " + _overviewVm.ModeText.Replace("当前：", "")
                    : "软路由离线",
            () => _overviewVm.IsOnline,
            () => NetPanel.ViewModels.NetworkGate.CancelCurrentAsync());
        NetworkIslandHost.Content = new NetPanel.Views.NetworkGateIslandView(_islandVm);
        LogHost.Content = new NetPanel.Views.LogView(_logVm);
        var overviewView = new NetPanel.Views.OverviewView(_overviewVm);
        overviewView.RescueRequested += (_, _) => OnRescue(overviewView, new RoutedEventArgs());
        overviewView.ModeRouterRequested += (_, _) => OnSwitchRouter(overviewView, new RoutedEventArgs());
        overviewView.ModeHotspotRequested += (_, _) => OnSwitchHotspot(overviewView, new RoutedEventArgs());
        overviewView.HardenRequested += (_, _) => OnHarden(overviewView, new RoutedEventArgs());
        OverviewHost.Content = overviewView;
        SourceInitialized += (_, _) =>
        {
            var mica = NetPanel.Views.WindowBackdrop.TryApplyMica(this);
            NetPanel.Views.WindowBackdrop.ApplyTitleBarTheme(this, IsLightTheme());
            // 内容区目前是实色，Mica 在下面看不见；如实记录，别让人以为已可见（审核 S1）。
            AppPaths.Log("[窗口] 背景材质：" + (mica ? "已请求 Mica（内容区实色，D3 后可见）" : "实色（Win10/不支持，降级）"));
        };
        AppPaths.Ensure();
        RestoreWindowState();          // 记住上次大小/位置
        TxtBadge.Text = $"v{Updater.CurrentVersion()} · 网段自适应";   // 版本号跟着程序集走，不再写死
        AppPaths.Log($"窗口创建  {Ver.Text()}  数据目录={AppPaths.DataDir}");


        Loaded += async (_, _) =>
        {
            UpdateDisplayedVersions();
                        TxtFoot.Text = "正在初始化…";
            TxtFoot.ToolTip = $"数据目录：{AppPaths.DataDir}";
            await RefreshAsync();
            if (CurrentPage == "总览") _timer.Start();

            if (App.DeployWin != null)   // --deploywin=主机：直接开部署窗口（截图/自测）
            {
                var host = string.IsNullOrWhiteSpace(App.DeployWin)
                    ? RemoteConfig.Load().Host
                    : App.DeployWin!;
                new DeployWindow(host, RemoteConfig.Load().User) { Owner = this }.Show();
            }
        };
        _timer.Tick += async (_, _) => { _timer.Interval = RouterCtl.Backoff(TimeSpan.FromSeconds(15)); await RefreshAsync(); };
        _wanPoll.Tick += async (_, _) => { _wanPoll.Interval = RouterCtl.Backoff(TimeSpan.FromSeconds(10)); await LoadWanFailAsync(); };
        _sqmStatPoll.Tick += async (_, _) => await TickSqmStatAsync();
        _pageTick.Tick += async (_, _) => await PageTickAsync();
        _pageTick.Start();

        Deactivated += (_, _) => PauseRemoteTicks();       // 失焦：全部远端轮询停（Chrome/Grafana 同一套做法）
        StateChanged += (_, _) =>
        {
            if (WindowState == WindowState.Minimized) PauseRemoteTicks();
        };
        Activated += (_, _) =>
        {
            ResumeTicksForPage();
            if (CurrentPage == "总览" && (DateTime.Now - _lastNicProbe).TotalSeconds > 25)
                _ = WatchNicsAsync();
            if (CurrentPage == "设备") _ = RefreshScanCidrAsync();   // 换网回来顺手校正
        };
#if DEBUG
        _trafficVm = new NetPanel.ViewModels.TrafficViewModel(_lifeCts.Token, useDesignTimeData: true);
#else
        _trafficVm = new NetPanel.ViewModels.TrafficViewModel(_lifeCts.Token);
#endif
        TrafficHost.Content = new NetPanel.Views.TrafficView(_trafficVm);
        _diagnoseVm = new NetPanel.ViewModels.DiagnoseViewModel(null, _lifeCts.Token);
        DiagnoseHost.Content = new NetPanel.Views.DiagnoseView(_diagnoseVm);
#if DEBUG
        _wirelessVm = new NetPanel.ViewModels.WirelessViewModel(_lifeCts.Token, useSampleData: true);
#else
        _wirelessVm = new NetPanel.ViewModels.WirelessViewModel(_lifeCts.Token);
#endif
        WirelessHost.Content = new NetPanel.Views.WirelessView(_wirelessVm);
#if DEBUG
        _speedTestVm = new NetPanel.ViewModels.SpeedTestViewModel(_lifeCts.Token, useSampleData: true);
#else
        _speedTestVm = new NetPanel.ViewModels.SpeedTestViewModel(_lifeCts.Token);
#endif
        SpeedTestHost.Content = new NetPanel.Views.SpeedTestView(_speedTestVm);
#if DEBUG
        var systemUpdateService = SystemUpdateServiceDefaults.Create();
#else
        var systemUpdateService = new SystemUpdateService();
#endif
        _systemVm = new NetPanel.ViewModels.SystemViewModel(systemUpdateService, _lifeCts.Token);
        SystemHost.Content = new NetPanel.Views.SystemView(_systemVm);
#if DEBUG
        _aboutVm = new NetPanel.ViewModels.AboutViewModel(_cfg, useSampleData: true);
#else
        _aboutVm = new NetPanel.ViewModels.AboutViewModel(_cfg);
#endif
        _aboutVm.SettingsChanged = settings =>
        {
            _cfg.CloseToTray = settings.CloseToTray;
            _cfg.NotifyOnOffline = settings.NotifyOnOffline;
        };
        AboutHost.Content = new NetPanel.Views.AboutView(_aboutVm);
#if DEBUG
        _connectionVm = new NetPanel.ViewModels.ConnectionViewModel(_lifeCts.Token, useSampleData: true);
#else
        _connectionVm = new NetPanel.ViewModels.ConnectionViewModel(_lifeCts.Token);
#endif
        ConnectionHost.Content = new NetPanel.Views.ConnectionView(_connectionVm);
        _campusVm = new NetPanel.ViewModels.CampusViewModel(
            new CampusService(),
            _lifeCts.Token,
            () => Task.FromResult(NetPanel.Views.DangerConfirm.AskA(
                this,
                "校园网注销",
                "注销会中断校园网认证，可能影响共享设备的外网连接。",
                "可能暂时中断外网，持续时间取决于校园网响应。",
                "我知道注销会中断校园网连接")),
            (label, action, cancellationToken) => NetPanel.ViewModels.NetworkGate.RunAsync(label, action, cancellationToken),
            confirmLogin: () => Task.FromResult(NetPanel.Views.DangerConfirm.AskB(
                this, "校园网登录", "登录会向校园网认证服务提交当前账号信息。")));
        CampusHost.Content = new NetPanel.Views.CampusView(_campusVm);

        if (App.StartPage is string spRaw)
        {
            var sp = spRaw.Trim();
            sp = sp.ToLowerInvariant() switch
            {
                "ap" or "wifi" or "无线频段" => "无线",
                "网址检测" or "代理检测" or "游戏延迟" or "diag" => "诊断",
                "other" => "关于",
                "status" => "总览",
                "log" or "logs" => "日志",
                "nic" => "网卡",
                "device" => "设备",
                "traffic" => "流量",
                "conn" => "连接",
                "sys" => "系统",
                "campus" => "校园网",
                _ => sp,
            };
            var matched = false;
            foreach (var item in NavTabs.Items)
            {
                if (item is TabItem ti &&
                    (System.Windows.Automation.AutomationProperties.GetName(ti) ?? "") == sp)
                {
                    NavTabs.SelectedItem = ti;
                    matched = true;
                    break;
                }
            }
            AppPaths.Log($"[启动] --page={spRaw} 匹配={matched}");
        }
        InitDeviceTab();
        ApplyPageSurfaceBackground();
        InitTray();
        Closing += OnClosingToTray;
        Closed += (_, _) =>
        {
            SystemEvents.UserPreferenceChanged -= OnSystemPreferenceChanged;
            _tray?.Dispose();
            AppPaths.Log("窗口关闭");
        };
    }

    private void OnSystemPreferenceChanged(object? sender, UserPreferenceChangedEventArgs e)
    {
        Dispatcher.BeginInvoke(UpdateAppearance, DispatcherPriority.Normal);
    }

    private void ApplyPageSurfaceBackground()
    {
        var canvas = Application.Current.FindResource("BgCanvas") as Brush;

        foreach (var item in NavTabs.Items)
        {
            if (item is not TabItem tab || tab.Content is not ContentControl host || host.Content is not Control page)
                continue;

            page.SetResourceReference(Control.BackgroundProperty, "BgSurface");
            if (page is ContentControl contentPage && contentPage.Content is Panel panel && canvas != null && Equals(panel.Background, canvas))
                panel.SetResourceReference(Panel.BackgroundProperty, "BgSurface");
        }
    }

    private void UpdateDisplayedVersions()
    {
        var version = Updater.CurrentVersion();
        var pending = new Stack<DependencyObject>();
        pending.Push(this);

        while (pending.Count > 0)
        {
            var element = pending.Pop();
            if (element is TextBlock textBlock)
            {
                var bindingPath = BindingOperations.GetBinding(textBlock, TextBlock.TextProperty)?.Path?.Path;
                if (bindingPath == nameof(NetPanel.ViewModels.AboutViewModel.CurrentVersion))
                {
                    textBlock.SetCurrentValue(TextBlock.TextProperty, "v" + version);
                }
                else if (bindingPath == nameof(NetPanel.ViewModels.SystemViewModel.PanelCurrent))
                {
                    textBlock.SetCurrentValue(TextBlock.TextProperty, version);
                }
                else if (textBlock.Text.Length > 1 && textBlock.Text[0] == 'v' && Version.TryParse(textBlock.Text.AsSpan(1), out _))
                {
                    textBlock.SetCurrentValue(TextBlock.TextProperty, "v" + version);
                }
            }

            if (element is not Visual) continue;
            for (var index = VisualTreeHelper.GetChildrenCount(element) - 1; index >= 0; index--)
                pending.Push(VisualTreeHelper.GetChild(element, index));
        }
    }

    // 深色主题：按系统外观在运行时替换合并字典第 0 项（App.xaml 默认合并 Tokens.Light）。
    // 视图与全局样式里的颜色都已改为 DynamicResource，替换字典后会自动重新解析。
    private static readonly Uri LightTokensUri = new("pack://application:,,,/NetPanel;component/Themes/Tokens.Light.xaml", UriKind.Absolute);
    private static readonly Uri DarkTokensUri = new("pack://application:,,,/NetPanel;component/Themes/Tokens.Dark.xaml", UriKind.Absolute);
    private bool _appliedDarkTheme;   // App.xaml 默认合并的是 Light，故初始为 false

    private void UpdateAppearance()
    {
        var resources = Application.Current.Resources;
        var isLightTheme = IsLightTheme();
        NetPanel.Views.WindowBackdrop.ApplyTitleBarTheme(this, isLightTheme);
        var isOpaque = SystemParameters.HighContrast || !IsTransparencyEnabled();
        resources["MotionEnabled"] = SystemParameters.ClientAreaAnimation;

        // 先按系统外观整套切换令牌字典（浅色/深色），再在其上做侧栏/玻璃的运行时微调。
        if (_appliedDarkTheme != !isLightTheme)
        {
            var dict = new ResourceDictionary { Source = isLightTheme ? LightTokensUri : DarkTokensUri };
            if (resources.MergedDictionaries.Count == 0)
                resources.MergedDictionaries.Add(dict);
            else
                resources.MergedDictionaries[0] = dict;
            _appliedDarkTheme = !isLightTheme;
        }

        var tokens = resources.MergedDictionaries[0];

        if (isOpaque)
        {
            resources["color.light.glass.chrome"] = tokens["BgSurface"];
            resources["color.light.glass.nav"] = isLightTheme
                ? tokens["BgSurface"]
                : tokens["color.light.nav.bg"];
            resources["color.light.glass.overlay"] = tokens["BgSurface"];
        }
        else
        {
            resources.Remove("color.light.glass.chrome");
            resources.Remove("color.light.glass.nav");
            resources.Remove("color.light.glass.overlay");
        }

        resources["color.light.nav.bg"] = isLightTheme
            ? isOpaque ? tokens["BgSurface"] : tokens["color.light.glass.chrome"]
            : isOpaque ? tokens["color.light.nav.bg"] : tokens["color.light.glass.nav"];
        resources["color.light.nav.text"] = tokens[isLightTheme ? "TextSecondary" : "color.light.nav.text"];
        resources["color.light.nav.textDim"] = tokens[isLightTheme ? "TextTertiary" : "color.light.nav.textDim"];
        resources["color.light.nav.textStrong"] = tokens[isLightTheme ? "TextPrimary" : "color.light.nav.textStrong"];
        resources["color.light.nav.active"] = tokens[isLightTheme ? "BgSelected" : "color.light.nav.active"];
        resources["color.light.nav.hover"] = tokens[isLightTheme ? "OverlayHover" : "color.light.nav.hover"];
        resources["color.light.nav.indicator"] = tokens[isLightTheme ? "AccentFill" : "color.light.nav.indicator"];
    }

    private static bool IsLightTheme()
    {
        using var personalize = Registry.CurrentUser.OpenSubKey(
            @"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
        return personalize?.GetValue("AppsUseLightTheme") is not int enabled || enabled != 0;
    }

    private static bool IsTransparencyEnabled()
    {
        using var personalize = Registry.CurrentUser.OpenSubKey(
            @"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
        return personalize?.GetValue("EnableTransparency") is int enabled && enabled != 0;
    }

    // ---------------- 状态圆点 ----------------

    private static readonly BitmapImage DotOn  = new(new Uri("pack://application:,,,/icons/dot_online.png"));
    private static readonly BitmapImage DotOff = new(new Uri("pack://application:,,,/icons/dot_offline.png"));
    private static readonly BitmapImage DotWait = new(new Uri("pack://application:,,,/icons/dot_wait.png"));
    private static readonly BitmapImage DotBad = new(new Uri("pack://application:,,,/icons/dot_bad.png"));

    private static void SetDot(System.Windows.Controls.Image? img, string kind)
    {
        if (img == null) return;
        img.Source = kind switch
        {
            "on" => DotOn,
            "off" => DotOff,
            "bad" => DotBad,
            _ => DotWait,
        };
    }

    // ---------------- 托盘常驻 ----------------

    private void InitTray()
    {
        try
        {
            _tray = new TrayIcon(_cfg);
            _tray.ShowRequested += () =>
            {
                Show();
                if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
                Activate();
                Topmost = true; Topmost = false;   // 确保被拉到最前
            };
            _tray.SettingsChanged += c => _cfg = c;
            _tray.ExitRequested += () =>
            {
                _reallyExit = true;
                SaveWindowState();
                _tray?.Dispose();
                _tray = null;
                Close();
                Application.Current.Shutdown();
            };
        }
        catch (Exception ex)
        {
            AppPaths.Log("[托盘] 初始化失败: " + ex.Message);
        }
    }

    private void OnClosingToTray(object? sender, System.ComponentModel.CancelEventArgs e)
    {
        SaveWindowState();
        if (_reallyExit) return;
        if (!_cfg.CloseToTray)
        {
            AppPaths.Log("[托盘] 设置为直接退出，结束进程");
            return;
        }

        // 缩到托盘：窗口藏起来，采样和定时器都继续跑
        e.Cancel = true;
        Hide();
        _tray?.SetTooltip("网络面板（后台运行中）");
        _tray?.ShowMinimizedTip();
        AppPaths.Log("[托盘] 窗口已最小化到托盘，后台继续采样");
    }

    /// <summary>远端软路由连上 / 断掉：无条件写日志（带离线时长），气泡看开关</summary>
    private void NotifyLinkChange(bool online)
    {
        if (_lastMiniOnline is null || _lastMiniOnline == online)
        {
            _lastMiniOnline = online;
            return;
        }

        if (online)
        {
            var span = _offlineSince is { } t ? DateTime.Now - t : TimeSpan.Zero;
            var lasted = _offlineSince == null ? "" : $"（离线 {FormatSpan(span)}）";
            AppPaths.Log($"[提醒] 远端恢复在线{lasted}");
            _offlineSince = null;
            if (_cfg.NotifyOnOffline)
                _tray?.Balloon("软路由已连上", "远端重新可达，正常的网络状态。");
        }
        else
        {
            _offlineSince = DateTime.Now;
            AppPaths.Log("[提醒] 远端掉线");
            if (_cfg.NotifyOnOffline)
                _tray?.Balloon("软路由连不上", "远端地址不可达 —— 可能换了网络（不再连软路由热点）、机器关机，或校园网掉认证。点「一键诊断」看断在哪一层。", warn: true);
        }
        _lastMiniOnline = online;
    }

    /// <summary>把时长写成「2 小时 13 分」这种，短的就「3 分 12 秒」</summary>
    private static string FormatSpan(TimeSpan s)
    {
        if (s.TotalHours >= 1) return $"{(int)s.TotalHours} 小时 {s.Minutes} 分";
        if (s.TotalMinutes >= 1) return $"{s.Minutes} 分 {s.Seconds} 秒";
        return $"{Math.Max(1, s.Seconds)} 秒";
    }

    /// <summary>按页面给自动刷新节拍：设备 3 分钟、连接 3 分钟、日志 10 分钟；其它页不动</summary>
    private async Task PageTickAsync()
    {
        try
        {
            var page = CurrentPage;
            var now = DateTime.Now;

            if (page == "设备" && (now - _devAutoStamp).TotalSeconds >= 180)
            {
                _devAutoStamp = now;
                AppPaths.Log("[设备] 自动扫描（180 秒节拍）");
                await _deviceVm.RefreshAsync();
            }
            else if (page == "连接" && (now - _connAutoStamp).TotalSeconds >= 180)
            {
                _connAutoStamp = now;
                await RefreshAsync(manual: true);
            }
            else if (page == "日志" && (now - _logAutoStamp).TotalSeconds >= 600)
            {
                _logAutoStamp = now;
                _ = _logVm.RefreshAsync();
            }
        }
        catch (Exception ex) { AppPaths.Log("[自动刷新] " + ex.Message); }
    }



    // ---------------- 网口角色（WAN / LAN）----------------

    private bool _rolesLoading;

    private async Task LoadRolesAsync()
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtRoleInfo.Text = "软路由没连上"; return; }

        _rolesLoading = true;
        try
        {
            var (ok, detail) = await RouterCtl.RunAsync(cfg, "roles-get");
            if (!ok) { TxtRoleInfo.Text = "× " + detail; return; }

            string mode = "auto", wan = "", lan = "", wanAuto = "", lanAuto = "";
            var ifs = new List<(string Name, string Kind, string State, string Ip)>();
            foreach (var raw in detail.Split('\n'))
            {
                var line = raw.Trim();
                if (line.StartsWith("MODE=")) mode = line.Substring(5);
                else if (line.StartsWith("WAN_IF=")) wan = line.Substring(7);
                else if (line.StartsWith("LAN_IF=")) lan = line.Substring(7);
                else if (line.StartsWith("WAN_AUTO=")) wanAuto = line.Substring(9);
                else if (line.StartsWith("LAN_AUTO=")) lanAuto = line.Substring(9);
                else if (line.StartsWith("IF="))
                {
                    var parts = line.Substring(3).Split('|');
                    if (parts.Length >= 4)
                        ifs.Add((parts[0], parts[1], parts[3], parts.Length > 4 ? parts[4] : ""));
                }
            }

            CmbRoleWan.Items.Clear();
            CmbRoleLan.Items.Clear();
            foreach (var it in ifs)
            {
                var tag = it.Kind == "wifi" ? "无线" : "有线";
                var st = it.State == "AP" ? " · AP" : (it.State == "-" ? "" : " · " + it.State);
                var label = $"{it.Name}（{tag}{st}）";
                CmbRoleWan.Items.Add(new ComboBoxItem { Content = label, Tag = it.Name });
                CmbRoleLan.Items.Add(new ComboBoxItem { Content = label, Tag = it.Name });
            }
            SelectRole(CmbRoleWan, wan);
            SelectRole(CmbRoleLan, lan);

            var lanUsb = ifs.Where(i => i.Name.StartsWith("enx") && i.Ip.Length > 0).ToList();
            TxtLanUsb.Text = lanUsb.Count == 0
                ? "有线 LAN：未接（USB 网卡配成 LAN-USB 后，插线即用）"
                : "有线 LAN：" + string.Join(" · ", lanUsb.Select(i => $"{i.Name}  {i.Ip}"));

            TxtRoleInfo.Text = mode == "manual"
                ? $"手动：WAN={wan} LAN={lan}（自动探测：{wanAuto} / {lanAuto}）"
                : $"自动：WAN={wan} LAN={lan}";
        }
        catch (Exception ex) { TxtRoleInfo.Text = "× 解析失败：" + ex.Message; }
        finally { _rolesLoading = false; }
    }


    // ---------------- 系统页（服务 / 电源 / 更新 / 进程） ----------------







    // ---------------- 实时负载流（单条 ssh，3 秒一行，离页即停） ----------------





    // ---------------- 系统调优（BBR / 日志 / DNS / 频段） ----------------







    /// <summary>设备流量：sample=true 时先让远端立刻采一次，再取汇总</summary>


    private DateTime _usageAt = DateTime.MinValue;

    /// <summary>本月流量合计（软路由按天落盘，只读汇总）</summary>


    /// <summary>24 根柱：每小时一组，绿色下行、蓝色上行</summary>




    // ---------------- 窗口位置/大小记忆 ----------------

    private void RestoreWindowState()
    {
        try
        {
            var f = System.IO.Path.Combine(AppPaths.DataDir, "window.json");
            if (!File.Exists(f)) return;
            var o = System.Text.Json.JsonDocument.Parse(File.ReadAllText(f)).RootElement;
            double w = o.GetProperty("w").GetDouble(), h = o.GetProperty("h").GetDouble();
            double x = o.GetProperty("x").GetDouble(), y = o.GetProperty("y").GetDouble();
            bool max = o.GetProperty("max").GetBoolean();

            // 窗口太小会把设备表挤到横向滚动，这里直接夹到最小可用尺寸
            Width = Math.Max(MinWidth, w);
            Height = Math.Max(MinHeight, h);

            // 位置必须落在可见屏幕里，否则保持居中
            double sw = SystemParameters.VirtualScreenWidth, sh = SystemParameters.VirtualScreenHeight;
            if (x > -50 && y > -20 && x < sw - 200 && y < sh - 150)
            {
                WindowStartupLocation = WindowStartupLocation.Manual;
                Left = x; Top = y;
            }
            if (max) WindowState = WindowState.Maximized;
        }
        catch { /* 配置坏了就用默认值，不打扰用户 */ }
    }

    private void SaveWindowState()
    {
        try
        {
            var b = WindowState == WindowState.Maximized
                ? RestoreBounds
                : new Rect(Left, Top, Width, Height);
            Directory.CreateDirectory(AppPaths.DataDir);
            var json = $"{{\"w\":{b.Width},\"h\":{b.Height},\"x\":{b.Left},\"y\":{b.Top},\"max\":{(WindowState == WindowState.Maximized ? "true" : "false")}}}";
            File.WriteAllText(System.IO.Path.Combine(AppPaths.DataDir, "window.json"), json);
        }
        catch { }
    }


    // ---------------- 连接 / 部署 ----------------




    /// <summary>连接页右上「刷新状态」：刷完在这页给个反馈，不用切到状态页看</summary>

    /// <summary>切到「连接」页时静默探一次地址（不阻塞、只探一次）</summary>
    /// <summary>当前页名（按 AutomationProperties.Name 取，插页不会串位）</summary>
    private string CurrentPage =>
        (NavTabs.SelectedItem as TabItem)?.GetValue(System.Windows.Automation.AutomationProperties.NameProperty) as string ?? "";

    /// <summary>按页名切换导航（状态页里点数字跳转用）</summary>
    private void GoPage(string page)
    {
        if (string.IsNullOrWhiteSpace(page)) return;
        foreach (var item in NavTabs.Items)
            if (item is TabItem ti &&
                (System.Windows.Automation.AutomationProperties.GetName(ti) ?? "") == page)
            {
                NavTabs.SelectedItem = ti;
                AppPaths.Log($"[状态] 点数字跳转 → {page}");
                return;
            }
    }


    private void OnNavChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!ReferenceEquals(e.Source, NavTabs)) return;   // 子页签（诊断/无线）也会冒泡，必须只认导航栏
        var page = CurrentPage;
        Dispatcher.BeginInvoke(UpdateDisplayedVersions, DispatcherPriority.Loaded);

        // 状态页：切进来顺手查一次远端网口（一次 ssh，不常驻）
        if (page == "总览" && (DateTime.Now - _lastNicProbe).TotalSeconds > 25)
            _ = WatchNicsAsync();

        // 代理检测页：进来开始实时刷新，离开就停（省资源）
        if (page == "总览") { _timer.Interval = TimeSpan.FromSeconds(15); _timer.Start(); }
        else _timer.Stop();

        // 诊断页 · 代理与出口 子页签：可见才起实时刷新

        // 无线页 · AP 设置 子页签：进页开始 2 秒热检测，离页立刻停


        // 设备页：进来按当前网络重填扫描网段（换过网就不会再扫旧网段），并读取固定租约
        if (page == "设备")
        {
            _ = RefreshScanCidrAsync();
            _deviceVm.LoadPinsCommand.Execute(null);
        }

        // 网卡页：只在看得见时做热插拔轮询（8 秒一次本地查询），切走立刻停
        _wanPoll.Stop();
        _sqmStatPoll.Stop();
        SqmChart?.Reset();                     // 离页清空曲线，回来重新采样
        if (page == "网卡")
        {
            _ = _localAdaptersVm.RefreshAsync(); _ = LoadRolesAsync(); _ = LoadWanFailAsync(); _ = LoadSqmAsync();
            _ = RefreshRoutesAsync();
            _wanPoll.Start();
            _sqmUpPrev = -1; _sqmDownPrev = -1; _sqmPrevAt = DateTime.MinValue;
            _sqmStatPoll.Start();
        }


    }

    /// <summary>诊断页内部切页签：代理实时刷新跟着起停</summary>

    /// <summary>无线页内部切页签：AP 热检测跟着起停</summary>


    /// <summary>自动探测远端地址（不阻塞界面，可随时再点取消）</summary>




    /// <summary>把 zip 解到临时目录，返回包含 install.sh 的那层目录</summary>






    // ---------------- 代理检测 ----------------

    // ---------------- 无线频段 ----------------






    /// <summary>按当前频段重建信道下拉（自动 + 实测可用信道）</summary>





    // ---------------- 版本更新 ----------------





















    /// <summary>导出配置备份：远端只读打包 → scp 拉回本机</summary>

    /// <summary>导出配置备份：走 ctl 触发远端新备份（带 manifest），再下载到本机</summary>

    /// <summary>从备份包恢复配置：上传 → ctl 恢复（远端自带 pre-restore 备份与自检）</summary>

    /// <summary>检查配置漂移（对比最近快照，只读）</summary>



    /// <summary>静默探测：只在切回状态页/窗口重新激活时用一次 ssh 比对，不常驻轮询</summary>
    private async Task WatchNicsAsync()
    {
        if (_probingNic || _busy) return;
        _probingNic = true;
        try
        {
            var rc = RemoteConfig.Load();
            if (!rc.IsConfigured) return;

            var names = await StatusGather.RemoteNicNamesAsync(rc);
            if (string.IsNullOrEmpty(names)) return;

            var real = names.Split(new[] { ' ', '\n', '\r', '\t' }, StringSplitOptions.RemoveEmptyEntries)
                            .Where(n => !(n.StartsWith("docker") || n.StartsWith("veth") || n.StartsWith("br-")
                                       || n.StartsWith("virbr") || n.StartsWith("tun") || n.StartsWith("tap")
                                       || n.StartsWith("ifb") || n.StartsWith("vxlan") || n == "lo"))
                            .OrderBy(n => n, StringComparer.Ordinal).ToArray();
            var set = string.Join(",", real);
            _lastNicProbe = DateTime.Now;

            if (_lastNicSet != "" && set != _lastNicSet)
            {
                var added = real.Except(_lastNicSet.Split(',', StringSplitOptions.RemoveEmptyEntries)).ToArray();
                var removed = _lastNicSet.Split(',', StringSplitOptions.RemoveEmptyEntries).Except(real).ToArray();
                AppPaths.Log($"[网口] 变化：新增「{string.Join("、", added)}」 消失「{string.Join("、", removed)}」");
                await RefreshAsync(false);          // 变了才整页刷新，刷新里会写绿字提示
                return;
            }
            _lastNicSet = set;
        }
        catch (Exception ex) { AppPaths.Log("[网口] 探测异常: " + ex.Message); }
        finally { _probingNic = false; }
    }

    private Task<bool> ConfirmLocalAdapterToggleAsync(
        LocalAdapterInfo adapter, bool enable, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var title = enable ? "启用网卡" : "禁用网卡";
        return Task.FromResult(NetPanel.Views.DangerConfirm.AskA(
            this,
            title,
            enable
                ? $"启用本机网卡「{adapter.Name}」，Windows 将重新检测此网络接口并可能调整网络路径。"
                : $"禁用本机网卡「{adapter.Name}」。如果当前网络连接经过此网卡，本机网络和远端管理连接会中断。",
            enable
                ? "可能短暂改变当前网络路径。"
                : "可能立即断开网络。请准备其他网络通道，或确保能重新启用此网卡。",
            enable ? "我知道这会改变网络路径" : "我知道这会断开网络"));
    }



    /// <summary>从 "45% 已用 · 剩 3.2G" 这类文本里取出百分比。</summary>
    private static double? ParseFirstPct(string s)
    {
        if (string.IsNullOrEmpty(s)) return null;
        var m = System.Text.RegularExpressions.Regex.Match(s, @"(\d+(?:\.\d+)?)\s*%");
        return m.Success && double.TryParse(m.Groups[1].Value, out var v) ? v : null;
    }

    /// <summary>状态页（总览）刷新：数据与渲染交给 OverviewViewModel/OverviewView，这里只同步窗口头/脚。</summary>
    private async Task RefreshAsync(bool manual = false)
    {
        if (_busy) return;
        _busy = true;
        TxtHint.Text = "正在刷新…";
        try
        {
            await _overviewVm.RefreshAsync();

            _overviewVm.ModeText = StatusGather.LastMode switch
            {
                "router" => "当前：软路由（AP）",
                "hotspot" => "当前：热点模式（客户端）",
                _ => "当前：— 读不到（远端没连上？）",
            };
            _islandVm.RefreshConnectionStatus();

            if (_overviewVm.HasError)
            {
                TxtHint.Text = "刷新失败";
                TxtFoot.Text = _overviewVm.ErrorReason;
                return;
            }

            TxtHint.Text = _overviewVm.IsOnline ? "远端已连接" : "远端未连接";
            SetDot(ImgDotLink, _overviewVm.IsOnline ? "on" : "off");
            TxtFoot.Text = _overviewVm.IsOnline ? "● 软路由在线" : "○ 软路由离线";
            TxtFoot.Text += "  ·  " + (manual ? "已手动刷新 " : "自动刷新 ") + _overviewVm.LastRefreshText;
            TxtFoot.ToolTip = $"数据目录：{AppPaths.DataDir}";
            NotifyLinkChange(_overviewVm.IsOnline);
        }
        catch (Exception ex)
        {
            AppPaths.Log("刷新异常: " + ex);
            _islandVm.RefreshConnectionStatus();
            TxtHint.Text = "刷新失败";
            TxtFoot.Text = "刷新失败：" + ex.Message;
        }
        finally
        {
            _busy = false;
        }
    }


}

