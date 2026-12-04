using System.Windows.Input;
using NetPanel.Models;
using NetPanel.Services;
using NetPanel.ViewModels;
using Xunit;

namespace NetPanel.ViewModels
{
    public static class NetworkGate
    {
        public static bool IsBusy => false;
        public static bool TryEnter(string label) => false;
        public static void Exit() { }
        public static Task<NetworkGateOutcome> RunAsync(
            string label,
            Func<CancellationToken, Task<(bool Ok, string Detail)>> action,
            CancellationToken cancellationToken)
            => Task.FromResult(new NetworkGateOutcome(false, false, "测试替身未执行网络操作"));
    }
}

namespace NetPanel.Services
{
    public sealed class CampusService : ICampusService
    {
        public Task<Result<CampusCredentials>> ReadCredentialsAsync(CancellationToken cancellationToken)
            => throw new NotSupportedException();

        public Task<Result<string>> LoginAsync(
            string username,
            string password,
            string networkInterface,
            string userType,
            CancellationToken cancellationToken)
            => throw new NotSupportedException();

        public Task<Result<string>> LogoutAsync(string username, CancellationToken cancellationToken)
            => throw new NotSupportedException();

        public Task<Result<string>> QueryStatusAsync(CancellationToken cancellationToken)
            => throw new NotSupportedException();
    }
}

namespace NetPanel.Tests
{
public sealed class LogViewModelTests
{
    [Fact]
    public async Task ArchiveCommandConfirmsBeforeArchiving()
    {
        var service = new FakeLogService();
        string? confirmedAction = null;
        var viewModel = CreateViewModel(service, () => Task.FromResult(true),
            action => { confirmedAction = action; return Task.FromResult(true); });

        Assert.True(viewModel.ArchiveCommand.CanExecute(null));
        await ExecuteAndWaitAsync(viewModel.ArchiveCommand);

        Assert.Equal("归档当前日志", confirmedAction);
        Assert.Equal(1, service.ArchiveCalls);
        Assert.Equal(1, service.ReadCalls);
    }

    [Fact]
    public async Task ArchiveCommandStopsWhenConfirmationIsDeclined()
    {
        var service = new FakeLogService();
        string? confirmedAction = null;
        var viewModel = CreateViewModel(service, () => Task.FromResult(true),
            action => { confirmedAction = action; return Task.FromResult(false); });

        await ExecuteAndWaitAsync(viewModel.ArchiveCommand);

        Assert.Equal("归档当前日志", confirmedAction);
        Assert.Equal(0, service.ArchiveCalls);
    }

    [Fact]
    public async Task DeleteCommandConfirmsBeforeDeleting()
    {
        var service = new FakeLogService();
        string? confirmedAction = null;
        var viewModel = CreateViewModel(service, () => Task.FromResult(true),
            action => { confirmedAction = action; return Task.FromResult(true); });

        await ExecuteAndWaitAsync(viewModel.DeleteCommand);

        Assert.Equal("删除全部日志", confirmedAction);
        Assert.Equal(1, service.DeleteCalls);
    }

    [Fact]
    public async Task ArchiveCommandHandlesCancellationWithoutUncaughtCommandError()
    {
        var service = new FakeLogService
        {
            ArchiveAction = _ => Task.FromException<Result<string>>(new OperationCanceledException()),
        };
        var viewModel = CreateViewModel(service, () => Task.FromResult(true), _ => Task.FromResult(true));

        await ExecuteAndWaitAsync(viewModel.ArchiveCommand);

        Assert.Null(((AsyncCommand)viewModel.ArchiveCommand).LastError);
        Assert.Equal("归档已取消", viewModel.StatusText);
    }

    [Fact]
    public async Task DeleteCommandHandlesCancellationWithoutUncaughtCommandError()
    {
        var service = new FakeLogService
        {
            DeleteAction = _ => Task.FromException<Result<int>>(new OperationCanceledException()),
        };
        var viewModel = CreateViewModel(service, () => Task.FromResult(true), _ => Task.FromResult(true));

        await ExecuteAndWaitAsync(viewModel.DeleteCommand);

        Assert.Null(((AsyncCommand)viewModel.DeleteCommand).LastError);
        Assert.Equal("删除已取消", viewModel.StatusText);
    }

    [Fact]
    public async Task ExportCommandInvokesExportAction()
    {
        var service = new FakeLogService();
        var exportCalls = 0;
        var viewModel = CreateViewModel(service, () =>
        {
            exportCalls++;
            return Task.FromResult(true);
        }, _ => Task.FromResult(true));

        Assert.True(viewModel.ExportCommand.CanExecute(null));
        await ExecuteAndWaitAsync(viewModel.ExportCommand);

        Assert.Equal(1, exportCalls);
        Assert.False(viewModel.HasError);
    }

    [Fact]
    public async Task ExportCancellationDoesNotReportSuccess()
    {
        var viewModel = CreateViewModel(new FakeLogService(), () => Task.FromResult(false),
            _ => Task.FromResult(true));

        await ExecuteAndWaitAsync(viewModel.ExportCommand);

        Assert.Equal("导出已取消", viewModel.StatusText);
        Assert.False(viewModel.HasError);
    }

    [Fact]
    public async Task ExportFailureIsShownAsThreePartError()
    {
        var service = new FakeLogService();
        var viewModel = CreateViewModel(service,
            () => Task.FromException<bool>(new IOException("无法写入目标文件")),
            _ => Task.FromResult(true));

        await ExecuteAndWaitAsync(viewModel.ExportCommand);

        Assert.True(viewModel.HasError);
        Assert.Equal("导出日志失败", viewModel.ErrorReason);
        Assert.Contains("IOException", viewModel.ErrorCause);
        Assert.False(string.IsNullOrWhiteSpace(viewModel.ErrorSolution));
    }

    private static LogViewModel CreateViewModel(
        FakeLogService service,
        Func<Task<bool>> export,
        Func<string, Task<bool>> confirm)
        => new(service, CancellationToken.None, export, () => Task.CompletedTask, confirm);

    private static async Task ExecuteAndWaitAsync(ICommand command)
    {
        var completed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        EventHandler handler = (_, _) =>
        {
            if (command.CanExecute(null)) completed.TrySetResult();
        };
        command.CanExecuteChanged += handler;
        try
        {
            command.Execute(null);
            if (command.CanExecute(null)) completed.TrySetResult();
            await completed.Task.WaitAsync(TimeSpan.FromSeconds(5));
        }
        finally
        {
            command.CanExecuteChanged -= handler;
        }
    }

    private sealed class FakeLogService : ILogService
    {
        public int ArchiveCalls { get; private set; }
        public int DeleteCalls { get; private set; }
        public int ReadCalls { get; private set; }
        public Func<CancellationToken, Task<Result<string>>>? ArchiveAction { get; init; }
        public Func<CancellationToken, Task<Result<int>>>? DeleteAction { get; init; }

        public Task<Result<LogReadResult>> ReadAsync(CancellationToken cancellationToken)
        {
            ReadCalls++;
            return Task.FromResult(Result<LogReadResult>.Success(new LogReadResult([], "日志")));
        }

        public Task<Result<string>> ArchiveAsync(CancellationToken cancellationToken)
        {
            ArchiveCalls++;
            if (ArchiveAction is not null) return ArchiveAction(cancellationToken);
            return Task.FromResult(Result<string>.Success("已归档当前日志"));
        }

        public Task<Result<int>> DeleteAllAsync(CancellationToken cancellationToken)
        {
            DeleteCalls++;
            if (DeleteAction is not null) return DeleteAction(cancellationToken);
            return Task.FromResult(Result<int>.Success(0));
        }

        public Task<string> BuildExportTextAsync(CancellationToken cancellationToken)
            => Task.FromResult(string.Empty);
    }
}
}
