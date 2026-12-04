using System.Collections.ObjectModel;
using System.Windows.Input;
using NetPanel.Models;
using NetPanel.Services;

namespace NetPanel.ViewModels;

public sealed class LogViewModel : ViewModelBase
{
    private readonly ILogService _service;
    private readonly CancellationToken _lifetime;
    private readonly Func<Task<bool>> _export;
    private readonly Func<Task> _openDirectory;
    private readonly Func<string, Task<bool>> _confirm;
    private CancellationTokenSource? _refreshCts;
    private bool _isBusy;
    private string _summary = "尚未读取";
    private string _statusText = "";
    private bool _hasError;
    private string _errorReason = "";
    private string _errorCause = "";
    private string _errorSolution = "";

    public LogViewModel(ILogService service, CancellationToken lifetime, Func<Task<bool>> export, Func<Task> openDirectory, Func<string, Task<bool>> confirm)
    {
        _service = service ?? throw new ArgumentNullException(nameof(service));
        _lifetime = lifetime;
        _export = export ?? throw new ArgumentNullException(nameof(export));
        _openDirectory = openDirectory ?? throw new ArgumentNullException(nameof(openDirectory));
        _confirm = confirm ?? throw new ArgumentNullException(nameof(confirm));
        RefreshCommand = new AsyncCommand(RefreshAsync, () => !IsBusy);
        ArchiveCommand = new AsyncCommand(ArchiveAsync, () => !IsBusy);
        DeleteCommand = new AsyncCommand(DeleteAsync, () => !IsBusy);
        ExportCommand = new AsyncCommand(ExportAsync, () => !IsBusy);
        OpenDirectoryCommand = new AsyncCommand(_openDirectory, () => !IsBusy);
    }

    public ObservableCollection<LogEntry> Entries { get; } = new();
    public ICommand RefreshCommand { get; }
    public ICommand ArchiveCommand { get; }
    public ICommand DeleteCommand { get; }
    public ICommand ExportCommand { get; }
    public ICommand OpenDirectoryCommand { get; }
    public bool IsBusy { get => _isBusy; private set { if (SetProperty(ref _isBusy, value)) RaiseCommands(); } }
    public string Summary { get => _summary; private set => SetProperty(ref _summary, value); }
    public string StatusText { get => _statusText; private set => SetProperty(ref _statusText, value); }
    public bool HasError { get => _hasError; private set => SetProperty(ref _hasError, value); }
    public string ErrorReason { get => _errorReason; private set => SetProperty(ref _errorReason, value); }
    public string ErrorCause { get => _errorCause; private set => SetProperty(ref _errorCause, value); }
    public string ErrorSolution { get => _errorSolution; private set => SetProperty(ref _errorSolution, value); }

    public async Task RefreshAsync()
    {
        if (IsBusy) return;
        IsBusy = true;
        HasError = false;
        _refreshCts?.Dispose();
        _refreshCts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);
        try
        {
            await RefreshEntriesAsync(_refreshCts.Token);
        }
        catch (OperationCanceledException) { StatusText = "读取已取消"; }
        finally
        {
            IsBusy = false;
            _refreshCts.Dispose();
            _refreshCts = null;
        }
    }

    private async Task ArchiveAsync()
    {
        if (IsBusy) return;
        IsBusy = true;
        HasError = false;
        try
        {
            if (!await _confirm("归档当前日志")) return;
            var result = await _service.ArchiveAsync(_lifetime);
            if (!result.IsSuccess)
            {
                ShowError(result.Reason, result.PossibleCause, result.Solution);
                return;
            }

            using var refreshCts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);
            _refreshCts = refreshCts;
            await RefreshEntriesAsync(refreshCts.Token);
            StatusText = result.Value ?? "已归档";
        }
        catch (OperationCanceledException)
        {
            StatusText = "归档已取消";
        }
        finally
        {
            _refreshCts?.Dispose();
            _refreshCts = null;
            IsBusy = false;
        }
    }

    private async Task DeleteAsync()
    {
        if (IsBusy) return;
        IsBusy = true;
        HasError = false;
        try
        {
            if (!await _confirm("删除全部日志")) return;
            var result = await _service.DeleteAllAsync(_lifetime);
            if (!result.IsSuccess)
            {
                ShowError(result.Reason, result.PossibleCause, result.Solution);
                return;
            }

            using var refreshCts = CancellationTokenSource.CreateLinkedTokenSource(_lifetime);
            _refreshCts = refreshCts;
            await RefreshEntriesAsync(refreshCts.Token);
            StatusText = $"已删除 {result.Value} 个日志文件";
        }
        catch (OperationCanceledException)
        {
            StatusText = "删除已取消";
        }
        finally
        {
            _refreshCts?.Dispose();
            _refreshCts = null;
            IsBusy = false;
        }
    }

    private async Task ExportAsync()
    {
        if (IsBusy) return;
        IsBusy = true;
        HasError = false;
        try
        {
            StatusText = await _export() ? "日志已导出" : "导出已取消";
        }
        catch (OperationCanceledException)
        {
            StatusText = "导出已取消";
        }
        catch (Exception ex)
        {
            ShowError("导出日志失败", $"{ex.GetType().Name}: {ex.Message}", "请检查目标文件是否可写、磁盘空间是否充足，再重试");
        }
        finally
        {
            IsBusy = false;
        }
    }

    private async Task RefreshEntriesAsync(CancellationToken cancellationToken)
    {
        var result = await _service.ReadAsync(cancellationToken);
        if (!result.IsSuccess || result.Value is null)
        {
            ShowError(result.Reason, result.PossibleCause, result.Solution);
            return;
        }

        Entries.Clear();
        foreach (var entry in result.Value.Entries) Entries.Add(entry);
        Summary = result.Value.Summary;
        StatusText = "已刷新";
    }

    private void ShowError(string reason, string cause, string solution)
    {
        HasError = true;
        ErrorReason = string.IsNullOrWhiteSpace(reason) ? "日志操作失败" : reason;
        ErrorCause = string.IsNullOrWhiteSpace(cause) ? "未知原因" : cause;
        ErrorSolution = string.IsNullOrWhiteSpace(solution) ? "请重试" : solution;
        StatusText = "失败";
    }

    private void RaiseCommands()
    {
        foreach (var command in new[] { RefreshCommand, ArchiveCommand, DeleteCommand, ExportCommand, OpenDirectoryCommand })
            (command as AsyncCommand)?.RaiseCanExecuteChanged();
    }
}
