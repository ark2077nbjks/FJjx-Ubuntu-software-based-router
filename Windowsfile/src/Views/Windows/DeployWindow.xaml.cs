using System.Windows;
using NetPanel.Services;

namespace NetPanel.Views.Windows;

public partial class DeployWindow : Window
{
    private CancellationTokenSource? _cts;
    private bool _running;

    public DeployWindow(string host, string user)
    {
        InitializeComponent();
        TxtHost.Text = host;
        TxtUser.Text = string.IsNullOrWhiteSpace(user) ? "" : user;
        TxtSsid.ToolTip = "留空则沿用远端现有配置；首次安装按设备 MAC 后四位生成 GrayRouter 热点名。";
        TxtLanIp.ToolTip = "留空则沿用远端现有配置；首次安装自动选择 LAN 网关。";
        CmbTopo.SelectedIndex = 0;
    }

    private void Log(string s)
    {
        if (!Dispatcher.CheckAccess()) { Dispatcher.Invoke(() => Log(s)); return; }
        TxtLog.AppendText($"{DateTime.Now:HH:mm:ss}  {s}{Environment.NewLine}");
        try { AppPaths.Log("[部署] " + s); } catch { }
        TxtLog.ScrollToEnd();
    }

    private void Step(int i, int n, string title)
    {
        if (!Dispatcher.CheckAccess()) { Dispatcher.Invoke(() => Step(i, n, title)); return; }
        PbStep.Maximum = n;
        PbStep.Value = Math.Min(i, n);
        TxtStep.Text = $"第 {i}/{n} 步 · {title}";
        TxtPct.Text = $"{i * 100 / Math.Max(n, 1)}%";
    }

    private async void OnStart(object sender, RoutedEventArgs e)
    {
        if (_running) return;

        var o = new DeployOptions
        {
            Host = TxtHost.Text.Trim(),
            User = TxtUser.Text.Trim(),
            SshPassword = PwSsh.Password,
            SudoPassword = PwSudo.Password,
            Topology = (CmbTopo.SelectedItem as System.Windows.Controls.ComboBoxItem)?.Tag?.ToString() ?? "A",
            Ssid = TxtSsid.Text.Trim(),
            WifiPass = PwWifi.Password,
            LanIp = TxtLanIp.Text.Trim(),
            DryRun = ChkDry.IsChecked == true,
        };

        var bad = o.Validate();
        if (bad != "") { Log("× " + bad); return; }

        if (!o.DryRun)
        {
            // A 类：一键部署会改远端网络配置，走三段确认（默认「取消」）。
            if (!NetPanel.Views.DangerConfirm.AskA(this, "一键部署",
                    $"将向 {o.User}@{o.Host} 上传安装包并部署，过程中会改网络配置、可能重启远端服务。",
                    "部署期间远端可能短暂断网", "我知道这会改动远端网络")) return;
        }

        _running = true;
        BtnStart.IsEnabled = false;
        BtnClose.IsEnabled = false;
        PbStep.Value = 0;
        TxtLog.Clear();
        Log($"开始部署 → {o.User}@{o.Host}" + (o.DryRun ? "（演练模式）" : ""));
        _cts = new CancellationTokenSource();

        try
        {
            // M1：部署期间占全局网络锁，避免主窗口还能同时改网。
            // 关闭/取消时 _cts 取消，传入的 ct 由 NetworkGate 传入，两者任一取消都能中断远端部署。
            DeployResult? res = null;
            var outcome = await NetPanel.ViewModels.NetworkGate.RunAsync("一键部署", async ct =>
            {
                using var linked = CancellationTokenSource.CreateLinkedTokenSource(_cts.Token, ct);
                var dep = new SshDeploy(Log, Step);
                res = await Task.Run(() => dep.RunAsync(o, linked.Token), linked.Token);
                return (res.Ok, res.Message);
            });

            if (!outcome.Ran)
            {
                Log("× " + outcome.Detail);   // 锁被其他网络操作占用
                return;
            }
            if (res is null)
            {
                Log("× " + outcome.Detail);   // 已取消或执行异常，没有部署结果
                return;
            }

            Log("");
            if (res.Checks.Count > 0)
            {
                var ok = res.Checks.Count(c => c.Ok);
                Log($"自检结果：{ok}/{res.Checks.Count} 通过");
                foreach (var c in res.Checks) Log($"   {(c.Ok ? "√" : "×")} {c.Name}  {c.Detail}");
            }
            Log((res.Ok ? "√ " : "× ") + res.Message);

            if (res.Ok)
            {
                PbStep.Value = PbStep.Maximum;
                TxtStep.Text = "部署完成";
                TxtPct.Text = "100%";
                TxtStep.Foreground = System.Windows.Media.Brushes.SeaGreen;
            }
            else
            {
                TxtStep.Text = "没完全成功";
                TxtStep.Foreground = System.Windows.Media.Brushes.IndianRed;
            }
        }
        catch (Exception ex)
        {
            Log("× 出错了：" + ex.Message);
        }
        finally
        {
            _running = false;
            BtnStart.IsEnabled = true;
            BtnClose.IsEnabled = true;
            PwSsh.Clear();
            PwSudo.Clear();
            _cts?.Dispose();
            _cts = null;
        }
    }

    private void OnClose(object sender, RoutedEventArgs e)
    {
        if (_running)
        {
            var r = MessageBox.Show("还在部署，现在关掉会中断（远端可能停在半装状态）。\n确定要关吗？",
                "正在部署", MessageBoxButton.YesNo, MessageBoxImage.Warning, MessageBoxResult.No);
            if (r != MessageBoxResult.Yes) return;
            _cts?.Cancel();
        }
        Close();
    }

    protected override void OnClosed(EventArgs e)
    {
        _cts?.Cancel();
        base.OnClosed(e);
    }
}
