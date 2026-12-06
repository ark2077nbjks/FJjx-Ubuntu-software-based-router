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
    // ---------------- 日志页 ----------------



    private async Task<bool> ConfirmLogActionAsync(string action)
    {
        var message = action == "删除全部日志"
            ? $"把 app.log 和历史日志全部删掉？当前文件 {AppPaths.Human(AppPaths.CurrentLogSize)}，删除后不可恢复。"
            : $"归档当前日志？旧内容会保留在历史日志中（最多 {AppPaths.MaxLogFiles} 份）。";
        return await Dispatcher.InvokeAsync(() =>
            DangerConfirm.AskB(this, action, message));
    }

    private async Task<bool> ExportLogFromViewAsync()
    {
        var dialog = new Microsoft.Win32.SaveFileDialog
        {
            Title = "导出日志",
            Filter = "日志文件 (*.log)|*.log|文本文件 (*.txt)|*.txt",
            FileName = $"NetPanel-日志-{DateTime.Now:yyyyMMdd-HHmmss}.log",
            DefaultExt = ".log",
        };
        if (!string.IsNullOrWhiteSpace(_cfg.LastExportDir) && Directory.Exists(_cfg.LastExportDir))
            dialog.InitialDirectory = _cfg.LastExportDir;
        if (dialog.ShowDialog() != true) return false;

        var text = await _logService.BuildExportTextAsync(_lifeCts.Token);
        await File.WriteAllTextAsync(dialog.FileName, text, new UTF8Encoding(true), _lifeCts.Token);
        _cfg.LastExportDir = System.IO.Path.GetDirectoryName(dialog.FileName) ?? "";
        _cfg.Save();
        TxtFoot.Text = "日志已导出";
        return true;
    }

    private Task OpenLogDirectoryFromViewAsync()
    {
        OpenPath(AppPaths.LogDir, true);
        return Task.CompletedTask;
    }

    // ---------------- 一键网络诊断 ----------------



    private string _lastNicSet = "";
    private DateTime _lastNicProbe = DateTime.MinValue;
    private bool _probingNic;




    // ---------------- 其他页 ----------------




    private static void OpenPath(string path, bool isDir)
    {
        try
        {
            if (isDir) Process.Start(new ProcessStartInfo("explorer.exe", $"\"{path}\"") { UseShellExecute = true });
            else if (System.IO.File.Exists(path)) Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
            else MessageBox.Show("文件不存在：\n" + path, "其他", MessageBoxButton.OK, MessageBoxImage.Information);
        }
        catch (Exception ex) { MessageBox.Show("打不开：" + ex.Message, "其他", MessageBoxButton.OK, MessageBoxImage.Warning); }
    }
}
