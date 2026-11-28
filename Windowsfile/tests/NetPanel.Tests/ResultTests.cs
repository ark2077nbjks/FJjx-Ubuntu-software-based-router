using NetPanel.Models;
using Xunit;

namespace NetPanel.Tests;

public sealed class ResultTests
{
    [Fact]
    public void FailureContainsThreeDiagnosticSections()
    {
        var result = Result<string>.Failure("读取失败", "权限不足", "请以管理员身份重试");

        Assert.False(result.IsSuccess);
        Assert.Equal("读取失败\n权限不足\n请以管理员身份重试", result.DiagnosticText);
        Assert.Null(result.Value);
    }

    [Fact]
    public void SuccessStoresValueWithoutDiagnostics()
    {
        var result = Result<int>.Success(42);

        Assert.True(result.IsSuccess);
        Assert.Equal(42, result.Value);
        Assert.Equal(string.Empty, result.DiagnosticText);
    }
}
