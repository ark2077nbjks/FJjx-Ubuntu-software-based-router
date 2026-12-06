using System.IO;
using NetPanel.Models;
using System.Text.Json;
using System.Collections.Generic;
using System.Text;
using System.Windows;
using System.Windows.Controls;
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

public partial class MainWindow
{
    // ---------------- 网卡页 ----------------


    /// <summary>网卡热插拔检测：名字集合变了就提示并自动刷新列表</summary>
    // ── 智能队列（cake）：开关 / 测速填带宽 ─────────────────────────────
    private bool _sqmBusy;

    private void SetSqmBusy(bool busy)
    {
        _sqmBusy = busy;
        BtnSqmApply.IsEnabled = !busy;
        BtnSqmClear.IsEnabled = !busy;
        BtnSqmMeasure.IsEnabled = !busy;
        BtnSqmMeasure.Content = busy ? "测量中…" : "测一下带宽";
    }

    /// <summary>cake 实时读数（只在「网卡」页跑，每 2 秒一次，只读）</summary>
    private async Task TickSqmStatAsync()
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtSqmStat.Text = ""; SqmChart?.Reset(); return; }
        // SQM 统计是高频只读数据，不该占 ctl 命令通道（会挤掉备份等有副作用的命令）。
        // 直接走 ssh 读远端脚本输出（sqm stats 不需要 root）。
        var (rc, outp, errp) = await Remote.RunAsync("ssh.exe",
            Remote.BaseArgs(cfg, true) + cfg.Target + " \"bash /usr/local/bin/grayrouter-sqm.sh stats 2>/dev/null\"");
        if (rc != 0 || string.IsNullOrWhiteSpace(outp))
        {
            TxtSqmStat.Text = "实时读数不可用";
            return;
        }

        try
        {
            using var doc = System.Text.Json.JsonDocument.Parse(ExtractJson(outp));
            var rootEl = doc.RootElement;
            if (!rootEl.TryGetProperty("enabled", out var en) || en.GetInt32() != 1)
            {
                TxtSqmStat.Text = "（未开启整形，没有实时读数）";
                SqmChart?.Reset();
                _sqmUpPrev = -1; _sqmDownPrev = -1;
                return;
            }

            long upB = rootEl.TryGetProperty("up_bytes", out var u) ? u.GetInt64() : 0;
            long downB = rootEl.TryGetProperty("down_bytes", out var d) ? d.GetInt64() : 0;
            long upDrop = rootEl.TryGetProperty("up_drops", out var ud) ? ud.GetInt64() : 0;
            long downDrop = rootEl.TryGetProperty("down_drops", out var dd) ? dd.GetInt64() : 0;
            long upBack = rootEl.TryGetProperty("up_backlog", out var ub) ? ub.GetInt64() : 0;
            long downBack = rootEl.TryGetProperty("down_backlog", out var db) ? db.GetInt64() : 0;

            var now = DateTime.UtcNow;
            if (_sqmUpPrev >= 0 && _sqmPrevAt != DateTime.MinValue)
            {
                var sec = Math.Max(0.5, (now - _sqmPrevAt).TotalSeconds);
                var upMb = (upB - _sqmUpPrev) * 8 / 1_000_000.0 / sec;
                var downMb = (downB - _sqmDownPrev) * 8 / 1_000_000.0 / sec;
                if (upMb < 0) upMb = 0;
                if (downMb < 0) downMb = 0;
                SqmChart?.Push(downMb, upMb);
                TxtSqmStat.Text =
                    $"实时：↑ {upMb:F1} / ↓ {downMb:F1} Mbit/s · 队列 ↑{upBack / 1024} / ↓{downBack / 1024} KB" +
                    (_sqmOrZero(upDrop) + _sqmOrZero(downDrop) > 0 ? $" · 丢包 ↑{upDrop} ↓{downDrop}" : " · 丢包 0");
            }
            else
            {
                TxtSqmStat.Text = "实时：采集中…";
            }

            _sqmUpPrev = upB; _sqmDownPrev = downB; _sqmPrevAt = now;
        }
        catch { TxtSqmStat.Text = "实时读数解析失败"; }
    }

    private static long _sqmOrZero(long v) => v < 0 ? 0 : v;

    /// <summary>路由追踪 / 路径 MTU（并进诊断页，温和发包）</summary>

    private async Task LoadSqmAsync()
    {
        if (_sqmBusy) return;
        SpnSqm.Visibility = Visibility.Visible;
        try
        {
            var cfg = RemoteConfig.Load();
            if (!cfg.IsConfigured) { TxtSqmState.Text = "软路由没连上"; return; }

            var (ok, detail) = await RouterCtl.RunAsync(cfg, "sqm-get");
            if (!ok) { TxtSqmState.Text = "× " + detail; return; }

            string? json = null;
            foreach (var raw in detail.Split('\n'))
                if (raw.TrimStart().StartsWith("{")) json = raw.Trim();
            if (json == null) { TxtSqmState.Text = "读不到状态"; return; }

            using var doc = System.Text.Json.JsonDocument.Parse(json);
            var r = doc.RootElement;
            int enabled = r.TryGetProperty("enabled", out var e1) ? e1.GetInt32() : 0;
            int down = r.TryGetProperty("down", out var d1) ? d1.GetInt32() : 0;
            int up = r.TryGetProperty("up", out var u1) ? u1.GetInt32() : 0;
            string wan = r.TryGetProperty("wan", out var w1) ? (w1.GetString() ?? "") : "";
            bool upOn = r.TryGetProperty("up_on", out var o1) && o1.GetInt32() == 1;
            bool downOn = r.TryGetProperty("down_on", out var o2) && o2.GetInt32() == 1;

            if (down > 0 && !TxtSqmDown.IsKeyboardFocusWithin) TxtSqmDown.Text = (down / 1000).ToString();
            if (up > 0 && !TxtSqmUp.IsKeyboardFocusWithin) TxtSqmUp.Text = (up / 1000).ToString();

            if (enabled == 1 && upOn && downOn)
            {
                TxtSqmState.Text = $"已开启 · 下 {down / 1000} / 上 {up / 1000} Mbit · {wan}";
                TxtSqmState.Foreground = new SolidColorBrush(Color.FromRgb(0x04, 0x78, 0x57));
            }
            else if (enabled == 1)
            {
                TxtSqmState.Text = $"配置已开但没挂上（上行 {(upOn ? "✓" : "×")} / 下行 {(downOn ? "✓" : "×")}）";
                TxtSqmState.Foreground = new SolidColorBrush(Color.FromRgb(0xB9, 0x1C, 0x1C));
            }
            else
            {
                TxtSqmState.Text = "未开启";
                TxtSqmState.Foreground = new SolidColorBrush(Color.FromRgb(0x8A, 0x99, 0xB8));
            }
        }
        catch (Exception ex) { TxtSqmState.Text = "× " + ex.Message; }
        finally { SpnSqm.Visibility = Visibility.Collapsed; }
    }

    private async void OnSqmApply(object sender, RoutedEventArgs e)
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtSqmState.Text = "软路由没连上"; return; }
        if (!int.TryParse(TxtSqmDown.Text.Trim(), out int d) || d <= 0 || d > 10000)
        { TxtSqmState.Text = "下行要填 1~10000 之间的整数"; return; }
        if (!int.TryParse(TxtSqmUp.Text.Trim(), out int u) || u <= 0 || u > 10000)
        { TxtSqmState.Text = "上行要填 1~10000 之间的整数"; return; }

        var ask = MessageBox.Show(
            $"按 下行 {d} Mbit / 上行 {u} Mbit 启用智能队列？\n\n立即生效、不会断网。填大了没效果，填小了会限速。",
            "启用智能队列", MessageBoxButton.OKCancel, MessageBoxImage.Question);
        if (ask != MessageBoxResult.OK) return;

        SetSqmBusy(true);
        try
        {
            var (ok, detail) = await RouterCtl.RunAsync(cfg, $"sqm-apply {d} {u}");
            if (!ok) { TxtSqmState.Text = "× " + detail; Toast("启用失败：" + detail, false); }
            else Toast($"智能队列已启用：↓{d} / ↑{u} Mbit");
        }
        finally { SetSqmBusy(false); }
        await LoadSqmAsync();
    }

    private async void OnSqmClear(object sender, RoutedEventArgs e)
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtSqmState.Text = "软路由没连上"; return; }
        var ask = MessageBox.Show("关闭智能队列，恢复系统默认排队？\n\n立即生效，不会断网。",
            "关闭智能队列", MessageBoxButton.OKCancel, MessageBoxImage.Question);
        if (ask != MessageBoxResult.OK) return;

        SetSqmBusy(true);
        try
        {
            var (ok, detail) = await RouterCtl.RunAsync(cfg, "sqm-clear");
            if (!ok) { TxtSqmState.Text = "× " + detail; Toast("关闭失败：" + detail, false); }
            else Toast("已关闭整形，恢复系统默认排队");
        }
        finally { SetSqmBusy(false); }
        await LoadSqmAsync();
    }

    private async void OnSqmMeasure(object sender, RoutedEventArgs e)
    {
        var cfg = RemoteConfig.Load();
        if (!cfg.IsConfigured) { TxtSqmState.Text = "软路由没连上"; return; }
        SetSqmBusy(true);
        TxtSqmState.Text = "测速中，约 10 秒…";
        try
        {
            var (ok, detail) = await RouterCtl.RunAsync(cfg, "sqm-measure");
            if (!ok) { TxtSqmState.Text = "× " + detail; return; }

            string? rec = null, real = null;
            foreach (var raw in detail.Split('\n'))
            {
                var line = raw.Trim();
                int i = line.IndexOf("实测下行：", StringComparison.Ordinal);
                if (i >= 0) real = line.Substring(i + 5).Trim();
                i = line.IndexOf("建议整形值：", StringComparison.Ordinal);
                if (i >= 0) rec = line.Substring(i + 6).Trim();
            }
            var digits = new string((rec ?? "").TakeWhile(char.IsDigit).ToArray());
            if (int.TryParse(digits, out int kbit) && kbit > 0)
            {
                int mbit = Math.Max(1, kbit / 1000);
                TxtSqmDown.Text = mbit.ToString();
                TxtSqmUp.Text = mbit.ToString();
                TxtSqmState.Text = $"实测 {real}，已填 {mbit} Mbit，点「应用」生效";
                Toast($"实测 {real}，已填入 {mbit} Mbit");
            }
            else TxtSqmState.Text = "测速没拿到结果，手工填吧";
        }
        finally { SetSqmBusy(false); }
    }
}
