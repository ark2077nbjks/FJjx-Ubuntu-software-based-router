using System.Windows;
using System.Windows.Controls;
using NetPanel.Services;
using NetPanel.ViewModels;

namespace NetPanel.Views;

public partial class AboutView : UserControl
{
    private readonly AboutViewModel _viewModel;

    public AboutView() : this(new AboutViewModel())
    {
    }

    public AboutView(AboutViewModel viewModel)
    {
        InitializeComponent();
        _viewModel = viewModel ?? throw new ArgumentNullException(nameof(viewModel));
        DataContext = _viewModel;
        _viewModel.SelectLogDirectoryRequested = SelectLogDirectory;
        _viewModel.ConfirmUpdateRequested = ConfirmUpdateAsync;
        _viewModel.DispatchToUi = action => Dispatcher.BeginInvoke(action);
        _viewModel.ShutdownRequested = () => Application.Current?.Shutdown();
        Loaded += async (_, _) => await _viewModel.CheckUpdateAsync();
    }

    private async void OnOpenItem(object sender, RoutedEventArgs e)
    {
        if (sender is Button { Tag: AboutFileEntry item })
            await _viewModel.OpenItemAsync(item);
    }

    private async void OnChangeLogDirectory(object sender, RoutedEventArgs e)
        => await _viewModel.ChangeLogDirectoryAsync();

    private async void OnRestoreLogDirectory(object sender, RoutedEventArgs e)
        => await _viewModel.RestoreDefaultLogDirectoryAsync();

    private async void OnOpenProject(object sender, RoutedEventArgs e)
        => await _viewModel.OpenProjectAsync();

    private async void OnOpenReleaseNotes(object sender, RoutedEventArgs e)
        => await _viewModel.OpenReleaseNotesAsync();

    private string? SelectLogDirectory()
    {
        using var dialog = new System.Windows.Forms.FolderBrowserDialog
        {
            Description = "选择新的日志目录",
            UseDescriptionForTitle = true,
            SelectedPath = AppPaths.LogDir,
        };
        return dialog.ShowDialog() == System.Windows.Forms.DialogResult.OK ? dialog.SelectedPath : null;
    }

    private Task<bool> ConfirmUpdateAsync(string version)
        => Task.FromResult(MessageBox.Show(
            $"下载 {version} 并替换当前程序？下载完成后 NetPanel 会退出、替换并重新打开。",
            "版本更新",
            MessageBoxButton.OKCancel,
            MessageBoxImage.Question,
            MessageBoxResult.Cancel) == MessageBoxResult.OK);

}
