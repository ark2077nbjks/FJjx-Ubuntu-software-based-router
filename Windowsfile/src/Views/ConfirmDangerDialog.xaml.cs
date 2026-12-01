using System.Windows;
using System.Windows.Controls;

namespace NetPanel.Views;

/// <summary>
/// 可复用的三段确认对话框（03 §11）：影响 → 勾选确认 → 执行。
/// 执行业务由调用方通过 <see cref="Executor"/> 注入（返回是否成功 + 说明）。
/// 成功返回 ShowDialog()==true；第 3 步关窗后后台继续（不取消任务）。
/// </summary>
public partial class ConfirmDangerDialog : Window
{
    public string ImpactText { get => TxtImpact.Text; set => TxtImpact.Text = value; }
    public string ConfirmText { get => (ChkConfirm.Content as string) ?? ""; set => ChkConfirm.Content = value; }

    /// <summary>执行体：入参是进度回调（写进对话框状态行），返回 (成功?, 说明)。</summary>
    public Func<Action<string>, Task<(bool Ok, string Detail)>>? Executor { get; set; }

    /// <summary>失败时「去诊断」回调（由调用方打开诊断）。</summary>
    public Action? GoDiagnose { get; set; }

    private int _step = 1;
    private bool _running;

    public ConfirmDangerDialog()
    {
        InitializeComponent();
        Loaded += (_, _) =>
        {
            if (!string.IsNullOrWhiteSpace(Title) && Title != "确认操作") TxtTitle.Text = Title;
            GoStep1();
        };
    }

    private void GoStep1()
    {
        _step = 1;
        PnlStep2.Visibility = Visibility.Collapsed;
        BdStatus.Visibility = Visibility.Collapsed;
        BtnBack.Visibility = Visibility.Collapsed;
        BtnExec.Visibility = Visibility.Collapsed;
        BtnRetry.Visibility = Visibility.Collapsed;
        BtnDiag.Visibility = Visibility.Collapsed;
        BtnClose.Visibility = Visibility.Collapsed;
        BtnCancel.Visibility = Visibility.Visible;
        BtnNext.Visibility = Visibility.Visible;
        BtnCancel.IsDefault = true;   // 第 1 步回车=取消
        BtnCancel.IsCancel = true;    // Esc=取消
        TxtStepHint.Text = "第 1 / 3 步 · 影响说明";
        BtnCancel.Focus();
    }

    private void GoStep2()
    {
        _step = 2;
        PnlStep2.Visibility = Visibility.Visible;
        ChkConfirm.IsChecked = false;
        BtnExec.IsEnabled = false;
        BtnCancel.Visibility = Visibility.Visible;
        BtnNext.Visibility = Visibility.Collapsed;
        BtnBack.Visibility = Visibility.Visible;
        BtnExec.Visibility = Visibility.Visible;
        BtnCancel.IsDefault = false;
        BtnCancel.IsCancel = true;    // 第 2 步 Esc 仍可取消
        TxtStepHint.Text = "第 2 / 3 步 · 确认（需勾选）";
        BtnBack.Focus();
    }

    private void OnNext(object sender, RoutedEventArgs e) => GoStep2();
    private void OnBack(object sender, RoutedEventArgs e) => GoStep1();

    private void OnCheckChanged(object sender, RoutedEventArgs e)
        => BtnExec.IsEnabled = ChkConfirm.IsChecked == true;

    private async void OnExec(object sender, RoutedEventArgs e)
    {
        BtnExec.IsEnabled = false;   // 点后立即禁用，防双击重复提交（PLAN §2.3）
        if (Executor is null) { DialogResult = true; return; }   // 仅作三段确认门（A 类拦一道，动作由调用方执行）
        await RunAsync();
    }

    private async Task RunAsync()
    {
        if (_running || Executor is null) return;
        _running = true;
        _step = 3;

        PnlStep2.Visibility = Visibility.Collapsed;
        BtnBack.Visibility = Visibility.Collapsed;
        BtnExec.Visibility = Visibility.Collapsed;
        BtnCancel.Visibility = Visibility.Collapsed;
        BtnNext.Visibility = Visibility.Collapsed;
        BtnRetry.Visibility = Visibility.Collapsed;
        BtnDiag.Visibility = Visibility.Collapsed;
        BtnClose.Visibility = Visibility.Visible;
        BtnCancel.IsCancel = false;   // 第 3 步 Esc 不取消任务
        BdStatus.Visibility = Visibility.Visible;
        TxtStatus.Text = "执行中…";
        TxtStepHint.Text = "第 3 / 3 步 · 执行中（可关闭窗口，后台继续）";

        try
        {
            var (ok, detail) = await Executor(msg => Dispatcher.Invoke(() =>
            {
                if (IsLoaded && !Dispatcher.HasShutdownStarted) TxtStatus.Text = msg;   // 关窗/退出后不再写控件（审核 F2）
            }));
            _running = false;
            if (!IsLoaded) return;   // 已关窗：后台完成即可，不再动界面
            if (ok)
            {
                TxtStatus.Text = "已完成：" + detail;
                DialogResult = true;   // 设 DialogResult 会自动关窗
                return;
            }
            ShowFailure(detail);
        }
        catch (Exception ex)
        {
            _running = false;
            if (!IsLoaded) return;
            ShowFailure("执行出错：" + ex.Message);
        }
    }

    private void ShowFailure(string detail)
    {
        BdStatus.Background = System.Windows.Media.Brushes.Transparent;
        TxtStatus.Text = "没完成：\n" + detail
            + "\n\n可能原因：远端未连接 / 命令被拒 / 网络正处在切换中。\n怎么解决：重试；仍失败点「去诊断」看断在哪一层。";
        BtnRetry.Visibility = Visibility.Visible;
        BtnDiag.Visibility = Visibility.Visible;
        BtnClose.Visibility = Visibility.Visible;
        TxtStepHint.Text = "执行失败 · 可重试或去诊断";
    }

    private void OnRetry(object sender, RoutedEventArgs e)
    {
        BtnRetry.Visibility = Visibility.Collapsed;
        BtnDiag.Visibility = Visibility.Collapsed;
        BdStatus.Visibility = Visibility.Visible;
        _ = RunAsync();
    }

    private void OnDiag(object sender, RoutedEventArgs e)
    {
        Close();                 // 先关模态对话框，否则 Owner=主窗口 被禁用、诊断窗会被挡住（审核 F4）
        GoDiagnose?.Invoke();
    }

    private void OnCancel(object sender, RoutedEventArgs e)
    {
        if (_running) return;   // 执行中「取消」不关闭（用「关闭」可关窗，后台继续）
        Close();
    }

    private void OnClose(object sender, RoutedEventArgs e) => Close();
}
