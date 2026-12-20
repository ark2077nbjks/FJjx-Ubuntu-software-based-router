using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using NetPanel.ViewModels;

namespace NetPanel.Views;

public partial class SystemView : UserControl
{
    private readonly SystemViewModel _viewModel;
    private bool _loadedOnce;

#if DEBUG
    public SystemView()
        : this(CreateDesignViewModel())
    {
    }
#endif

    public SystemView(SystemViewModel viewModel)
    {
        _viewModel = viewModel ?? throw new ArgumentNullException(nameof(viewModel));
        InitializeComponent();
        DataContext = _viewModel;
        _viewModel.ShutdownRequested = () => Application.Current?.Shutdown();
        _viewModel.ConfirmActionAsync = ShowConfirmationAsync;
        _viewModel.OpenRescueFolderAsyncCallback = OpenRescueFolderAsync;
        Loaded += OnLoaded;
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (_loadedOnce) return;
        _loadedOnce = true;
        await _viewModel.LoadAsync();
    }

    private Task<bool> ShowConfirmationAsync(SystemActionConfirmation confirmation)
    {
        var dialog = new ConfirmDangerDialog
        {
            Owner = Window.GetWindow(this),
            Title = confirmation.Title,
            ImpactText = confirmation.Impact + "\n预计耗时：" + confirmation.ExpectedDuration,
            ConfirmText = confirmation.ConfirmText,
        };

        return Task.FromResult(dialog.ShowDialog() == true);
    }

    private static async Task OpenRescueFolderAsync()
    {
        var rescueFolder = Path.Combine(AppContext.BaseDirectory, "rescue");
        if (!Directory.Exists(rescueFolder))
        {
            throw new DirectoryNotFoundException("没有找到发布目录旁的 rescue 文件夹。");
        }

        await Task.Run(() => Process.Start(new ProcessStartInfo
        {
            FileName = "explorer.exe",
            Arguments = $"\"{rescueFolder}\"",
            UseShellExecute = true,
        }));
    }

#if DEBUG
    private static SystemViewModel CreateDesignViewModel()
    {
        return new SystemViewModel();
    }
#endif
}
