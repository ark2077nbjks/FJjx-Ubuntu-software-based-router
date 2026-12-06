using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using Microsoft.Win32;
using NetPanel.Services;
using NetPanel.ViewModels;

namespace NetPanel.Views;

public partial class DiagnoseView : UserControl
{
    public DiagnoseView() : this(new DiagnoseViewModel())
    {
    }

    public DiagnoseView(RemoteConfig? remoteConfig, CancellationToken lifetime)
        : this(new DiagnoseViewModel(remoteConfig, lifetime))
    {
    }

    public DiagnoseView(DiagnoseViewModel viewModel)
    {
        InitializeComponent();
        ViewModel = viewModel ?? throw new ArgumentNullException(nameof(viewModel));
        DataContext = ViewModel;
        Loaded += async (_, _) =>
        {
            UpdateDiagnoseLayout();
            await Dispatcher.InvokeAsync(AnimateSelectedSubTab, DispatcherPriority.Loaded);
            await ViewModel.LoadAsync();
        };
        Unloaded += async (_, _) => await ViewModel.CancelAsync();
    }

    public DiagnoseViewModel ViewModel { get; }
    public event EventHandler? CampusLoginRequested;

    private void OnDiagnoseViewSizeChanged(object sender, SizeChangedEventArgs e) => UpdateDiagnoseLayout();

    private void UpdateDiagnoseLayout()
    {
        if (!IsInitialized || DiagnoseResultsColumn is null) return;

        // The two diagnostic columns need about 820 DIP to remain readable side by side.
        var compact = ActualWidth < 820;
        DiagnoseResultsRow.Height = compact ? GridLength.Auto : new GridLength(1, GridUnitType.Star);
        DiagnoseConclusionRow.Height = compact ? GridLength.Auto : new GridLength(0);
        DiagnoseResultsColumn.Width = new GridLength(1.6, GridUnitType.Star);
        DiagnoseColumnGap.Width = compact ? new GridLength(0) : new GridLength(16);
        DiagnoseConclusionColumn.Width = new GridLength(1, GridUnitType.Star);
        NetworkDiagnosisScroll.VerticalScrollBarVisibility = compact
            ? ScrollBarVisibility.Auto
            : ScrollBarVisibility.Disabled;

        Grid.SetRow(DiagnoseConclusionCard, compact ? 1 : 0);
        Grid.SetColumn(DiagnoseConclusionCard, compact ? 0 : 2);
        Grid.SetColumnSpan(DiagnoseResultsCard, compact ? 3 : 1);
        Grid.SetColumnSpan(DiagnoseConclusionCard, compact ? 3 : 1);

        if (compact)
        {
            NetworkDiagnosisLayout.Height = double.NaN;
        }
        else if (NetworkDiagnosisScroll.ViewportHeight > 0)
        {
            NetworkDiagnosisLayout.Height = NetworkDiagnosisScroll.ViewportHeight;
        }
    }

    private void OnCopyResult(object sender, RoutedEventArgs e)
    {
        try
        {
            Clipboard.SetText(ViewModel.BuildCopyText());
            ViewModel.NotifyCopied();
        }
        catch (Exception exception)
        {
            ViewModel.ReportCopyFailure(exception);
        }
    }

    private async void OnExportSites(object sender, RoutedEventArgs e)
    {
        if (ViewModel.SiteResults.Count == 0) return;
        var dialog = new SaveFileDialog
        {
            Title = "导出站点检测结果",
            Filter = "CSV 文件 (*.csv)|*.csv",
            FileName = $"NetPanel-站点检测-{DateTime.Now:yyyyMMdd-HHmmss}.csv",
            DefaultExt = ".csv",
        };
        if (dialog.ShowDialog(Window.GetWindow(this)) != true) return;
        await ViewModel.ExportSitesAsync(dialog.FileName);
    }

    private void OnSelectSiteGroup(object sender, RoutedEventArgs e)
    {
        if ((sender as Button)?.DataContext is SitePresetGroup group)
            ViewModel.SelectSiteGroup(group);
    }

    private void OnSubTabSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!ReferenceEquals(e.Source, sender) || sender is not TabControl tabs || DataContext is not DiagnoseViewModel viewModel) return;
        viewModel.SelectedTabIndex = tabs.SelectedIndex;
        tabs.Dispatcher.BeginInvoke(DispatcherPriority.Loaded, new Action(AnimateSelectedSubTab));
    }

    private void AnimateSelectedSubTab()
    {
        if (FindName("DiagnoseSubTabs") is not TabControl tabs || tabs.SelectedItem is not TabItem selected) return;
        AnimateSubTabIndicator(tabs, selected);
        if (selected.Content is FrameworkElement content) AnimateSubTabContent(content);
    }

    private static void AnimateSubTabIndicator(TabControl tabs, TabItem selected)
    {
        if (tabs.Template.FindName("DiagnoseTabIndicator", tabs) is not Border indicator) return;
        var position = selected.TransformToAncestor(tabs).Transform(new Point());
        var duration = UiMotion.AnimationEnabled ? TimeSpan.FromMilliseconds(150) : TimeSpan.Zero;
        var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
        // 指示条来自 ControlTemplate，模板内联的 TranslateTransform 会被 WPF 冻结，
        // 直接对它 BeginAnimation 会在运行期抛「对象已冻结」异常。这里改用新的实例承接动画。
        var currentX = (indicator.RenderTransform as TranslateTransform)?.X ?? 0;
        var translate = new TranslateTransform(currentX, 0);
        indicator.RenderTransform = translate;
        translate.BeginAnimation(TranslateTransform.XProperty,
            new DoubleAnimation(currentX, position.X, duration) { EasingFunction = ease });
        indicator.BeginAnimation(FrameworkElement.WidthProperty,
            new DoubleAnimation(indicator.ActualWidth, selected.ActualWidth, duration) { EasingFunction = ease });
    }

    private static void AnimateSubTabContent(FrameworkElement content)
    {
        var animated = UiMotion.AnimationEnabled;
        var duration = TimeSpan.FromMilliseconds(animated ? 200 : 120);
        var offset = animated ? 4 : 0;
        var translate = new TranslateTransform(0, offset);
        var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
        content.RenderTransform = translate;
        content.Opacity = 0;
        content.BeginAnimation(UIElement.OpacityProperty,
            new DoubleAnimation(0, 1, duration) { EasingFunction = ease });
        translate.BeginAnimation(TranslateTransform.YProperty,
            new DoubleAnimation(offset, 0, duration) { EasingFunction = ease });
    }

    private void OnCopyProxyLocal(object sender, RoutedEventArgs e) => CopyProxySection(0);
    private void OnCopyProxyRemote(object sender, RoutedEventArgs e) => CopyProxySection(1);
    private void OnCopyProxyLatency(object sender, RoutedEventArgs e) => CopyProxySection(2);

    private void CopyProxySection(int section)
    {
        try
        {
            Clipboard.SetText(ViewModel.BuildProxySectionCopy(section));
            ViewModel.NotifyCopied();
        }
        catch (Exception exception)
        {
            ViewModel.ReportCopyFailure(exception);
        }
    }

    private void OnCampusLoginRequested(object sender, RoutedEventArgs e) => CampusLoginRequested?.Invoke(this, EventArgs.Empty);
}
