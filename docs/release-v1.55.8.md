# Ubuntu Soft Router 1.55.8 · 客户端 + 脚本包 1.59.1（QQBot 全自动：一键接入、自动切号、名单管理）（2026-12-27）

在 `v1.55.7` 基础上把 QQBot 管理做成「任何人看得懂」的自动化：一个按状态变化的大按钮，安装、连接、换号、名单保存全自动；扫码是唯一人工动作；所有技术细节折叠到「高级详情」。后端拆出通用核心 + 框架驱动 + NapCat 协议层，后续新增框架只需新增清单与驱动文件，客户端无需改动。

## 下载

| 文件 | 说明 |
|---|---|
| `UbuntuSoftRouter-1.55.8-windows-x64.zip` | 客户端 1.55.8（白名单打包，不含本机配置）；解压后双击 `ubuntu_soft_router.exe`；13,525,938 B，sha256 `b61ee752772735bf746ef3aadd377d16f9307abd83abfd22475e836cdb789712` |
| `GrayRouter-1.59.1.zip` | 脚本包 1.59.1（已签名；`GrayRouter-1.59.1/SHA256SUMS`，Ed25519 k1；另托管在预发布 `scriptpack-v1.59.1`；6,660,746 B，sha256 `2711b895b797ab8f14d6729b09d7c76ec65bd16e3b5a64164908cb915b70afd2`） |
| `SHA256SUMS` | 客户端与脚本包 zip 的 SHA256 |

- 客户端 zip 不含本机配置（`config.json` / `known_hosts.json` / `window.json` / `speedtest_custom.json` 不含，首次运行生成）。
- 脚本包 1.59.1 已签名并支持脚本更新验签/防降级；升级前自动快照，可用系统页「回滚上一版」或 `grayrouter-ctl.sh script-rollback previous` 回到 1.59.0。

## 这一版有什么（1.55.7 → 1.55.8 / 1.59.1）

**QQBot 页（需脚本包 1.59.1+，旧脚本包会提示升级）**

- 一键自动化：未安装时显示「一键安装并启动」→ 自动拉镜像/安装/启动/补齐 OneBot 对接/绑定 QQ/写入 NapCat/重启并确认；已登录且已接入直接显示「已接入 QQ xxx · 正在工作」；NapCat 检测到新 QQ 登录时自动从旧 QQ 切换到新 QQ（只迁移受管条目 `grayrouter-astrbot`，保留 `nb2` 等原条目）。
- 扫码唯一人工动作：等待登录时主按钮「打开扫码登录页」直接打开带 token 的 NapCat 面板，无需复制 token；扫码登录后页面自动检测并完成接入，不用再点；失败/未就绪给通俗中文提示，可手动重试。等待扫码/未接入时每 3 秒检测一次，稳定连接后自动降频到 12 秒，避免持续打扰路由器与 NapCat。
- 自动接入失败后显示失败提示并进入 45 秒冷却，冷却后自动重试一次，也可随时手动点按钮，不会永久卡在「正在接入」；「断开 QQ 连接」会记住当前 QQ 的暂停状态（不会被自动接入立刻重连），手动点「一键接入」或扫到另一个 QQ 登录后自动流程恢复。
- 名单直接在客户端管理：「管理员 QQ 号 / 允许私聊的 QQ 号 / 允许的 QQ 群号」三栏，只填纯 QQ/群号（一行一个或逗号等分隔，4–15 位数字校验、去重）；保存后自动重启 AstrBot 一次并提示结果；空名单=不限制，管理员留空显示未设置。后端自动映射为 AstrBot 的 UMO 与 UID 列表（`<adapter_id>:FriendMessage:<QQ>` / 群号），并保留其他平台条目与未知白名单条目；页面不出现 UMO / OneBot / token 等术语。
- 通用与可维护：核心后端中立，框架差异收敛到 `astrbot_driver.py`（清单 `driver` 声明）；客户端名单表单和摘要只读通用 `access`/`sections` 契约，新增框架只需清单+驱动，客户端零改动。
- 高级详情折叠：适配器/端口/token 掩码、预检、NapCat 状态、日志/诊断/备份/恢复/断开/卸载、通用摘要、脱敏日志。主要区域保持简洁。
- 安全与回滚：改 AstrBot 配置先停容器→备份→原子写（保留 UTF-8 BOM 与权限）→启动并等 WebUI→失败恢复备份；无需改动时快速路径不重启；NapCat 逐文件备份、重启失败回滚并恢复服务；所有重启类动作客户端先确认。

**脚本包 1.59.1**

- 新增 `Ubuntuflie/lib/qqbot/astrbot_driver.py`（适配器自动创建/复用、名单映射、通用摘要 sections）；`manifests/astrbot.json` 增加 `driver` 并由 `catalog.py` 校验；`package-files.txt` 纳管驱动；`VERSION` 1.59.1；ctl 新增写命令 `qqbot-access-save`（base64url JSON 校验、服务端数字校验/上限/未知字段拒绝）。
- NapCat 新增登录态只读探测（WebUI API，2FA/不可达自动降级）、账号列表、新账号配置创建、受管条目迁移/回滚；旧版无 `account` 状态自动兼容。
- `onebot-connect` 自动补建/修正适配器（停用、loopback、空 token、非法端口；网关模式强制端口），预检重试后按当前登录 QQ/已绑定/唯一历史配置选账号迁移并重启验证。
- 测试：`tools/test-qqbot.sh` 增加驱动、名单、迁移/回滚、`nb2` 保留与 sections 不含密钥用例；`tools/test-ctl-validate.sh` 增加 `qqbot-access-save` 用例。

## 真机验收（192.168.60.1，2026-12-27）

- 脚本包已从 1.59.0 升级到 1.59.1（`script-update preview` → `apply --dry-run`，快照 `scripts-20261227_055306_pre-update-1798350786575188925.tar.gz`；修复后同版本覆盖更新快照 `scripts-20261227_061835_pre-update-1798352315805518952.tar.gz`）；`caps` 104 条，含 `qqbot-access-save`。
- `qqbot-status` 返回三栏名单契约（当前均为空=不限制）、通用 sections、NapCat 登录态（`isLogin=false / waiting_qrcode`，API 可用）。
- `qqbot-onebot-connect astrbot` 真机成功：自动创建并启用 `grayrouter-onebot` 适配器（`0.0.0.0:6199`，token=实例密钥），把 `grayrouter-astrbot` 条目写入现有 `onebot11_3033363202.json`（保留 `nb2` 原 url/debug 与未知字段，写前备份 `onebot11_3033363202.json.bak_qqbot_20261227-135432`），NapCat 重启恢复，预检可达（HTTP 400 属正常 WS 握手响应），AstrBot WebUI 200。回读确认 AstrBot `platforms=[grayrouter-onebot/aiocqhttp/enabled]`、NapCat `clients=[nb2, grayrouter-astrbot]`。
- `qqbot-access-save` 无变化路径真机返回 `changed=false`，不触发 AstrBot 重启（`lastOperation` 保持 onebot-connect）。
- `qqbot-onebot-disconnect` → 受管条目移除、`autoPausedFor=3033363202`；随后 `qqbot-onebot-connect` 重新接入成功（`adapterChanged=false` 走快速路径、`account=3033363202`、`autoPausedFor=""`、`connected=true`）。

## 验证

- `flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 92/92 通过；`flutter build windows --release` 成功。
- `tools/test-qqbot.sh` 通过；`tools/test-ctl-validate.sh` 200 passed / 8 failed（8 条为既有 Windows Git Bash 资源类旧用例，与本次无关；新增 QQBot 用例全 PASS）。
- 签名包 `GrayRouter-1.59.1.zip` 通过 `tools/sign_release.py verify` 与 `tools/prepare_router_candidate.py --validate`。
- 说明：本机 Flutter SDK 路径含全角括号会导致 impellerc 找不到 `flutter/runtime_effect.glsl`，本次测试/构建通过 ASCII 目录联接 `D:\flutter_ascii` 运行（产品与 CI 不受影响）。

## 发布记录（2026-12-27）

- GitHub Release：`v1.55.8`（全局 Latest，非 draft/非 prerelease），tag `v1.55.8` → 提交 `778b282`；发布说明即本文件；预发布 `scriptpack-v1.59.1` 托管同哈希签名脚本包。
- 流水线：Ubuntu Client Release run `52068585566` success（客户端打包发布全部步骤通过）；Ubuntu Client CI run `52068546808` success。
- 资产（API digest 与本地/预发布一致）：`UbuntuSoftRouter-1.55.8-windows-x64.zip` 13,525,938 B sha256 `b61ee752772735bf746ef3aadd377d16f9307abd83abfd22475e836cdb789712`、`GrayRouter-1.59.1.zip` 6,660,746 B sha256 `2711b895b797ab8f14d6729b09d7c76ec65bd16e3b5a64164908cb915b70afd2`、`SHA256SUMS` 196 B、`release-v1.55.8.md`（发布时快照 7,628 B）。
- 代码审查：`glm-5.3` 只读审查 diff 无高危；已修中 1–3（轮询降频：等待扫码/未接入 3 秒、稳定连接 12 秒；自动接入失败 45 秒冷却重试与失败文案；1.59.1 能力门槛）及低 1–4（回滚权限、NapCat 逐项回滚、清单描述展示、2FA 降级提示）；审查待验证项「AstrBot 空 `id_whitelist` 不限制」沿用前期源码核对结论（whitelist 为空提前返回）。
- 发布后状态：真机脚本包 1.59.1 已就位，NapCat 等待扫码，AstrBot WebUI 200；后续补丁/文档记录提交不改本 Release 资产。

## 已知限制与待主人

- NapCat 当前仍停在扫码等待（`isLogin=false`）：请打开 QQBot 页「打开扫码登录页」用手机 QQ 扫码登录；登录后页面会自动接入/切换 QQ，真实消息收发待扫码后确认。
- 名单当前为空（管理员未设置）：请在 QQBot 页填自己的管理员 QQ 号并保存（会自动重启 AstrBot 一次）。
- 模型服务商/API Key 等仍在 AstrBot 管理面板配置（QQBot 页「模型/高级设置」可打开）。
- 客户端 QQBot 页目视/点击验收待主人完成（本地 Windows release 构建成功；GUI 未自动弹出）。
