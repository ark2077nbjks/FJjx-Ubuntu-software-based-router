using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;
using Microsoft.Win32;
using NetPanel.ViewModels;
using NetPanel.Views.Windows;

namespace NetPanel.Views;

public partial class SpeedTestView : UserControl
{
    private readonly SpeedTestViewModel _viewModel;

    public SpeedTestView() : this(new SpeedTestViewModel())
    {
    }

    public SpeedTestView(SpeedTestViewModel viewModel)
    {
        InitializeComponent();
        _viewModel = viewModel ?? throw new ArgumentNullException(nameof(viewModel));
        DataContext = _viewModel;
        _viewModel.SelectExportPathRequested = SelectExportPath;
        _viewModel.OpenHistoryRequested = () => new SpeedHistoryWindow { Owner = Window.GetWindow(this) }.ShowDialog();
        _viewModel.PropertyChanged += (_, args) =>
        {
            if (args.PropertyName is nameof(SpeedTestViewModel.GaugeProgress)
                or nameof(SpeedTestViewModel.DownloadMbps))
                UpdateGauge();
        };
        _viewModel.DownloadPoints.CollectionChanged += (_, _) => RedrawChart();
        _viewModel.UploadPoints.CollectionChanged += (_, _) => RedrawChart();
        SizeChanged += (_, _) => RedrawChart();
        ChartCanvas.SizeChanged += (_, _) => RedrawChart();
        Loaded += async (_, _) => await _viewModel.RefreshHistoryAsync();
        Unloaded += (_, _) => _viewModel.Cancel();
        UpdateGauge();
    }

    private async void OnHistory(object sender, RoutedEventArgs e)
    {
        await _viewModel.RefreshHistoryAsync();
        _viewModel.OpenHistory();
    }

    private async void OnExport(object sender, RoutedEventArgs e) => await _viewModel.ExportAsync();

    private string? SelectExportPath()
    {
        var dialog = new SaveFileDialog
        {
            Title = "导出测速结果",
            Filter = "CSV 文件 (*.csv)|*.csv",
            FileName = $"测速-{DateTime.Now:yyyyMMdd-HHmmss}.csv",
            DefaultExt = ".csv",
        };
        return dialog.ShowDialog(Window.GetWindow(this)) == true ? dialog.FileName : null;
    }

    private void UpdateGauge()
    {
        if (_viewModel is null || GaugeValue is null) return;
        var fraction = Math.Clamp(_viewModel.GaugeProgress / 100, 0, 1);
        var geometry = new PathGeometry();
        var figure = new PathFigure
        {
            StartPoint = new Point(18, 112),
            IsClosed = false,
        };
        if (fraction > 0)
        {
            figure.Segments.Add(new ArcSegment(
                new Point(18 + 184 * fraction, 112 - 92 * Math.Sin(Math.PI * fraction)),
                new Size(92, 92),
                0,
                fraction > 0.5,
                SweepDirection.Clockwise,
                true));
        }
        geometry.Figures.Add(figure);
        GaugeValue.Data = geometry;
    }

    private void RedrawChart()
    {
        if (ChartCanvas is null) return;
        ChartCanvas.Children.Clear();
        var width = ChartCanvas.ActualWidth;
        var height = ChartCanvas.ActualHeight;
        if (width < 80 || height < 50) return;

        const double left = 30;
        const double right = 8;
        const double top = 8;
        const double bottom = 20;
        var plotWidth = width - left - right;
        var plotHeight = height - top - bottom;
        var samples = _viewModel.DownloadPoints.Concat(_viewModel.UploadPoints).ToArray();
        var maxMbps = Math.Max(samples.Length == 0 ? 0 : samples.Max(point => point.Mbps), 1);
        var maxSeconds = Math.Max(_viewModel.ChartDuration, 1);
        var gridBrush = (Brush)FindResource("ChartGrid");
        var labelBrush = (Brush)FindResource("TextTertiary");

        for (var i = 0; i <= 2; i++)
        {
            var y = top + plotHeight * i / 2;
            ChartCanvas.Children.Add(new Line
            {
                X1 = left,
                X2 = left + plotWidth,
                Y1 = y,
                Y2 = y,
                Stroke = gridBrush,
                StrokeThickness = 1,
            });
            var label = new TextBlock
            {
                Text = (maxMbps * (2 - i) / 2).ToString("0.#", System.Globalization.CultureInfo.InvariantCulture),
                FontSize = 10,
                Foreground = labelBrush,
            };
            Canvas.SetLeft(label, 0);
            Canvas.SetTop(label, y - 7);
            ChartCanvas.Children.Add(label);
        }

        DrawSeries(_viewModel.DownloadPoints, "ChartDown", left, top, plotWidth, plotHeight, maxSeconds, maxMbps);
        DrawSeries(_viewModel.UploadPoints, "ChartUp", left, top, plotWidth, plotHeight, maxSeconds, maxMbps);
    }

    private void DrawSeries(
        IEnumerable<SpeedChartPoint> points,
        string brushKey,
        double left,
        double top,
        double plotWidth,
        double plotHeight,
        double maxSeconds,
        double maxMbps)
    {
        var series = points.ToArray();
        if (series.Length < 2) return;

        var line = new Polyline
        {
            Stroke = (Brush)FindResource(brushKey),
            StrokeThickness = 2,
        };
        foreach (var point in series)
        {
            line.Points.Add(new Point(
                left + Math.Clamp(point.Seconds / maxSeconds, 0, 1) * plotWidth,
                top + (1 - Math.Clamp(point.Mbps / maxMbps, 0, 1)) * plotHeight));
        }
        ChartCanvas.Children.Add(line);
    }
}
