using System.Windows;
using System.Windows.Controls;
using NetPanel.ViewModels;

namespace NetPanel.Views;

public partial class DeviceView : UserControl
{
    public DeviceView(DeviceViewModel viewModel)
    {
        InitializeComponent();
        DataContext = viewModel;
        Loaded += (_, _) => viewModel.ConfirmAction = (title, impact) =>
            DangerConfirm.AskB(Window.GetWindow(this), title, impact);
        Unloaded += (_, _) =>
        {
            viewModel.ConfirmAction = null;
            viewModel.CancelScan();
        };
    }
}
