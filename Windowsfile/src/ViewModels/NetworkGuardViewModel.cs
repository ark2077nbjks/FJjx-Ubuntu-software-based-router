namespace NetPanel.ViewModels;

/// <summary>F9 占位。后端 B5 接口就绪前不定义服务成员或界面。</summary>
public sealed class NetworkGuardViewModel : ViewModelBase
{
    public bool IsAvailable => false;
    public string StatusText => "网络变更守卫等待后端 B5 接口";
}
