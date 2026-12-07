using NetPanel.Models;

namespace NetPanel.Services;

public sealed class LocalAdapterService : ILocalAdapterService
{
    public async Task<Result<IReadOnlyList<LocalAdapterInfo>>> CollectAsync(CancellationToken cancellationToken)
    {
        try
        {
            var inventory = await Task.Run(
                () => StatusGather.GetAdapterInventoryAsync(cancellationToken),
                cancellationToken);
            IReadOnlyList<LocalAdapterInfo> result = inventory.Adapters
                .Select(adapter => new LocalAdapterInfo(
                    adapter.Name,
                    adapter.Description,
                    adapter.Status,
                    adapter.LinkSpeed,
                    adapter.Mac,
                    adapter.Ip,
                    adapter.Gateway,
                    adapter.IsDisabled,
                    adapter.Kind))
                .ToArray();
            return Result<IReadOnlyList<LocalAdapterInfo>>.Success(result);
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            AppPaths.Log("[网卡] 读取异常: " + ex.GetType().Name + ": " + ex.Message);
            return Result<IReadOnlyList<LocalAdapterInfo>>.Failure(
                "读取本机网卡失败",
                "PowerShell 查询或系统网卡信息读取失败",
                "检查系统权限和网卡状态后重试");
        }
    }

    public async Task<Result<string>> SetEnabledAsync(string name, bool enabled, CancellationToken cancellationToken)
    {
        try
        {
            var result = await Task.Run(
                () => AdapterOps.SetEnabledAsync(name, enabled, cancellationToken),
                cancellationToken);
            return result.Ok
                ? Result<string>.Success(result.Message)
                : Result<string>.Failure(
                    $"{(enabled ? "启用" : "禁用")}网卡失败",
                    string.IsNullOrWhiteSpace(result.Message) ? "系统没有返回原因" : result.Message,
                    "检查系统权限和网卡状态后重试");
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            AppPaths.Log("[网卡] 启停异常: " + ex.GetType().Name + ": " + ex.Message);
            return Result<string>.Failure(
                $"{(enabled ? "启用" : "禁用")}网卡异常",
                ex.Message,
                "检查系统权限和网卡状态后重试");
        }
    }
}
