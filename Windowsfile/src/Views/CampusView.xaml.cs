using System.Windows.Controls;
using NetPanel.ViewModels;

namespace NetPanel.Views;

public partial class CampusView : UserControl
{
    private readonly CampusViewModel _viewModel;

    public CampusView(CampusViewModel viewModel)
    {
        InitializeComponent();
        _viewModel = viewModel;
        DataContext = viewModel;
        Loaded += OnLoaded;
        Unloaded += (_, _) => _viewModel.CancelPendingWork();
    }

    private async void OnLoaded(object sender, System.Windows.RoutedEventArgs e)
    {
        if (_viewModel.Password.Length > 0 && CampusPassword.Password.Length == 0)
            CampusPassword.Password = _viewModel.Password;
        await _viewModel.InitializeAsync();
        if (CampusPassword.Password != _viewModel.Password)
            CampusPassword.Password = _viewModel.Password;
    }

    private void OnPasswordChanged(object sender, System.Windows.RoutedEventArgs e)
    {
        if (DataContext is CampusViewModel viewModel)
            viewModel.Password = CampusPassword.Password;
    }
}
