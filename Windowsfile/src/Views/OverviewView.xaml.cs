using System.Windows;
using System.Windows.Controls;
using NetPanel.ViewModels;

namespace NetPanel.Views;

/// <summary>
/// 总览页 View。只做 InitializeComponent + DataContext 注入，业务都在 ViewModel。
/// 正式程序集只保留「带 ViewModel」的构造（由宿主注入真实服务），避免误用假数据进入生产。
/// 接线时：new OverviewView(new OverviewViewModel(new OverviewService()))。
/// </summary>
public partial class OverviewView : UserControl
{
    public OverviewView(OverviewViewModel viewModel)
    {
        InitializeComponent();
        DataContext = viewModel;
    }

#if DEBUG
    /// <summary>仅调试/设计器预览用：只读假数据，Release 不编译。</summary>
    public OverviewView() : this(new OverviewViewModel(new DesignTimeOverviewService()))
    {
    }
#endif

    /// <summary>总览里点了「恢复上网」：交给宿主 MainWindow 执行兜底重置。</summary>
    public event EventHandler? RescueRequested;
    public event EventHandler? ModeRouterRequested;
    public event EventHandler? ModeHotspotRequested;
    public event EventHandler? HardenRequested;

    private void OnRescueClick(object sender, RoutedEventArgs e) => RescueRequested?.Invoke(this, EventArgs.Empty);
    private void OnModeRouterClick(object sender, RoutedEventArgs e) => ModeRouterRequested?.Invoke(this, EventArgs.Empty);
    private void OnModeHotspotClick(object sender, RoutedEventArgs e) => ModeHotspotRequested?.Invoke(this, EventArgs.Empty);
    private void OnHardenClick(object sender, RoutedEventArgs e) => HardenRequested?.Invoke(this, EventArgs.Empty);
}
