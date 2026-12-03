using System.Windows;
using System.Windows.Controls;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using NetPanel.Services;
using NetPanel.ViewModels;

namespace NetPanel.Views;

public partial class NetworkGateIslandView : UserControl
{
    private readonly NetworkGateIslandViewModel _viewModel;
    private readonly DispatcherTimer _elapsedTimer = new() { Interval = TimeSpan.FromSeconds(1) };

    public NetworkGateIslandView(NetworkGateIslandViewModel viewModel)
    {
        InitializeComponent();
        _viewModel = viewModel;
        DataContext = viewModel;
        _viewModel.PropertyChanged += OnViewModelPropertyChanged;
        _elapsedTimer.Tick += (_, _) => _viewModel.RefreshElapsed();
        Loaded += (_, _) =>
        {
            _viewModel.RefreshElapsed();
            _elapsedTimer.Start();
        };
        Unloaded += (_, _) => _elapsedTimer.Stop();
    }

    private void OnViewModelPropertyChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e)
    {
        if (e.PropertyName is not (nameof(NetworkGateIslandViewModel.IsBusy)
            or nameof(NetworkGateIslandViewModel.IsResultVisible)
            or nameof(NetworkGateIslandViewModel.ConnectionStatus))) return;

        Dispatcher.BeginInvoke(AnimateWidth, DispatcherPriority.Loaded);
    }

    private void AnimateWidth()
    {
        if (!SystemParameters.ClientAreaAnimation) return;

        var currentWidth = IslandBorder.ActualWidth;
        if (currentWidth <= 0) return;

        IslandBorder.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
        var targetWidth = Math.Min(IslandBorder.DesiredSize.Width, 480);
        if (Math.Abs(targetWidth - currentWidth) < 1) return;

        var animation = new DoubleAnimation(currentWidth, targetWidth, TimeSpan.FromMilliseconds(250))
        {
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
        };
        animation.Completed += (_, _) => IslandBorder.BeginAnimation(WidthProperty, null);
        IslandBorder.BeginAnimation(WidthProperty, animation);
    }

    private async void OnCancelClick(object sender, RoutedEventArgs e)
    {
        try
        {
            await _viewModel.CancelAsync();
        }
        catch (Exception ex)
        {
            AppPaths.Log("灵动岛取消失败：" + ex.GetType().Name + ": " + ex.Message);
        }
    }
}
