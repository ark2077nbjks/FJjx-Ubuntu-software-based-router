using System.ComponentModel;

namespace NetPanel.ViewModels;

public sealed class NetworkGateIslandViewModel : ViewModelBase, IDisposable
{
    private readonly NetworkGateState _state;
    private readonly Func<string> _connectionStatus;
    private readonly Func<bool> _connectionIsOnline;
    private readonly Func<Task> _cancelCurrent;
    private CancellationTokenSource? _resultCts;
    private bool _wasBusy;
    private bool _isResultVisible;
    private string _elapsedText = "";

    public NetworkGateIslandViewModel(
        NetworkGateState state,
        Func<string> connectionStatus,
        Func<bool> connectionIsOnline,
        Func<Task> cancelCurrent)
    {
        _state = state ?? throw new ArgumentNullException(nameof(state));
        _connectionStatus = connectionStatus ?? throw new ArgumentNullException(nameof(connectionStatus));
        _connectionIsOnline = connectionIsOnline ?? throw new ArgumentNullException(nameof(connectionIsOnline));
        _cancelCurrent = cancelCurrent ?? throw new ArgumentNullException(nameof(cancelCurrent));
        _wasBusy = state.IsBusy;
        state.PropertyChanged += OnStatePropertyChanged;
    }

    public bool IsBusy => _state.IsBusy;
    public bool IsIdle => !_state.IsBusy && !_isResultVisible;
    public bool IsResultVisible => _isResultVisible;
    public string OperationName => _state.Label;
    public bool LastOperationSucceeded => _state.LastOk;
    public string LastOperationName => _state.LastLabel;
    public string ResultDetail => _state.LastDetail;
    public string ResultStatusText => _state.LastOk ? "已完成" : _state.LastDetail == "已取消" ? "已取消" : "失败";
    public string ConnectionStatus => _connectionStatus();
    public bool ConnectionIsOnline => _connectionIsOnline();
    public string ElapsedText => _elapsedText;

    public Task CancelAsync() => _cancelCurrent();

    public void RefreshConnectionStatus()
    {
        OnPropertyChanged(nameof(ConnectionStatus));
        OnPropertyChanged(nameof(ConnectionIsOnline));
    }

    public void RefreshElapsed()
    {
        if (!_state.IsBusy) return;
        var seconds = Math.Max(0, (DateTime.Now - _state.StartedAt).TotalSeconds);
        var text = $"已运行 {seconds:0} 秒";
        SetProperty(ref _elapsedText, text, nameof(ElapsedText));
    }

    private void OnStatePropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        OnPropertyChanged(nameof(IsBusy));
        OnPropertyChanged(nameof(OperationName));
        OnPropertyChanged(nameof(LastOperationSucceeded));
        OnPropertyChanged(nameof(LastOperationName));
        OnPropertyChanged(nameof(ResultDetail));
        OnPropertyChanged(nameof(ResultStatusText));

        if (_state.IsBusy)
        {
            _wasBusy = true;
            _resultCts?.Cancel();
            _isResultVisible = false;
            OnPropertyChanged(nameof(IsResultVisible));
            OnPropertyChanged(nameof(IsIdle));
            RefreshElapsed();
            return;
        }

        if (!_wasBusy) return;
        _wasBusy = false;
        _isResultVisible = !string.IsNullOrWhiteSpace(_state.LastLabel);
        OnPropertyChanged(nameof(IsResultVisible));
        OnPropertyChanged(nameof(IsIdle));
        _ = HideResultAfterDelayAsync();
    }

    private async Task HideResultAfterDelayAsync()
    {
        _resultCts?.Dispose();
        _resultCts = new CancellationTokenSource();
        try
        {
            await Task.Delay(TimeSpan.FromSeconds(2), _resultCts.Token);
            _isResultVisible = false;
            OnPropertyChanged(nameof(IsResultVisible));
            OnPropertyChanged(nameof(IsIdle));
        }
        catch (OperationCanceledException)
        {
        }
    }

    public void Dispose()
    {
        _state.PropertyChanged -= OnStatePropertyChanged;
        _resultCts?.Cancel();
        _resultCts?.Dispose();
    }
}
