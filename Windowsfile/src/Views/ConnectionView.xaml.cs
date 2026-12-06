using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;
using NetPanel.Services;
using NetPanel.ViewModels;
using NetPanel.Views.Windows;

namespace NetPanel.Views;

public partial class ConnectionView : UserControl
{
    private readonly ConnectionViewModel _viewModel;

    public ConnectionView() : this(new ConnectionViewModel())
    {
    }

    public ConnectionView(ConnectionViewModel viewModel)
    {
        InitializeComponent();
        _viewModel = viewModel ?? throw new ArgumentNullException(nameof(viewModel));
        DataContext = _viewModel;
        _viewModel.SelectPackageRequested = SelectPackage;
        _viewModel.OpenTerminalRequested = OpenTerminalAsync;
        _viewModel.DeployRequested = OpenDeployWindowAsync;
        Loaded += async (_, _) => await _viewModel.InitializeAsync();
        Unloaded += (_, _) => _viewModel.Cancel();
    }

    private void OnChoosePackage(object sender, RoutedEventArgs e) => _viewModel.ChoosePackage();

    private static async Task OpenTerminalAsync(RemoteConfig config)
    {
        var host = await Remote.ResolveAsync(config);
        if (host is null) throw new InvalidOperationException("远端 SSH 端口不可达");
        await Task.Run(() => Remote.OpenTerminal(config, "SSH - " + host));
    }

    private Task OpenDeployWindowAsync(RemoteConfig config, bool dryRun)
    {
        var window = new DeployWindow(config.Host, config.User)
        {
            Owner = Window.GetWindow(this),
        };
        if (window.FindName("ChkDry") is CheckBox dryRunCheckBox)
            dryRunCheckBox.IsChecked = dryRun;
        window.Show();
        return Task.CompletedTask;
    }

    private string? SelectPackage()
    {
        var dialog = new OpenFileDialog
        {
            Title = "选择 GrayRouter 部署包",
            Filter = "部署包 (*.zip)|*.zip|所有文件 (*.*)|*.*",
        };
        return dialog.ShowDialog() == true ? dialog.FileName : null;
    }
}
