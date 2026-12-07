using NetPanel.Models;
using NetPanel.Services;
using NetPanel.ViewModels;
using Xunit;

namespace NetPanel.Tests;

public sealed class B8ServiceCallpointTests
{
    [Fact]
    public async Task OverviewRefreshReadsRecentEvents()
    {
        var item = new RouterEvent(
            new DateTime(2026, 12, 6, 12, 0, 0),
            RouterEventSeverity.Info,
            RouterEventSource.Device,
            "设备上线",
            "设备上线记录",
            "device");
        var eventService = new StubEventStreamService(item);
        var viewModel = new OverviewViewModel(
            new StubOverviewService(new Snapshot()),
            eventStreamService: eventService);

        await viewModel.RefreshAsync();

        Assert.Equal(1, eventService.Calls);
        Assert.Contains(item, viewModel.RecentEvents);
    }

    [Fact]
    public async Task DeviceRefreshResolvesIdentityStateAndCommandIndex()
    {
        var device = new LanDevice
        {
            Ip = "192.0.2.10",
            Mac = "02:00:5E:10:00:01",
            Name = "测试设备",
            Conn = "有线",
            Source = "软路由",
            State = "在线",
        };
        var stateService = new StubDeviceStateService();
        var identityService = new StubDeviceIdentityService();
        var commandIndexService = new StubCommandIndexService();
        var viewModel = new DeviceViewModel(
            new StubDeviceService(device),
            () => new RemoteConfig(),
            deviceStateService: stateService,
            deviceIdentityService: identityService,
            commandIndexService: commandIndexService);

        await viewModel.RefreshAsync();

        Assert.Equal("示例厂商", device.Vendor);
        Assert.Equal("电脑", device.TypeLabel);
        Assert.Equal(DerivedDeviceState.Online, Assert.Single(viewModel.DeviceStates).State);
        Assert.Equal(1, stateService.Calls);
        Assert.Equal(1, identityService.Calls);
        Assert.Equal(1, commandIndexService.Calls);
        Assert.Equal(device.Mac, Assert.Single(commandIndexService.Devices).Mac);
        Assert.NotEmpty(viewModel.CommandIndexItems);
    }

    [Fact]
    public async Task DeviceTimelineRefreshUsesTimelineService()
    {
        var item = new DeviceTimelineEvent(
            new DateTime(2026, 12, 6, 12, 0, 0),
            "02:00:5E:10:00:01",
            DeviceTimelineType.Join,
            null,
            null,
            null,
            DeviceTimelineActor.Auto);
        var service = new StubDeviceTimelineService(item);
        var viewModel = new DeviceViewModel(
            new StubDeviceService(),
            () => new RemoteConfig(),
            deviceTimelineService: service);

        await viewModel.LoadTimelineAsync(item.Mac);

        Assert.Equal(item.Mac, service.LastMac);
        Assert.Equal(item, Assert.Single(viewModel.TimelineEvents));
    }

    [Fact]
    public async Task TrafficRefreshUsesHourlyTrafficService()
    {
        var service = new StubTrafficHourService(new HourlyTrafficPoint(4, 80, 20, false, 60));
#if DEBUG
        var viewModel = new TrafficViewModel(default, useDesignTimeData: true, trafficHourService: service);
#else
        var viewModel = new TrafficViewModel(trafficHourService: service);
#endif

        await viewModel.RefreshAsync();

        Assert.Equal(1, service.Calls);
        Assert.True(viewModel.HourlyBars[4].HasDown);
        Assert.True(viewModel.HourlyBars[4].HasUp);
    }

    [Fact]
    public async Task SystemLoadReadsAuthenticationAndWatchdogStatus()
    {
        var expected = new AuthWatchdogStatus(
            new CampusRecentStatus(null, null, null),
            new WatchdogRecentStatus(true, true, null, null));
        var service = new StubAuthWatchdogStatusService(expected);
        var viewModel = new SystemViewModel(authWatchdogStatusService: service);

        await viewModel.LoadAsync();

        Assert.Equal(1, service.Calls);
        Assert.Same(expected, viewModel.AuthWatchdogStatus);
    }

    [Fact]
    public async Task EventStreamServiceReturnsLogFailureWithoutReadingEvents()
    {
        var service = new EventStreamService(new StubLogService(
            Result<LogReadResult>.Failure("读取失败", "日志不可用", "检查日志目录")));

        var result = await service.ReadAsync(null, CancellationToken.None);

        Assert.False(result.IsSuccess);
        Assert.Equal("读取失败", result.Reason);
    }

    [Fact]
    public async Task DeviceTimelineServiceRejectsAnEmptyMac()
    {
        var result = await new DeviceTimelineService().ReadAsync(" ", null, CancellationToken.None);

        Assert.False(result.IsSuccess);
        Assert.Contains("MAC", result.PossibleCause);
    }

    [Fact]
    public async Task DeviceStateServiceAppliesStatePriorityAndSilentThreshold()
    {
        var inputs = new[]
        {
            new DeviceStateInput("self", true, true, true, null),
            new DeviceStateInput("blocked", true, true, false, null),
            new DeviceStateInput("offline", false, false, false, null),
            new DeviceStateInput("silent", true, false, false, DateTime.Now.AddMinutes(-4)),
            new DeviceStateInput("online", true, false, false, DateTime.Now.AddSeconds(-10)),
        };

        var result = await new DeviceStateService().DeriveAsync(inputs, CancellationToken.None);

        Assert.True(result.IsSuccess);
        Assert.Equal(
            new[]
            {
                DerivedDeviceState.Self,
                DerivedDeviceState.Blocked,
                DerivedDeviceState.Offline,
                DerivedDeviceState.Silent,
                DerivedDeviceState.Online,
            },
            result.Value!.Select(item => item.State));
    }

    [Fact]
    public async Task DeviceIdentityServiceKeepsManualType()
    {
        var result = await new DeviceIdentityService().ResolveAsync(
            "02:00:5E:10:00:01",
            "测试设备",
            "有线",
            "192.0.2.10",
            "手动类型",
            CancellationToken.None);

        Assert.True(result.IsSuccess);
        Assert.Equal("手动类型", result.Value!.Type);
        Assert.Equal(DeviceTypeSource.Manual, result.Value.TypeSource);
    }

    [Fact]
    public async Task AuthWatchdogServiceReturnsLogFailureBeforeRemoteCollection()
    {
        var service = new AuthWatchdogStatusService(new StubLogService(
            Result<LogReadResult>.Failure("日志失败", "日志不可用", "检查日志目录")));

        var result = await service.ReadAsync(CancellationToken.None);

        Assert.False(result.IsSuccess);
        Assert.Equal("日志失败", result.Reason);
    }

    [Fact]
    public async Task TrafficHourServiceReturnsOnePointForEachHour()
    {
        var result = await new TrafficHourService().ReadTodayAsync(CancellationToken.None);

        Assert.True(result.IsSuccess);
        Assert.Equal(Enumerable.Range(0, 24), result.Value!.Select(point => point.HourIndex));
    }

    [Fact]
    public async Task CommandIndexServiceFiltersDevicesWithoutMac()
    {
        var result = await new CommandIndexService().ReadAsync(
            new[]
            {
                new CommandDevice("02:00:5E:10:00:01", "测试设备", "192.0.2.10"),
                new CommandDevice("", "无 MAC 设备", null),
            },
            CancellationToken.None);

        Assert.True(result.IsSuccess);
        var devices = result.Value!.Where(item => item.Kind == CommandIndexKind.Device).ToArray();
        Assert.Single(devices);
        Assert.Equal("测试设备", devices[0].Label);
        Assert.Equal("02:00:5E:10:00:01", devices[0].Target);
    }

    private sealed class StubOverviewService : IOverviewService
    {
        private readonly Snapshot _snapshot;

        public StubOverviewService(Snapshot snapshot) => _snapshot = snapshot;

        public Task<Result<Snapshot>> CollectAsync(CancellationToken cancellationToken)
            => Task.FromResult(Result<Snapshot>.Success(_snapshot));
    }

    private sealed class StubEventStreamService : IEventStreamService
    {
        private readonly RouterEvent _item;

        public StubEventStreamService(RouterEvent item) => _item = item;

        public int Calls { get; private set; }

        public Task<Result<IReadOnlyList<RouterEvent>>> ReadAsync(
            DateTime? lastSeen,
            CancellationToken cancellationToken)
        {
            Calls++;
            return Task.FromResult(Result<IReadOnlyList<RouterEvent>>.Success(new[] { _item }));
        }
    }

    private sealed class StubDeviceService : IDeviceService
    {
        private readonly IReadOnlyList<LanDevice> _devices;

        public StubDeviceService(params LanDevice[] devices) => _devices = devices;

        public Task<Result<DeviceScanResult>> ScanAsync(
            string cidrText,
            RemoteConfig remoteConfig,
            bool deep,
            Action<string>? progress,
            CancellationToken cancellationToken)
        {
            cancellationToken.ThrowIfCancellationRequested();
            return Task.FromResult(Result<DeviceScanResult>.Success(new DeviceScanResult
            {
                Devices = _devices,
            }));
        }

        public Task<Result<IReadOnlyDictionary<string, string>>> LoadPinsAsync(
            RemoteConfig remoteConfig,
            CancellationToken cancellationToken)
            => Task.FromResult(Result<IReadOnlyDictionary<string, string>>.Success(
                new Dictionary<string, string>()));
    }

    private sealed class StubDeviceStateService : IDeviceStateService
    {
        public int Calls { get; private set; }

        public Task<Result<IReadOnlyList<DerivedDeviceStatus>>> DeriveAsync(
            IReadOnlyList<DeviceStateInput> devices,
            CancellationToken cancellationToken)
        {
            Calls++;
            var statuses = devices.Select(device => new DerivedDeviceStatus(
                device.Mac,
                device.IsOnline ? DerivedDeviceState.Online : DerivedDeviceState.Offline,
                null)).ToArray();
            return Task.FromResult(Result<IReadOnlyList<DerivedDeviceStatus>>.Success(statuses));
        }
    }

    private sealed class StubDeviceIdentityService : IDeviceIdentityService
    {
        public int Calls { get; private set; }

        public Task<Result<DeviceIdentity>> ResolveAsync(
            string mac,
            string name,
            string connection,
            string ip,
            string? manualType,
            CancellationToken cancellationToken)
        {
            Calls++;
            return Task.FromResult(Result<DeviceIdentity>.Success(
                new DeviceIdentity("示例厂商", "电脑", DeviceTypeSource.Name)));
        }
    }

    private sealed class StubDeviceTimelineService : IDeviceTimelineService
    {
        private readonly DeviceTimelineEvent _item;

        public StubDeviceTimelineService(DeviceTimelineEvent item) => _item = item;

        public string? LastMac { get; private set; }

        public Task<Result<IReadOnlyList<DeviceTimelineEvent>>> ReadAsync(
            string mac,
            DateTime? since,
            CancellationToken cancellationToken)
        {
            LastMac = mac;
            return Task.FromResult(Result<IReadOnlyList<DeviceTimelineEvent>>.Success(new[] { _item }));
        }
    }

    private sealed class StubCommandIndexService : ICommandIndexService
    {
        public int Calls { get; private set; }
        public IReadOnlyList<CommandDevice> Devices { get; private set; } = Array.Empty<CommandDevice>();

        public Task<Result<IReadOnlyList<CommandIndexItem>>> ReadAsync(
            IReadOnlyList<CommandDevice> cachedDevices,
            CancellationToken cancellationToken)
        {
            Calls++;
            Devices = cachedDevices;
            IReadOnlyList<CommandIndexItem> items = new[]
            {
                new CommandIndexItem(CommandIndexKind.Page, "总览", "网络状态", "总览"),
            };
            return Task.FromResult(Result<IReadOnlyList<CommandIndexItem>>.Success(items));
        }
    }

    private sealed class StubTrafficHourService : ITrafficHourService
    {
        private readonly HourlyTrafficPoint _point;

        public StubTrafficHourService(HourlyTrafficPoint point) => _point = point;

        public int Calls { get; private set; }

        public Task<Result<IReadOnlyList<HourlyTrafficPoint>>> ReadTodayAsync(CancellationToken cancellationToken)
        {
            Calls++;
            return Task.FromResult(Result<IReadOnlyList<HourlyTrafficPoint>>.Success(new[] { _point }));
        }
    }

    private sealed class StubAuthWatchdogStatusService : IAuthWatchdogStatusService
    {
        private readonly AuthWatchdogStatus _status;

        public StubAuthWatchdogStatusService(AuthWatchdogStatus status) => _status = status;

        public int Calls { get; private set; }

        public Task<Result<AuthWatchdogStatus>> ReadAsync(CancellationToken cancellationToken)
        {
            Calls++;
            return Task.FromResult(Result<AuthWatchdogStatus>.Success(_status));
        }
    }

    private sealed class StubLogService : ILogService
    {
        private readonly Result<LogReadResult> _result;

        public StubLogService(Result<LogReadResult> result) => _result = result;

        public Task<Result<LogReadResult>> ReadAsync(CancellationToken cancellationToken)
            => Task.FromResult(_result);

        public Task<Result<string>> ArchiveAsync(CancellationToken cancellationToken)
            => throw new NotSupportedException();

        public Task<Result<int>> DeleteAllAsync(CancellationToken cancellationToken)
            => throw new NotSupportedException();

        public Task<string> BuildExportTextAsync(CancellationToken cancellationToken)
            => throw new NotSupportedException();
    }
}
