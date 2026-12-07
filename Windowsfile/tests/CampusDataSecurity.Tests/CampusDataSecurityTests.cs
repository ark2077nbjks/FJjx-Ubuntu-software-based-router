using System.Text.Json;
using NetPanel.Models;
using NetPanel.Services;
using Xunit;

namespace NetPanel.CampusDataSecurity.Tests;

public sealed class CampusDataSecurityTests : IDisposable
{
    private readonly DirectoryInfo _testDirectory = CreateTestDirectory();
    private readonly string _syntheticPassword = Guid.NewGuid().ToString("N");

    public CampusDataSecurityTests()
    {
        AppPaths.TestDirectory = _testDirectory.FullName;
    }

    public void Dispose()
    {
        AppPaths.TestDirectory = null;
        foreach (var file in _testDirectory.EnumerateFiles("*", SearchOption.AllDirectories))
        {
            file.Attributes = FileAttributes.Normal;
        }
        _testDirectory.Delete(recursive: true);
    }

    [Fact]
    public async Task CampusLoginSaveWritesOnlyDpapiCiphertext()
    {
        AppPaths.Ensure();
        CampusLogin.SaveCreds("synthetic-user", _syntheticPassword, "eth0");

        var json = await File.ReadAllTextAsync(Path.Combine(AppPaths.DataDir, "campus.json"));
        AssertEncryptedPassword(json, _syntheticPassword);
    }

    [Theory]
    [InlineData("Password")]
    [InlineData("pAsSwOrD")]
    public async Task MigrationEncryptsLegacyPasswordBeforeBackup(string legacyPasswordName)
    {
        await WriteCampusAsync(legacyPasswordName, includeSchemaVersion: false);

        var result = await DataMigration.MigrateAsync();

        Assert.True(result.IsSuccess);
        AssertEncryptedPassword(
            await File.ReadAllTextAsync(Path.Combine(AppPaths.DataDir, "campus.json")),
            _syntheticPassword);

        var backupCampusFile = Path.Combine(Assert.Single(GetBackupDirectories()), "campus.json");
        AssertEncryptedPassword(await File.ReadAllTextAsync(backupCampusFile), _syntheticPassword);
    }

    [Fact]
    public async Task MigrationConvertsLegacyPasswordWhenSchemaIsCurrent()
    {
        await WriteCampusAsync("Password", includeSchemaVersion: true);

        var result = await DataMigration.MigrateAsync();

        Assert.True(result.IsSuccess);
        AssertEncryptedPassword(
            await File.ReadAllTextAsync(Path.Combine(AppPaths.DataDir, "campus.json")),
            _syntheticPassword);
        Assert.Empty(GetBackupDirectories());
    }

    [Fact]
    public async Task MigrationPreservesExistingDpapiCiphertextAndRemovesLegacyField()
    {
        var encrypted = Dpapi.Protect(_syntheticPassword);
        await WriteCampusAsync(
            "Password",
            includeSchemaVersion: true,
            existingPasswordEnc: encrypted);

        var result = await DataMigration.MigrateAsync();
        Assert.True(result.IsSuccess);
        var json = await File.ReadAllTextAsync(Path.Combine(AppPaths.DataDir, "campus.json"));
        AssertEncryptedPassword(json, _syntheticPassword, encrypted);
    }

    [Fact]
    public async Task MigrationReplacesDpapiCiphertextThatDoesNotMatchLegacyPassword()
    {
        var existing = Dpapi.Protect("different-synthetic-password");
        await WriteCampusAsync("Password", includeSchemaVersion: true, existingPasswordEnc: existing);

        var result = await DataMigration.MigrateAsync();

        Assert.True(result.IsSuccess);
        var json = await File.ReadAllTextAsync(Path.Combine(AppPaths.DataDir, "campus.json"));
        AssertEncryptedPassword(json, _syntheticPassword);
        Assert.DoesNotContain(existing, json, StringComparison.Ordinal);
    }

    [Fact]
    public async Task MigrationReplacesExistingValueThatIsNotValidDpapiCiphertext()
    {
        await WriteCampusAsync("Password", includeSchemaVersion: true, existingPasswordEnc: "not-dpapi");

        var result = await DataMigration.MigrateAsync();

        Assert.True(result.IsSuccess);
        AssertEncryptedPassword(
            await File.ReadAllTextAsync(Path.Combine(AppPaths.DataDir, "campus.json")),
            _syntheticPassword);
    }

    [Fact]
    public async Task MigrationRemovesAllCaseInsensitiveLegacyPasswordFields()
    {
        await WriteCampusWithLegacyValuesAsync(
            new Dictionary<string, string>
            {
                ["Password"] = _syntheticPassword,
                ["password"] = _syntheticPassword,
            },
            includeSchemaVersion: true);

        var result = await DataMigration.MigrateAsync();

        Assert.True(result.IsSuccess);
        AssertEncryptedPassword(
            await File.ReadAllTextAsync(Path.Combine(AppPaths.DataDir, "campus.json")),
            _syntheticPassword);
    }

    [Fact]
    public async Task MigrationRejectsConflictingCaseInsensitiveLegacyPasswordFields()
    {
        await WriteCampusWithLegacyValuesAsync(
            new Dictionary<string, string>
            {
                ["Password"] = _syntheticPassword,
                ["password"] = "different-synthetic-password",
            },
            includeSchemaVersion: true);

        var result = await DataMigration.MigrateAsync();

        Assert.False(result.IsSuccess);
        AssertLegacyPasswordStillPresent(
            await File.ReadAllTextAsync(Path.Combine(AppPaths.DataDir, "campus.json")));
    }

    [Fact]
    public async Task MigrationLeavesActiveDataUntouchedWhenBackupCopyFails()
    {
        await WriteCampusAsync("Password", includeSchemaVersion: false);
        var campusPath = Path.Combine(AppPaths.DataDir, "campus.json");
        var originalJson = await File.ReadAllTextAsync(campusPath);
        var blockedPath = Path.Combine(AppPaths.DataDir, "blocked.json");
        await File.WriteAllTextAsync(blockedPath, "synthetic-blocked-file");
        Result<int> result;
        await using (var lockStream = new FileStream(blockedPath, FileMode.Open, FileAccess.Read, FileShare.None))
        {
            result = await DataMigration.MigrateAsync();
        }

        Assert.False(result.IsSuccess);
        Assert.Equal(originalJson, await File.ReadAllTextAsync(campusPath));
        AssertLegacyPasswordStillPresent(originalJson);
        Assert.Empty(GetBackupDirectories());
    }

    [Fact]
    public async Task MigrationRestoresActiveDataWhenVersionWriteFails()
    {
        await WriteCampusAsync("Password", includeSchemaVersion: false);
        var versionPath = Path.Combine(AppPaths.DataDir, "schema.version");
        await File.WriteAllTextAsync(versionPath, "0");
        File.SetAttributes(versionPath, FileAttributes.ReadOnly);

        var result = await DataMigration.MigrateAsync();

        File.SetAttributes(versionPath, FileAttributes.Normal);
        Assert.False(result.IsSuccess);
        Assert.True(Directory.Exists(AppPaths.DataDir));
        Assert.Equal("0", (await File.ReadAllTextAsync(versionPath)).Trim());
        AssertEncryptedPassword(
            await File.ReadAllTextAsync(Path.Combine(AppPaths.DataDir, "campus.json")),
            _syntheticPassword);
        var backupCampusFile = Path.Combine(Assert.Single(GetBackupDirectories()), "campus.json");
        AssertEncryptedPassword(await File.ReadAllTextAsync(backupCampusFile), _syntheticPassword);
    }

    [Fact]
    public async Task MigrationSanitizesHistoricalBackups()
    {
        await WriteCampusAsync("Password", includeSchemaVersion: true);
        var historicalDirectory = Path.Combine(_testDirectory.FullName, "data.bak-20261201-000000");
        await WriteCampusFileAsync(
            historicalDirectory,
            new Dictionary<string, string> { ["Password"] = _syntheticPassword },
            includeSchemaVersion: false);

        var result = await DataMigration.MigrateAsync();

        Assert.True(result.IsSuccess);
        AssertEncryptedPassword(
            await File.ReadAllTextAsync(Path.Combine(historicalDirectory, "campus.json")),
            _syntheticPassword);
    }

    private async Task WriteCampusAsync(
        string legacyPasswordName,
        bool includeSchemaVersion,
        string? existingPasswordEnc = null)
    {
        await WriteCampusWithLegacyValuesAsync(
            new Dictionary<string, string> { [legacyPasswordName] = _syntheticPassword },
            includeSchemaVersion,
            existingPasswordEnc);
    }

    private async Task WriteCampusWithLegacyValuesAsync(
        IReadOnlyDictionary<string, string> legacyValues,
        bool includeSchemaVersion,
        string? existingPasswordEnc = null)
    {
        await WriteCampusFileAsync(AppPaths.DataDir, legacyValues, includeSchemaVersion, existingPasswordEnc);
    }

    private static async Task WriteCampusFileAsync(
        string directory,
        IReadOnlyDictionary<string, string> legacyValues,
        bool includeSchemaVersion,
        string? existingPasswordEnc = null)
    {
        Directory.CreateDirectory(directory);
        var values = new Dictionary<string, object?>
        {
            ["Username"] = "synthetic-user",
            ["Interface"] = "eth0",
            ["UserType"] = "unicom",
        };
        foreach (var legacyValue in legacyValues)
        {
            values[legacyValue.Key] = legacyValue.Value;
        }
        if (existingPasswordEnc is not null)
        {
            values["PasswordEnc"] = existingPasswordEnc;
        }

        await File.WriteAllTextAsync(
            Path.Combine(directory, "campus.json"),
            JsonSerializer.Serialize(values, new JsonSerializerOptions { WriteIndented = true }));
        if (includeSchemaVersion)
        {
            await File.WriteAllTextAsync(
                Path.Combine(directory, "schema.version"),
                DataMigration.CurrentVersion.ToString());
        }
    }

    private static DirectoryInfo CreateTestDirectory()
    {
        var repository = new DirectoryInfo(AppContext.BaseDirectory);
        while (repository.Parent is not null
            && !File.Exists(Path.Combine(repository.FullName, ".gitignore")))
        {
            repository = repository.Parent;
        }

        if (!File.Exists(Path.Combine(repository.FullName, ".gitignore")))
        {
            throw new InvalidOperationException("测试必须在主工作树中运行。");
        }

        var testRoot = Directory.CreateDirectory(
            Path.Combine(repository.FullName, "tmp", "campus-data-security-tests"));
        return Directory.CreateDirectory(Path.Combine(testRoot.FullName, Guid.NewGuid().ToString("N")));
    }

    private static void AssertEncryptedPassword(
        string json,
        string expectedPassword,
        string? expectedCiphertext = null)
    {
        using var document = JsonDocument.Parse(json);
        var propertyNames = document.RootElement.EnumerateObject().Select(property => property.Name).ToArray();
        Assert.False(
            propertyNames.Any(name => string.Equals(name, "Password", StringComparison.OrdinalIgnoreCase)),
            "旧 Password 字段仍存在。");
        var encryptedProperty = Assert.Single(
            propertyNames,
            name => string.Equals(name, "PasswordEnc", StringComparison.OrdinalIgnoreCase));
        var ciphertext = document.RootElement.GetProperty(encryptedProperty).GetString();
        Assert.False(string.IsNullOrWhiteSpace(ciphertext));
        if (expectedCiphertext is not null)
        {
            Assert.True(string.Equals(expectedCiphertext, ciphertext, StringComparison.Ordinal), "原有密文发生变化。");
        }
        Assert.True(string.Equals(expectedPassword, Dpapi.Unprotect(ciphertext!), StringComparison.Ordinal), "解密后的值与合成凭据不一致。");
        Assert.False(json.Contains(expectedPassword, StringComparison.Ordinal), "输出仍包含合成明文值。");
    }

    private static void AssertLegacyPasswordStillPresent(string json)
    {
        using var document = JsonDocument.Parse(json);
        var propertyNames = document.RootElement.EnumerateObject().Select(property => property.Name).ToArray();
        Assert.Contains(propertyNames, name => string.Equals(name, "Password", StringComparison.OrdinalIgnoreCase));
        Assert.DoesNotContain(propertyNames, name => string.Equals(name, "PasswordEnc", StringComparison.OrdinalIgnoreCase));
    }

    private string[] GetBackupDirectories() => _testDirectory.GetDirectories("data.bak-*")
        .Select(directory => directory.FullName)
        .ToArray();
}
