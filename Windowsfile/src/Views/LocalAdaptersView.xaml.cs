using System.Windows;
using System.Windows.Controls;
using NetPanel.Models;
using NetPanel.ViewModels;

namespace NetPanel.Views;

public partial class LocalAdaptersView : UserControl
{
    public LocalAdaptersView()
    {
        InitializeComponent();
        Loaded += async (_, _) =>
        {
            if (DataContext is LocalAdaptersViewModel viewModel)
                await viewModel.RefreshAsync();
        };
        Unloaded += (_, _) => (DataContext as LocalAdaptersViewModel)?.CancelRefresh();
    }

    private async void OnToggleAdapter(object sender, RoutedEventArgs e)
    {
        if (sender is not Button button || button.DataContext is not LocalAdapterInfo adapter)
            return;
        if (DataContext is LocalAdaptersViewModel viewModel)
            await viewModel.ToggleAdapterAsync(adapter, Equals(button.Tag, "enable"));
    }

}
