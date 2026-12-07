# 分流页 Kind 接线补丁

目标文件由前端设计师子代理并行维护。本轮未修改 `MainWindow` / `Views`。请把以下小补丁应用到 `Windowsfile/src/Views/Shell/MainWindow.Routing.cs`，合并前保留同时出现的其他改动。

## 1. `GetAllNics`（原 562–592 行）

在 `var list = new List<RouteNicRow>();` 后增加网卡类型字典：

```csharp
var adapterKinds = StatusGather.GetAdapterInventoryAsync().GetAwaiter().GetResult().Adapters
    .ToDictionary(adapter => adapter.Name, adapter => adapter.Kind, StringComparer.OrdinalIgnoreCase);
```

删除原来的运行状态、环回和无 IPv4 跳过行：

```csharp
if (ni.OperationalStatus != System.Net.NetworkInformation.OperationalStatus.Up) continue;
if (ni.NetworkInterfaceType == System.Net.NetworkInformation.NetworkInterfaceType.Loopback) continue;
if (v4 == null) continue;
```

替换原 `list.Add(new RouteNicRow { ... });` 对象初始化器中的 IP 和前缀赋值：

```csharp
Ip = v4?.Address.ToString() ?? "",
Prefix = v4 is null ? "" : CalcPrefix(v4.Address, v4.IPv4Mask),
```

在对象初始化器中追加类型：

```csharp
Kind = adapterKinds.TryGetValue(ni.Name, out var kind) ? kind :
    AdapterKindRules.Classify(null, (int)ni.NetworkInterfaceType, ni.Name, ni.Description),
```

## 2. `RefreshRoutesAsync`（原 812–851 行）

在构造路由列表之前异步读取同一数据源：

```csharp
var inventory = await StatusGather.GetAdapterInventoryAsync();
var adapterKinds = inventory.Adapters.ToDictionary(
    adapter => adapter.Name, adapter => adapter.Kind, StringComparer.OrdinalIgnoreCase);
```

删除原运行状态、环回、无 IPv4、APIPA 和 Wi-Fi Direct 名称过滤：

```csharp
if (ni.NetworkInterfaceType == System.Net.NetworkInformation.NetworkInterfaceType.Loopback) continue;
if (v4 == null) continue;
if (ipStr.StartsWith("169.254.")) continue;
if (ni.Name.Contains("本地连接*")) continue;
```

将 IP 和前缀赋值改为允许缺少 IPv4 的形式，并在对象中追加 Kind：

```csharp
var ipStr = v4?.Address.ToString() ?? "";
Ip = ipStr,
Prefix = v4 is null ? "" : CalcPrefix(v4.Address, v4.IPv4Mask),
Kind = adapterKinds.TryGetValue(ni.Name, out var kind) ? kind :
    AdapterKindRules.Classify(null, (int)ni.NetworkInterfaceType, ni.Name, ni.Description),
```

保留每个接口当前的状态、IPv4 网关、跃点、接口索引和 GUID 字段。

## 3. 列表显示（原 910 行）

原内容：

```csharp
Add(0, n.Name, null, FontWeights.SemiBold);
```

改为：

```csharp
Add(0, string.IsNullOrEmpty(n.Kind) ? n.Name : $"{n.Name} · {n.Kind}", null, FontWeights.SemiBold);
```

`StatusGather.GetAdapterInventoryAsync` 的结果以 `Get-NetAdapter -IncludeHidden` 为完整列表，`Get-NetAdapter -IncludeHidden -Physical` 为物理判据。PowerShell 失败时由服务使用名称与描述标记分类。扫描页只使用可用默认路由、在线状态及私有 IPv4 的物理接口。分流表保留环回在内的所有 `NetworkInterface` 项，不套用扫描筛选。

网卡页的 `LocalAdapterService.CollectAsync` 现在接收完整 inventory 并映射 `LocalAdapterInfo.Kind`。前端需要在网卡名旁显示该字段、按物理/虚拟/隧道分组或排序，并将旧空态“未发现本机物理网卡”和“刷新后查看本机物理网卡”改成泛指网卡的文案。虚拟与隧道项通过 `LocalAdapterInfo.CanEnable/CanDisable` 保持只读，不要增加启停能力。

本说明不改 `MainWindow.Routing.cs` 的其它用户编辑，也不涉及页面布局重排。
