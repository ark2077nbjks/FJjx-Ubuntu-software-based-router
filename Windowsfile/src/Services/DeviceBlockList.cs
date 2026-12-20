using System.Text.Json;

namespace NetPanel.Services;

internal static class DeviceBlockList
{
    // dev-list 包含所有被拉黑的 MAC（含离线设备）。先验证整份响应，避免半更新。
    internal static bool TryApply(string json, IReadOnlyList<LanDevice> rows)
    {
        var blocked = new HashSet<string>();
        try
        {
            using var document = JsonDocument.Parse(json);
            var root = document.RootElement;
            if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("devices", out var devices)
                || devices.ValueKind != JsonValueKind.Array) return false;

            foreach (var device in devices.EnumerateArray())
            {
                if (device.ValueKind != JsonValueKind.Object || !device.TryGetProperty("mac", out var address)
                    || address.ValueKind != JsonValueKind.String
                    || !DeviceAddressRules.TryNormalizeMac(address.GetString(), out var mac)
                    || !device.TryGetProperty("blocked", out var flag)
                    || flag.ValueKind is not (JsonValueKind.True or JsonValueKind.False)) return false;
                if (flag.GetBoolean()) blocked.Add(mac);
            }
        }
        catch (JsonException) { return false; }

        foreach (var row in rows)
            row.Blocked = DeviceAddressRules.TryNormalizeMac(row.Mac, out var mac) && blocked.Contains(mac);
        return true;
    }
}
