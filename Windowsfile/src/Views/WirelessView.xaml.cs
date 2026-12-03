using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using NetPanel.ViewModels;

namespace NetPanel.Views;

public partial class WirelessView : UserControl
{
    private readonly WirelessViewModel _viewModel;
    private readonly DispatcherTimer _refreshTimer = new() { Interval = TimeSpan.FromSeconds(2) };

    public WirelessView() : this(new WirelessViewModel())
    {
    }

    public WirelessView(WirelessViewModel viewModel)
    {
        InitializeComponent();
        _viewModel = viewModel ?? throw new ArgumentNullException(nameof(viewModel));
        DataContext = _viewModel;
        _viewModel.ConfirmSwitchAsync = ConfirmSwitchAsync;
        _refreshTimer.Tick += async (_, _) => await _viewModel.RefreshAsync();
        Loaded += OnLoaded;
        Unloaded += OnUnloaded;
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        await _viewModel.RefreshAsync();
        if (IsLoaded) _refreshTimer.Start();
    }

    private void OnUnloaded(object sender, RoutedEventArgs e)
    {
        _refreshTimer.Stop();
        _viewModel.Cancel();
    }

    private async void OnSwitch(object sender, RoutedEventArgs e)
        => await _viewModel.SwitchAsync();

    private void OnSelectTab(object sender, RoutedEventArgs e)
    {
        if (sender is Button { Tag: string tab })
            _viewModel.SelectTab(tab);
    }

    private Task<bool> ConfirmSwitchAsync(string target)
        => Task.FromResult(DangerConfirm.AskA(
            Window.GetWindow(this),
            "切换频段与信道",
            $"切换到 {target}，所有无线客户端会断开并重新连接。",
            "约 30–60 秒",
            "我知道这会断开网络"));
}
