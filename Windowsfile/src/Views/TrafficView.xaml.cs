using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using Microsoft.Win32;
using NetPanel.ViewModels;

namespace NetPanel.Views;

public partial class TrafficView : UserControl
{
    private readonly DispatcherTimer _refreshTimer = new() { Interval = TimeSpan.FromSeconds(60) };

    public TrafficView(TrafficViewModel viewModel)
    {
        InitializeComponent();
        DataContext = viewModel;
        viewModel.SetExportPathProvider(ChooseExportPathAsync);
        _refreshTimer.Tick += OnRefreshTick;
        Loaded += OnLoaded;
        Unloaded += (_, _) => _refreshTimer.Stop();
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (DataContext is not TrafficViewModel viewModel) return;
        viewModel.CheckStale();
        if (_refreshTimer.IsEnabled) return;
        _refreshTimer.Start();
        await viewModel.RefreshAsync();
    }

    private async void OnRefreshTick(object? sender, EventArgs e)
    {
        if (DataContext is not TrafficViewModel viewModel) return;
        viewModel.CheckStale();
        await viewModel.RefreshAsync();
    }

    private void OnPeriodChecked(object sender, RoutedEventArgs e)
    {
        if (sender is RadioButton { Tag: string period } && DataContext is TrafficViewModel viewModel)
            viewModel.SelectPeriod(period);
    }

    private Task<string?> ChooseExportPathAsync()
    {
        var dialog = new SaveFileDialog
        {
            Title = "导出本机流量记录",
            Filter = "CSV 文件|*.csv",
            FileName = $"本机流量-{DateTime.Now:yyyyMMdd-HHmm}.csv",
        };
        return Task.FromResult(dialog.ShowDialog(Window.GetWindow(this)) == true ? dialog.FileName : null);
    }
}
