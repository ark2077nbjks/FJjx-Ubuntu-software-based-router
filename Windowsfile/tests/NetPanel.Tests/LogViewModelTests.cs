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
        var viewModel = CreateViewModel(service, () => Task.CompletedTask,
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
        var viewModel = CreateViewModel(service, () => Task.CompletedTask,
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
        var viewModel = CreateViewModel(service, () => Task.CompletedTask,
            action => { confirmedAction = action; return Task.FromResult(true); });

        await ExecuteAndWaitAsync(viewModel.DeleteCommand);

        Assert.Equal("删除全部日志", confirmedAction);
        Assert.Equal(1, service.DeleteCalls);
    }

    [Fact]
    public async Task ExportCommandInvokesExportAction()
    {
        var service = new FakeLogService();
        var exportCalls = 0;
        var viewModel = CreateViewModel(service, () =>
        {
            exportCalls++;
            return Task.CompletedTask;
        }, _ => Task.FromResult(true));

        Assert.True(viewModel.ExportCommand.CanExecute(null));
        await ExecuteAndWaitAsync(viewModel.ExportCommand);

        Assert.Equal(1, exportCalls);
        Assert.False(viewModel.HasError);
    }

    [Fact]
    public async Task ExportFailureIsShownAsThreePartError()
    {
        var service = new FakeLogService();
        var viewModel = CreateViewModel(service,
            () => Task.FromException(new IOException("无法写入目标文件")),
            _ => Task.FromResult(true));

        await ExecuteAndWaitAsync(viewModel.ExportCommand);

        Assert.True(viewModel.HasError);
        Assert.Equal("导出日志失败", viewModel.ErrorReason);
        Assert.Contains("IOException", viewModel.ErrorCause);
        Assert.False(string.IsNullOrWhiteSpace(viewModel.ErrorSolution));
    }

    private static LogViewModel CreateViewModel(
        FakeLogService service,
        Func<Task> export,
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

        public Task<Result<LogReadResult>> ReadAsync(CancellationToken cancellationToken)
        {
            ReadCalls++;
            return Task.FromResult(Result<LogReadResult>.Success(new LogReadResult([], "日志")));
        }

        public Task<Result<string>> ArchiveAsync(CancellationToken cancellationToken)
        {
            ArchiveCalls++;
            return Task.FromResult(Result<string>.Success("已归档当前日志"));
        }

        public Task<Result<int>> DeleteAllAsync(CancellationToken cancellationToken)
        {
            DeleteCalls++;
            return Task.FromResult(Result<int>.Success(0));
        }

        public Task<string> BuildExportTextAsync(CancellationToken cancellationToken)
            => Task.FromResult(string.Empty);
    }
}
}
