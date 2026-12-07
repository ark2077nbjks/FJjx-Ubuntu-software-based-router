namespace NetPanel.Models;

public sealed record LocalAdapterInfo(
    string Name,
    string Description,
    string Status,
    string LinkSpeed,
    string Mac,
    string Ip,
    string Gateway,
    bool IsDisabled,
    string Kind = "")
{
    public bool IsConnected => Status.Equals("Up", StringComparison.OrdinalIgnoreCase);
    public bool IsNotPresent => Status.Equals("Not Present", StringComparison.OrdinalIgnoreCase);
    public string StatusText => IsDisabled ? "已禁用" : Status.Trim() switch
    {
        "Up" => "已连接",
        "Disconnected" => "未连接",
        "Disabled" => "已禁用",
        "Not Present" => "未就绪",
        _ => string.IsNullOrWhiteSpace(Status) ? "未知" : Status,
    };
    public bool CanEnable => IsDisabled && CanChangeState;
    public bool CanDisable => !IsDisabled && !IsNotPresent && CanChangeState;

    private bool CanChangeState => Kind is "" or "物理";
}
