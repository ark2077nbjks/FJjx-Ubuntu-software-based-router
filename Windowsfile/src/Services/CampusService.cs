using NetPanel.Models;

namespace NetPanel.Services;

public sealed class CampusService : ICampusService
{
    public async Task<Result<CampusCredentials>> ReadCredentialsAsync(CancellationToken cancellationToken)
    {
        try
        {
            var credentials = await Task.Run(() =>
            {
                var saved = CampusLogin.LoadCreds();
                return new CampusCredentials(
                    saved.Username,
                    CampusLogin.UnprotectPassword(saved),
                    saved.Interface,
                    saved.UserType);
            }, cancellationToken);
            return Result<CampusCredentials>.Success(credentials);
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            AppPaths.Log("[校园网] 读取账号异常: " + ex.GetType().Name + ": " + ex.Message);
            return Result<CampusCredentials>.Failure(
                "读取校园网账号失败",
                "本机账号数据无法读取",
                "重新填写账号和密码后重试");
        }
    }

    public async Task<Result<string>> LoginAsync(
        string username,
        string password,
        string networkInterface,
        string userType,
        CancellationToken cancellationToken)
    {
        try
        {
            var credentials = await Task.Run(CampusLogin.LoadCreds, cancellationToken);
            var selectedInterface = string.IsNullOrWhiteSpace(networkInterface)
                ? credentials.Interface
                : networkInterface;
            var result = await CampusLogin.LoginAsync(username, password, selectedInterface, userType, cancellationToken);
            await Task.Run(
                () => CampusLogin.SaveCreds(username, password, selectedInterface, userType),
                cancellationToken);
            return result.Ok
                ? Result<string>.Success(result.Msg)
                : Result<string>.Failure(
                    "校园网登录未完成",
                    result.Msg,
                    "检查账号、运营商和校园网连接后重试");
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            AppPaths.Log("[校园网] 登录异常: " + ex.GetType().Name + ": " + ex.Message);
            return Result<string>.Failure(
                "校园网登录失败",
                "远端连接或门户请求异常",
                "检查软路由连接和账号配置后重试");
        }
    }

    public async Task<Result<string>> LogoutAsync(string username, CancellationToken cancellationToken)
    {
        try
        {
            var result = await CampusLogin.LogoutAsync(username, cancellationToken);
            return result.Ok
                ? Result<string>.Success(result.Msg)
                : Result<string>.Failure(
                    "校园网注销未完成",
                    result.Msg,
                    "检查校园网连接后重试");
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            AppPaths.Log("[校园网] 注销异常: " + ex.GetType().Name + ": " + ex.Message);
            return Result<string>.Failure(
                "校园网注销失败",
                "远端连接或门户请求异常",
                "检查软路由连接后重试");
        }
    }

    public async Task<Result<string>> QueryStatusAsync(CancellationToken cancellationToken)
    {
        try
        {
            var status = await CampusLogin.StatusAsync(cancellationToken);
            return Result<string>.Success(status);
        }
        catch (OperationCanceledException)
        {
            throw;
        }
        catch (Exception ex)
        {
            AppPaths.Log("[校园网] 状态查询异常: " + ex.GetType().Name + ": " + ex.Message);
            return Result<string>.Failure(
                "查询校园网状态失败",
                "远端连接或状态探测异常",
                "检查软路由连接后重试");
        }
    }
}
