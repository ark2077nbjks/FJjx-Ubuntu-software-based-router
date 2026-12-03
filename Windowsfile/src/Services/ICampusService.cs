using NetPanel.Models;

namespace NetPanel.Services;

public sealed record CampusCredentials(string Username, string Password, string Interface, string UserType);

public interface ICampusService
{
    Task<Result<CampusCredentials>> ReadCredentialsAsync(CancellationToken cancellationToken);
    Task<Result<string>> LoginAsync(
        string username,
        string password,
        string networkInterface,
        string userType,
        CancellationToken cancellationToken);
    Task<Result<string>> LogoutAsync(string username, CancellationToken cancellationToken);
    Task<Result<string>> QueryStatusAsync(CancellationToken cancellationToken);
}
