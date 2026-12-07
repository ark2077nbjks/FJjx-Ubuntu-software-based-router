using NetPanel.Models;
using NetPanel.Services;
using NetPanel.ViewModels;
using Xunit;

namespace NetPanel.Tests;

public sealed class CampusViewModelTests
{
    [Fact]
    public async Task InitializeLoadsCredentialsAndRendersStatus()
    {
        var service = new FakeCampusService
        {
            Credentials = Result<CampusCredentials>.Success(
                new CampusCredentials("student", "test-secret", "wan0", "cmcc")),
            Status = Result<string>.Success("收到 HTTP 204，网络已直连。"),
        };
        var viewModel = CreateViewModel(service);

        await viewModel.InitializeAsync();

        Assert.Equal("student", viewModel.Username);
        Assert.Equal("test-secret", viewModel.Password);
        Assert.Equal(1, viewModel.ProviderIndex);
        Assert.Equal("已联网", viewModel.StatusTitle);
        Assert.Contains("HTTP 204", viewModel.StatusDetails, StringComparison.Ordinal);
    }

    [Fact]
    public async Task LoginUsesGlobalGateAndRedactsPasswordFromThreePartError()
    {
        var service = new FakeCampusService
        {
            Credentials = Result<CampusCredentials>.Success(
                new CampusCredentials("student", "test-secret", "wan0", "unicom")),
            LoginResult = Result<string>.Failure(
                "登录失败",
                "门户拒绝了 test-secret",
                "请更新 test-secret 后重试"),
        };
        var gateCalls = 0;
        var viewModel = CreateViewModel(service,
            gate: async (label, action, cancellationToken) =>
            {
                Assert.Equal("校园网登录", label);
                gateCalls++;
                var result = await action(cancellationToken);
                return new NetworkGateOutcome(true, result.Ok, result.Detail);
            },
            confirmLogin: () => Task.FromResult(true));

        await viewModel.InitializeAsync();
        viewModel.LoginCommand.Execute(null);
        await service.LoginStarted.Task.WaitAsync(TimeSpan.FromSeconds(2));

        Assert.Equal(1, gateCalls);
        Assert.Equal("wan0", service.LastInterface);
        Assert.Equal("unicom", service.LastUserType);
        Assert.DoesNotContain("test-secret", viewModel.ErrorCause, StringComparison.Ordinal);
        Assert.DoesNotContain("test-secret", viewModel.ErrorSolution, StringComparison.Ordinal);
        Assert.StartsWith("发生了什么：", viewModel.ErrorReason, StringComparison.Ordinal);
        Assert.StartsWith("可能原因：", viewModel.ErrorCause, StringComparison.Ordinal);
        Assert.StartsWith("怎么解决：", viewModel.ErrorSolution, StringComparison.Ordinal);
    }

    [Fact]
    public async Task DeclinedLogoutDoesNotCallServiceOrAcquireGate()
    {
        var service = new FakeCampusService
        {
            Credentials = Result<CampusCredentials>.Success(
                new CampusCredentials("student", "", "wan0", "unicom")),
        };
        var gateCalls = 0;
        var viewModel = CreateViewModel(service,
            confirmLogout: () => Task.FromResult(false),
            gate: (_, _, _) =>
            {
                gateCalls++;
                return Task.FromResult(new NetworkGateOutcome(true, true, "unexpected"));
            });

        await viewModel.InitializeAsync();
        viewModel.LogoutCommand.Execute(null);
        await Task.Yield();

        Assert.Equal(0, gateCalls);
        Assert.Equal(0, service.LogoutCalls);
        Assert.False(viewModel.IsLoading);
    }

    private static CampusViewModel CreateViewModel(
        FakeCampusService service,
        Func<Task<bool>>? confirmLogout = null,
        Func<string, Func<CancellationToken, Task<(bool Ok, string Detail)>>, CancellationToken, Task<NetworkGateOutcome>>? gate = null,
        Func<Task<bool>>? confirmLogin = null)
        => new(
            service,
            CancellationToken.None,
            confirmLogout ?? (() => Task.FromResult(true)),
            gate ?? (async (_, action, cancellationToken) =>
            {
                var result = await action(cancellationToken);
                return new NetworkGateOutcome(true, result.Ok, result.Detail);
            }),
            confirmLogin);

    private sealed class FakeCampusService : ICampusService
    {
        public Result<CampusCredentials> Credentials { get; set; } =
            Result<CampusCredentials>.Success(new CampusCredentials("", "", "", "unicom"));
        public Result<string> LoginResult { get; set; } = Result<string>.Success("登录成功");
        public Result<string> Status { get; set; } = Result<string>.Success("当前已联网。");
        public TaskCompletionSource LoginStarted { get; } =
            new(TaskCreationOptions.RunContinuationsAsynchronously);
        public string? LastInterface { get; private set; }
        public string? LastUserType { get; private set; }
        public int LogoutCalls { get; private set; }

        public Task<Result<CampusCredentials>> ReadCredentialsAsync(CancellationToken cancellationToken)
        {
            cancellationToken.ThrowIfCancellationRequested();
            return Task.FromResult(Credentials);
        }

        public Task<Result<string>> LoginAsync(
            string username,
            string password,
            string networkInterface,
            string userType,
            CancellationToken cancellationToken)
        {
            cancellationToken.ThrowIfCancellationRequested();
            LastInterface = networkInterface;
            LastUserType = userType;
            LoginStarted.TrySetResult();
            return Task.FromResult(LoginResult);
        }

        public Task<Result<string>> LogoutAsync(string username, CancellationToken cancellationToken)
        {
            cancellationToken.ThrowIfCancellationRequested();
            LogoutCalls++;
            return Task.FromResult(Result<string>.Success("已注销"));
        }

        public Task<Result<string>> QueryStatusAsync(CancellationToken cancellationToken)
        {
            cancellationToken.ThrowIfCancellationRequested();
            return Task.FromResult(Status);
        }
    }
}
