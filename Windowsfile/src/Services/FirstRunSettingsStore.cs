using System.IO;
using System.Text;
using System.Text.Json;
using NetPanel.Models;
using NetPanel.ViewModels;

namespace NetPanel.Services;

/// <summary>Persists first-run settings in the existing remote and campus data files.</summary>
public sealed class FirstRunSettingsStore : IFirstRunSettingsStore
{
    private static readonly JsonSerializerOptions JsonOptions = new() { WriteIndented = true };
    private static string CampusFile => Path.Combine(AppPaths.DataDir, "campus.json");

    public async Task<Result<bool>> SaveAsync(
        FirstRunCredentials credentials,
        CancellationToken cancellationToken)
    {
        if (credentials is null
            || string.IsNullOrWhiteSpace(credentials.RouterAddress)
            || string.IsNullOrWhiteSpace(credentials.RouterUsername)
            || string.IsNullOrWhiteSpace(credentials.CampusUsername)
            || string.IsNullOrEmpty(credentials.CampusPassword))
        {
            return SaveFailure();
        }

        try
        {
            return await Task.Run(
                () => SaveCore(credentials, cancellationToken),
                cancellationToken);
        }
        catch (OperationCanceledException)
        {
            return Result<bool>.Failure(
                "设置未保存。",
                "保存操作已取消。",
                "确认设置后重新保存。");
        }
        catch (Exception)
        {
            return SaveFailure();
        }
    }

    public async Task<Result<FirstRunStoredSettings>> LoadAsync(CancellationToken cancellationToken)
    {
        try
        {
            return await Task.Run(
                () => LoadCore(cancellationToken),
                cancellationToken);
        }
        catch (OperationCanceledException)
        {
            return Result<FirstRunStoredSettings>.Failure(
                "设置尚未读取。",
                "读取操作已取消。",
                "重新打开首次设置后重试。");
        }
        catch (Exception)
        {
            return Result<FirstRunStoredSettings>.Failure(
                "无法读取首次设置。",
                "本机配置文件格式无效或读取失败。",
                "检查 data 文件夹中的配置文件后重试。");
        }
    }

    private static Result<bool> SaveCore(
        FirstRunCredentials credentials,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        Directory.CreateDirectory(AppPaths.DataDir);

        var remoteFile = AppPaths.RemoteFile;
        var campusFile = CampusFile;
        var originalRemote = ReadIfExists(remoteFile);
        var originalCampus = ReadIfExists(campusFile);
        var remote = originalRemote is null
            ? new RemoteConfig()
            : JsonSerializer.Deserialize<RemoteConfig>(originalRemote) ?? new RemoteConfig();
        var campus = originalCampus is null
            ? new CampusCreds()
            : JsonSerializer.Deserialize<CampusCreds>(originalCampus) ?? new CampusCreds();

        remote.Host = credentials.RouterAddress.Trim();
        remote.Hosts = string.Empty;
        remote.User = credentials.RouterUsername.Trim();
        campus.Username = credentials.CampusUsername.Trim();
        campus.PasswordEnc = Dpapi.Protect(credentials.CampusPassword);
        if (string.IsNullOrEmpty(campus.PasswordEnc))
            return SaveFailure();

        var decryptedPassword = Dpapi.Unprotect(campus.PasswordEnc);
        if (!string.Equals(decryptedPassword, credentials.CampusPassword, StringComparison.Ordinal))
            return SaveFailure();

        var suffix = Guid.NewGuid().ToString("N");
        var remoteTemp = Path.Combine(AppPaths.DataDir, $".first-run-{suffix}.remote.tmp");
        var campusTemp = Path.Combine(AppPaths.DataDir, $".first-run-{suffix}.campus.tmp");
        var remoteReplaced = false;

        try
        {
            File.WriteAllText(remoteTemp, JsonSerializer.Serialize(remote, JsonOptions), new UTF8Encoding(false));
            File.WriteAllText(campusTemp, JsonSerializer.Serialize(campus, JsonOptions), new UTF8Encoding(false));
            cancellationToken.ThrowIfCancellationRequested();

            File.Move(remoteTemp, remoteFile, overwrite: true);
            remoteReplaced = true;
            cancellationToken.ThrowIfCancellationRequested();
            File.Move(campusTemp, campusFile, overwrite: true);

            return Result<bool>.Success(true);
        }
        catch
        {
            if (remoteReplaced)
                RestoreFile(remoteFile, originalRemote);
            throw;
        }
        finally
        {
            TryDelete(remoteTemp);
            TryDelete(campusTemp);
        }
    }

    private static Result<FirstRunStoredSettings> LoadCore(CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var remoteBytes = ReadIfExists(AppPaths.RemoteFile);
        var campusBytes = ReadIfExists(CampusFile);
        var remote = remoteBytes is null
            ? new RemoteConfig()
            : JsonSerializer.Deserialize<RemoteConfig>(remoteBytes) ?? new RemoteConfig();
        var campus = campusBytes is null
            ? new CampusCreds()
            : JsonSerializer.Deserialize<CampusCreds>(campusBytes) ?? new CampusCreds();

        if (string.IsNullOrEmpty(campus.PasswordEnc))
            return Result<FirstRunStoredSettings>.Success(NeedsPasswordReentry(remote, campus, false));

        try
        {
            var password = Dpapi.Unprotect(campus.PasswordEnc);
            if (string.IsNullOrEmpty(password))
                return Result<FirstRunStoredSettings>.Success(NeedsPasswordReentry(remote, campus, true));

            return Result<FirstRunStoredSettings>.Success(
                new FirstRunStoredSettings(remote.Host, remote.User, campus.Username, password));
        }
        catch (Exception)
        {
            return Result<FirstRunStoredSettings>.Success(NeedsPasswordReentry(remote, campus, true));
        }
    }

    private static FirstRunStoredSettings NeedsPasswordReentry(
        RemoteConfig remote,
        CampusCreds campus,
        bool decryptionFailed)
    {
        return new FirstRunStoredSettings(
            remote.Host,
            remote.User,
            campus.Username,
            string.Empty,
            true,
            "校园网密码需要重新输入。",
            decryptionFailed
                ? "加密数据无法由当前 Windows 用户解开。"
                : "本机尚未保存校园网密码。",
            "重新填写校园网密码并保存设置。");
    }

    private static byte[]? ReadIfExists(string path)
        => File.Exists(path) ? File.ReadAllBytes(path) : null;

    private static void RestoreFile(string path, byte[]? original)
    {
        if (original is null)
        {
            TryDelete(path);
            return;
        }

        var restoreTemp = Path.Combine(AppPaths.DataDir, $".first-run-{Guid.NewGuid():N}.restore.tmp");
        try
        {
            File.WriteAllBytes(restoreTemp, original);
            File.Move(restoreTemp, path, overwrite: true);
        }
        finally
        {
            TryDelete(restoreTemp);
        }
    }

    private static void TryDelete(string path)
    {
        try { File.Delete(path); }
        catch { }
    }

    private static Result<bool> SaveFailure()
        => Result<bool>.Failure(
            "设置未保存。",
            "本机配置文件不可写，或密码加密校验未通过。",
            "检查 data 文件夹后重试；密码不会写入日志。");
}

/// <summary>Loaded values and any password-reentry prompt needed by the first-run page.</summary>
public sealed class FirstRunStoredSettings
{
    public FirstRunStoredSettings(
        string routerAddress,
        string routerUsername,
        string campusUsername,
        string campusPassword,
        bool requiresPasswordReentry = false,
        string passwordErrorReason = "",
        string passwordErrorCause = "",
        string passwordErrorSolution = "")
    {
        RouterAddress = routerAddress;
        RouterUsername = routerUsername;
        CampusUsername = campusUsername;
        CampusPassword = campusPassword;
        RequiresPasswordReentry = requiresPasswordReentry;
        PasswordErrorReason = passwordErrorReason;
        PasswordErrorCause = passwordErrorCause;
        PasswordErrorSolution = passwordErrorSolution;
    }

    public string RouterAddress { get; }
    public string RouterUsername { get; }
    public string CampusUsername { get; }
    public string CampusPassword { get; }
    public bool RequiresPasswordReentry { get; }
    public string PasswordErrorReason { get; }
    public string PasswordErrorCause { get; }
    public string PasswordErrorSolution { get; }
}
