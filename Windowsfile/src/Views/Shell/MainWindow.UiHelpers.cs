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
    // 旧版 Win10 风格图标名 → Lucide 开源图标名（统一走 icons/ui_*.png，按 24/32 两档渲染）
    private static readonly Dictionary<string, string> LegacyIconMap = new()
    {
        ["link_w"] = "link",
        ["link"] = "link",
        ["shield_check_w"] = "shield-check",
        ["shield_check"] = "shield-check",
        ["shield_x"] = "shield-x",
    };

    private static string UiIconTone(string icon, Color? color)
    {
        if (icon.EndsWith("_w")) return "white";
        if (color is Color c)
        {
            if (c.R > 190 && c.G < 120) return "red";
            if (c.B > c.R + 40) return "blue";
            if (c.R > 235 && c.G > 235 && c.B > 235) return "white";
        }
        return "dark";
    }

    private static UIElement IconText(string icon, string text, Color? color = null, double iconSize = 15)
    {
        var sp = new StackPanel { Orientation = Orientation.Horizontal };
        ImageSource src;
        if (LegacyIconMap.TryGetValue(icon, out var lucide))
        {
            int px = iconSize <= 24 ? 24 : 32;
            string tone = UiIconTone(icon, color);
            src = new BitmapImage(new Uri($"pack://application:,,,/icons/ui_{lucide}_{px}_{tone}.png"));
        }
        else
        {
            src = new BitmapImage(new Uri($"pack://application:,,,/icons/{icon}.png"));
        }
        sp.Children.Add(new Image
        {
            Source = src,
            Width = iconSize,
            Height = iconSize,
            Margin = new Thickness(0, 0, 5, 0),
            VerticalAlignment = VerticalAlignment.Center
        });
        sp.Children.Add(new TextBlock
        {
            Text = text,
            VerticalAlignment = VerticalAlignment.Center,
            Foreground = color == null ? Brushes.Black : new SolidColorBrush(color.Value)
        });
        return sp;
    }

    // ---------------- WiFi 页 ----------------




    /// <summary>没有位置服务时的降级：列出已保存的网络、可直接连接</summary>







    // ---------------- 网址连通性 ----------------




    /// <summary>右下角轻提示（成功/失败），3 秒自动消失。</summary>
    private void Toast(string text, bool ok = true, int seconds = 3) => UiFeedback.Toast(this, text, ok, seconds);

    private void UpdateDevEmpty()
    {
        if (TxtDevEmpty == null) return;
        TxtDevEmpty.Visibility = (_devices == null || _devices.Count == 0)
            ? Visibility.Visible : Visibility.Collapsed;
    }







    private static string Csv(string v)
    {
        if (string.IsNullOrEmpty(v)) return "";
        return v.Contains(',') || v.Contains('"') || v.Contains('\n')
            ? "\"" + v.Replace("\"", "\"\"") + "\""
            : v;
    }


    /// <summary>诊断页没有任何检测结果时给一句引导（空状态）</summary>


    // ---------------- 游戏延迟页 ----------------




    // ---------------- 测速页 ----------------

    /// <summary>后台把每个测速源的 IP 解析出来（单域名 3 秒超时，个别域名慢不拖累整体）</summary>



    /// <summary>普通一行：图标 + 标签 + 值</summary>
    private FrameworkElement BuildRow(NetPanel.Services.StatusRow row)
    {
        var g = new Grid { Margin = new Thickness(0, 1, 0, 1) };
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(20) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(78) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        // 有没有图标都占同一格，保证所有行结构一致、标签列永远对齐
        FrameworkElement iconCell;
        if (!string.IsNullOrEmpty(row.Icon))
            iconCell = new Image
            {
                Source = new BitmapImage(new Uri($"pack://application:,,,/icons/{row.Icon}")),
                Width = 14, Height = 14,
                VerticalAlignment = VerticalAlignment.Top,
                Margin = new Thickness(0, 3, 0, 0),
            };
        else
            iconCell = new Border { Width = 14, Height = 14 };
        Grid.SetColumn(iconCell, 0);
        g.Children.Add(iconCell);

        var lbl = new TextBlock
        {
            Text = row.Label,
            FontSize = 12.5,
            Foreground = new SolidColorBrush(Color.FromRgb(0x8A, 0x94, 0xA3)),
            TextAlignment = TextAlignment.Right,
            HorizontalAlignment = HorizontalAlignment.Right,
            Margin = new Thickness(0, 0, 10, 0),
            VerticalAlignment = VerticalAlignment.Top,
        };
        var val = new TextBlock
        {
            Text = row.Value,
            FontSize = 12.5,
            Foreground = new SolidColorBrush(row.Sub ? Color.FromRgb(0x6B, 0x72, 0x80) : Color.FromRgb(0x1E, 0x2A, 0x3B)),
            TextWrapping = row.Sub ? TextWrapping.NoWrap : TextWrapping.Wrap,
            TextTrimming = row.Sub ? TextTrimming.CharacterEllipsis : TextTrimming.None,
            LineHeight = 19,
            ToolTip = row.Value,
        };

        // 可点数字（对标爱快「点数字跳转」）：主色 + 手型 + 悬停下划线
        if (!string.IsNullOrEmpty(row.Click))
        {
            var target = row.Click;
            val.Foreground = new SolidColorBrush(Color.FromRgb(0x2D, 0x8C, 0xFF));
            val.Cursor = System.Windows.Input.Cursors.Hand;
            val.ToolTip = $"点一下跳到「{target}」";
            val.TextDecorations = null;
            val.MouseEnter += (_, _) => val.TextDecorations = TextDecorations.Underline;
            val.MouseLeave += (_, _) => val.TextDecorations = null;
            val.MouseLeftButtonUp += (_, e) => { GoPage(target); e.Handled = true; };
        }
        Grid.SetColumn(lbl, 1);
        Grid.SetColumn(val, 2);
        g.Children.Add(lbl);
        g.Children.Add(val);
        return g;
    }

    /// <summary>可折叠组：一行灰底标题 + 箭头，点一下展开/收起（默认收起）</summary>
    private FrameworkElement BuildCollapsible(NetPanel.Services.StatusRow row)
    {
        var wrap = new StackPanel();

        var hg = new Grid();
        hg.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        hg.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

        var txt = new TextBlock
        {
            Text = row.Label + "  " + row.Value,
            FontSize = 12.5,
            Foreground = new SolidColorBrush(Color.FromRgb(0x3A, 0x45, 0x58)),
            VerticalAlignment = VerticalAlignment.Center,
        };
        var arrow = new TextBlock
        {
            Text = "▸",
            FontSize = 11,
            Foreground = new SolidColorBrush(Color.FromRgb(0x8A, 0x99, 0xB8)),
            Margin = new Thickness(8, 0, 2, 0),
            VerticalAlignment = VerticalAlignment.Center,
        };
        Grid.SetColumn(txt, 0);
        Grid.SetColumn(arrow, 1);
        hg.Children.Add(txt);
        hg.Children.Add(arrow);

        var head = new Button
        {
            Content = hg,
            Background = new SolidColorBrush(Color.FromRgb(0xF4, 0xF6, 0xFA)),
            BorderBrush = new SolidColorBrush(Color.FromRgb(0xE1, 0xE6, 0xEF)),
            BorderThickness = new Thickness(1),
            Padding = new Thickness(9, 4, 9, 4),
            Margin = new Thickness(0, 2, 0, 0),
            Cursor = System.Windows.Input.Cursors.Hand,
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            ToolTip = "点一下展开 / 收起",
        };
        System.Windows.Automation.AutomationProperties.SetName(head, (row.Label + " " + row.Value).Trim());

        var body = new StackPanel
        {
            Visibility = Visibility.Collapsed,
            Margin = new Thickness(10, 3, 0, 2),
        };
        foreach (var kid in row.Children!) body.Children.Add(BuildRow(kid));

        head.Click += (_, _) =>
        {
            var show = body.Visibility != Visibility.Visible;
            body.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
            arrow.Text = show ? "▾" : "▸";
        };

        wrap.Children.Add(head);
        wrap.Children.Add(body);
        return wrap;
    }


    private static TextBlock Hint(string text) => new()
    {
        Text = text,
        Foreground = new SolidColorBrush(Color.FromRgb(0x8A, 0x99, 0xB8)),
        FontSize = 12.5,
        TextWrapping = TextWrapping.Wrap,
        Margin = new Thickness(0, 8, 0, 0)
    };
}
