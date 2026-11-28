namespace NetPanel.ViewModels;

/// <summary>健康条语义（只用于界面取色，不带 WPF 类型）。</summary>
public enum HealthKind
{
    Ok,
    Warn,
    Danger,
    Idle,
}

/// <summary>网络健康条的一项。</summary>
public sealed class HealthItem
{
    public string Title { get; init; } = "";
    public string Detail { get; init; } = "";
    public HealthKind Kind { get; init; } = HealthKind.Idle;
}

/// <summary>KPI 卡片一项。</summary>
public sealed class KpiItem
{
    public string Label { get; init; } = "";
    public string Value { get; init; } = "";
    public string Unit { get; init; } = "";
    public string Hint { get; init; } = "";
}

/// <summary>键值行（远端状态摘要用）。</summary>
public sealed class KeyValueItem
{
    public string Label { get; init; } = "";
    public string Value { get; init; } = "";
}
