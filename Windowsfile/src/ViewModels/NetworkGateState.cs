using System.ComponentModel;
using System.Runtime.CompilerServices;

namespace NetPanel.ViewModels;

/// <summary>网络锁当前状态及最近操作结果。</summary>
public sealed class NetworkGateState : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;

    private void Set<T>(ref T field, T value, [CallerMemberName] string? name = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return;
        field = value;
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
    }

    private bool _isBusy;
    public bool IsBusy { get => _isBusy; private set => Set(ref _isBusy, value); }

    private string _label = "";
    public string Label { get => _label; private set => Set(ref _label, value); }

    private DateTime _startedAt;
    public DateTime StartedAt { get => _startedAt; private set => Set(ref _startedAt, value); }

    private string _lastLabel = "";
    public string LastLabel { get => _lastLabel; private set => Set(ref _lastLabel, value); }

    private bool _lastOk;
    public bool LastOk { get => _lastOk; private set => Set(ref _lastOk, value); }

    private string _lastDetail = "";
    public string LastDetail { get => _lastDetail; private set => Set(ref _lastDetail, value); }

    internal void Begin(string label, DateTime at)
    {
        Label = label;
        StartedAt = at;
        IsBusy = true;
    }

    internal void End(string label, bool ok, string detail)
    {
        LastLabel = label;
        LastOk = ok;
        LastDetail = detail;
        IsBusy = false;
    }
}
