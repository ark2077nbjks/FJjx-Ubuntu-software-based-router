using System.Windows;
using System.Windows.Controls;
using NetPanel.ViewModels;

namespace NetPanel.Views;

public partial class FirstRunView : UserControl
{
    private readonly FirstRunViewModel _viewModel;

    public FirstRunView(FirstRunViewModel viewModel)
    {
        InitializeComponent();
        _viewModel = viewModel;
        DataContext = viewModel;
        _viewModel.PasswordResetRequested += OnPasswordResetRequested;
        Loaded += OnLoaded;
        Unloaded += OnUnloaded;
    }

#if DEBUG
    public FirstRunView() : this(new FirstRunViewModel())
    {
    }
#endif

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
#if DEBUG
        if (_viewModel.IsDesignTimePreview && CampusPassword.Password.Length == 0)
            CampusPassword.Password = _viewModel.DesignTimePassword;
#endif
    }

    private void OnUnloaded(object sender, RoutedEventArgs e)
    {
        _viewModel.CancelPendingWork();
        CampusPassword.Clear();
        _viewModel.SetCampusPassword(string.Empty);
    }

    private void OnPasswordChanged(object sender, RoutedEventArgs e)
    {
        _viewModel.SetCampusPassword(CampusPassword.Password);
    }

    private void OnPasswordResetRequested(object? sender, EventArgs e)
    {
        CampusPassword.Clear();
    }
}
