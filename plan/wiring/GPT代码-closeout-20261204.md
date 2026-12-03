# GPT代码 收尾交接（2026-12-04）

## 当前状态

| 项目 | 文件已出 | 已接线 | 已 build | 已被代码审核测过 |
|---|---|---|---|---|
| S2/S3、B2 | 是 | 保留现有接线 | 是，Debug --no-restore 0 错误、32 警告 | 否，待独立复核 |
| B4 | 是，五个实现文件及同目录备份 | 否，DeviceViewModel 尚未接动作 | 否 | 只读审核未通过 |
| R1-b/R8 | 是，configbackup、夹具和文档修订及备份 | 否 | 否 | 第二轮复审无结论 |

## B4 恢复点

从 Windowsfile/src/Services/DeviceService.cs、IDeviceService.cs、RouterCtl.cs、Ubuntuflie/bin/grayrouter-ctl.sh、grayrouter-limit.sh 开始。先修代码审核的三项问题，再交审核：

1. 保持旧版 lease-set MAC IP name 调用兼容。
2. 保持既有 limit-set 的 IP 与速率参数兼容，同时保存并实际应用上下行值。
3. SetStaticIpAsync 写入租约后完成对应 lease-apply，再返回成功。

B4 当前未 build、未测试、未连接软路由或 SSH。

## R1-b/R8 恢复点

从 Ubuntuflie/bin/grayrouter-configbackup.sh 和 tools/test-ctl-validate.sh 的最新修订继续。先复验 MSYS 符号链接入口和临时根边界，再交独立审核。第二轮审核尚无结论，不能报告完成。已有的全量 limit-set valid IP 失败属于交叉范围，需协调后处理。

## 依赖

B8 等 B4 审核通过。M5 等 R1-b/R8 与 B4 审核通过。M6/M7 仍未开始。暂停期间不得启动新任务或清理备份。

## 本轮限制

本轮未运行测试、脚本验证或 build，未连接软路由/SSH，未提交或推送。
