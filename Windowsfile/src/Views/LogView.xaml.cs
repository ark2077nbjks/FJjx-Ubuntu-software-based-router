using System.Windows.Controls;
using NetPanel.ViewModels;

namespace NetPanel.Views;

public partial class LogView : UserControl
{
    public LogView(LogViewModel viewModel)
    {
        InitializeComponent();
        DataContext = viewModel;
        Loaded += async (_, _) => await viewModel.RefreshAsync();
    }
}
