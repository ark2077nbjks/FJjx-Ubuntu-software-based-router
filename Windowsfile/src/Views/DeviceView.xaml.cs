using System.Windows.Controls;
using NetPanel.ViewModels;

namespace NetPanel.Views;

public partial class DeviceView : UserControl
{
    public DeviceView(DeviceViewModel viewModel)
    {
        InitializeComponent();
        DataContext = viewModel;
        Unloaded += (_, _) => viewModel.CancelScan();
    }
}
