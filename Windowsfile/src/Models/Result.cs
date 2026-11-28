namespace NetPanel.Models;

/// <summary>服务层统一返回值，成功携带数据，失败携带三段式诊断信息。</summary>
public sealed class Result<T>
{
    private Result(bool isSuccess, T? value, string reason, string possibleCause, string solution)
    {
        IsSuccess = isSuccess;
        Value = value;
        Reason = reason;
        PossibleCause = possibleCause;
        Solution = solution;
    }

    public bool IsSuccess { get; }
    public T? Value { get; }
    public string Reason { get; }
    public string PossibleCause { get; }
    public string Solution { get; }
    public string DiagnosticText => string.IsNullOrEmpty(Reason)
        ? string.Empty
        : $"{Reason}\n{PossibleCause}\n{Solution}";

    public static Result<T> Success(T value) =>
        new(true, value, string.Empty, string.Empty, string.Empty);

    public static Result<T> Failure(string reason, string possibleCause, string solution) =>
        new(false, default, reason, possibleCause, solution);
}
