using System.ComponentModel;
using System.Runtime.CompilerServices;

namespace NetPanel.ViewModels;

/// <summary>
/// ViewModel 基类：自己实现的 INotifyPropertyChanged（不加 NuGet）。
/// ViewModel 只依赖 Service 接口，不引用任何 WPF 控件类型。
/// </summary>
public abstract class ViewModelBase : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;

    protected bool SetProperty<T>(ref T field, T value, [CallerMemberName] string? propertyName = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return false;
        field = value;
        OnPropertyChanged(propertyName);
        return true;
    }

    protected void OnPropertyChanged([CallerMemberName] string? propertyName = null)
        => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(propertyName));
}
