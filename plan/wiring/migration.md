# 数据版本迁移接线

## 入口

实现类为 `NetPanel.Services.DataMigration`，目标版本为 `DataMigration.CurrentVersion`（1）。应用启动时、创建或显示主窗口前调用一次：

```csharp
Task<Result<int>> MigrateAsync(CancellationToken cancellationToken = default)
```

该方法从 `AppPaths.DataDir` 读取 `schema.version`。主窗口接线方应检查返回的 `Result<int>`，失败时使用 `Reason`、`PossibleCause` 和 `Solution` 展示三段式提示，再决定是否继续启动。取消会抛出 `OperationCanceledException`。

## 备份与回滚

- 只有低于目标版本的数据需要迁移。迁移开始前，把整个 `data/` 递归复制到同级 `data.bak-<yyyyMMdd-HHmmss>`。已存在同名备份时停止迁移，不覆盖原备份。
- 当前版本直接成功返回，不创建重复备份。
- 版本 0 到 1 暂无数据结构变化。迁移仍写入 `data/schema.version`，写入失败时从完整备份恢复 `data/`。成功后保留备份供人工回退。
- 迁移失败时，方法先尝试将 `data/` 整体恢复到备份内容，再返回三段式失败。回滚本身失败时保留备份，并在失败提示中给出备份目录名。
- 迁移和备份中的文件复制响应取消令牌。收到取消时，方法先尝试恢复已完成的备份，然后继续抛出取消异常。
- 备份不跟随符号链接或其他重解析点，以避免把数据目录以外的文件带入备份。

## 四种版本状态

| 状态 | 行为 |
| --- | --- |
| 缺少 `schema.version` | 按版本 0 处理，备份后执行到目标版本并写入版本文件。 |
| 版本低于 1 | 先备份，再按版本步骤迁移并更新版本文件。 |
| 版本等于 1 | 返回成功，不重复备份或写入。 |
| 版本内容无效或高于 1 | 返回三段式失败，不执行迁移。 |

版本 0 到 1 只变更版本文件，没有新增业务字段。迁移期间不记录密码、密钥或迁移文件内容。


- 待复核：App.OnStartup 使用 startupLifetime.Token 在读取首次设置前运行 DataMigration.MigrateAsync；迁移返回失败时显示 Reason/PossibleCause/Solution 三段式并退出，不创建 FirstRunView 或 MainWindow。Debug build 0 errors；bash tools/precheck.sh 通过。未运行数据目录回滚演练。