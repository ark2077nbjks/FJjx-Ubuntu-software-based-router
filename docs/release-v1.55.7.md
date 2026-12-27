# Ubuntu Soft Router 1.55.7 · 客户端 + 脚本包 1.59.0（QQBot 管理：AstrBot + NapCat 接线）（2026-12-27）

在 `v1.55.6` 基础上新增第 9 页「QQBot」：复用成熟开源 AstrBot 容器（浏览器 WebUI 管理）与现有 NapCat，客户端提供轻量控制面（安装/启停/备份恢复/OneBot 接线/只读诊断/WebUI 入口），不自研 bot 引擎。其余页面保持原有功能。

## 下载

| 文件 | 说明 |
|---|---|
| `UbuntuSoftRouter-1.55.7-windows-x64.zip` | 客户端 1.55.7（白名单打包，不含本机配置）；解压后双击 `ubuntu_soft_router.exe`（哈希见 Release `SHA256SUMS`） |
| `GrayRouter-1.59.0.zip` | 脚本包 1.59.0（已签名；`GrayRouter-1.59.0/SHA256SUMS`，Ed25519 k1；另托管在预发布 `scriptpack-v1.59.0`；6650767 B，sha256 `5da15076f19fd0e454f0baacb6fb4ad4c396d201fafecf2f8d0115fd1d27756a`） |
| `SHA256SUMS` | 客户端与脚本包 zip 的 SHA256 |

- 脚本包 1.59.0 支持「系统 → 脚本更新」验签与防降级。**从 ≤1.58.0 升级需执行两遍脚本更新**（第一遍替换 scriptpack 自身，第二遍才铺 `lib/qqbot/manifests/*.json` 并修正目录为 755）；1.59.0 起一次即可。升级前会自动生成快照（`script-rollback previous` 可回滚）。
- 客户端 zip 不含本机配置（`config.json` / `known_hosts.json` / `window.json` / `speedtest_custom.json` 不含，首次运行生成）。

## 这一版有什么（1.55.6 → 1.55.7 / 脚本包 1.58.0 → 1.59.0）

**QQBot 页（需脚本包 1.59.0+）**

- 顶部鱼缸式概览：AstrBot 实例健康（WebUI 200=ok，启动中/异常/已停止/未安装）与 NapCat 容器/QQ 登录提示；配置摘要（服务商、平台适配器、白名单计数，不暴露 Key）。
- 安装两段式：SSH 直连 `/opt/grayrouter/bin/grayrouter-qqbot.sh pull-image astrbot v4.30.5`（主源超时 240s → 备用镜像 360s，本地镜像已存在则跳过）→ ctl `qqbot-install`（base64url JSON：实例名/端口/镜像 tag/内存/网络模式；预检端口、磁盘 ≥3 GiB；Compose `up -d --pull never --no-build` 快速返回）→ 页面轮询到 WebUI 就绪（60s 引导）。
- 运行控制：启动/停止/重启（确认后经 ctl）；备份（短停 AstrBot → 打包数据+compose+NapCat 受管配置，保留最近 5 份，自动恢复运行）、恢复（先自动备份当前，失败自动回滚；NapCat 配置恢复后重启一次）；卸载（保留数据；CLI 另支持 purge）。
- OneBot 接线：客户端给出主机 `0.0.0.0`、端口 `6199`、路径 `/ws` 与随机 token（页面掩码可复制，保存在 root 0600 `secrets.json`）；点「连接 OneBot」先经 NapCat 容器内 `curl` 预检 AstrBot:6199/ws，通过后把受管条目 `grayrouter-astrbot` 写入 NapCat 的 `onebot11_<QQ>.json`（保留原 `nb2` 等条目与未知字段，写前备份、原子写），重启 NapCat 一次使配置生效；重启失败恢复备份并报错；预检失败不改配置并返回可读指引。「断开」移除受管条目并重启一次。
- 浏览器 WebUI 入口：`http://<路由器>:6185/`（AstrBot 初始用户名 `astrbot`，初始密码在首次启动日志打印，页面提供复制/打开；首次登录后请改密）。API Key、模型服务商、聊天权限、插件等在 AstrBot WebUI 配置；NapCat WebUI 6099 扫码/登录与协议配置在 NapCat 页面完成（token 可复制）。
- 泛化：后端注册表（内置清单 + 覆盖目录）与声明式 manifest（image/webui/onebot/health/resources/settings schema）；本版内置 AstrBot，后续新增后端只需放清单（P1 页面按清单渲染；非 AstrBot 后端的摘要/OneBot 接线能力按 manifest 声明）。

**脚本包 1.59.0**

- 新增 `lib/qqbot/`（util/store/catalog/napcat/backends/cli + manifests/astrbot.json）与 `bin/grayrouter-qqbot.sh`；ctl 新增 13 条 qqbot 命令（6 只读 + 7 写：install/control/backup/restore/onebot-connect/onebot-disconnect/remove）；`package-files.txt` 纳管；`VERSION` 1.59.0；`release-ubuntu.yml` → `scriptpack-v1.59.0`。
- 安全/事务：所有写操作事务化（备份→原子应用→健康检查/重启→失败回滚）；NapCat 只维护受管条目；备份/恢复失败自动回滚；状态/密钥文件 0600、备份目录 0700、数据目录 755；错误码统一 `E_BAD_ARG / E_NOT_FOUND / E_STATE / E_NAPCAT / E_IMAGE / E_INSTALL / E_PORT / E_DISK / E_ONEBOT_*` 等 JSON 信封。
- 修复/兼容：`lib/qqbot/manifests/*.json` 可随脚本包部署；快照/回滚/恢复覆盖嵌套 `lib/qqbot`；更新时目录权限修正为 755；`install.sh` 全新安装复制 `lib/qqbot`；`sign_release.py` 支持纯标准库 Ed25519 签名回退；兼容 AstrBot 4.30.x `cmd_config.json` UTF-8 BOM。

**客户端**

- 新导航：Docker 之后新增 QQBot（索引 7，连接改为 8，共 9 页）；`USR_START_PAGE=0..8`；`CtlClient` 只读白名单新增 6 条 qqbot 只读命令（写命令不自动重试）；QQBot 页轮询仅在页面挂载时运行。
- 旧脚本包：缺 `qqbot-catalog` 时提示升至 1.59.0+ 并可「重新检查」；未连接时显示未连接引导，不发起 ctl。

## 已知限制与验收状态

- 本版把「AstrBot WebUI 内配置」保留在浏览器（P2 再评估内嵌 WebView2）；客户端只做轻量控制面与摘要。
- OneBot 接线要求先在 AstrBot 面板创建并启用 OneBot v11 适配器（`0.0.0.0:6199/ws`，token 用 QQBot 页显示值）；AstrBot 首次启动为初始密码 + onboarding，需主人登录改密并创建适配器；NapCat 当前日志提示 QQ 待扫码，扫码登录后才能收发消息。
- 真机状态（2026-12-27）：脚本包 1.59.0 已升级并签名；镜像拉取成功、AstrBot 容器运行且 WebUI 200、配置摘要可读；`onebot-connect` 预检失败路径已实测（`E_ONEBOT_UNREACHABLE` 不改配置），真实连接/收发消息待主人完成上述 AstrBot/NapCat 登录后点验；客户端 QQBot 页目视/点击验收待主人完成。
- 回滚：脚本包可在系统页「回滚上一版」或 `grayrouter-ctl.sh script-rollback previous` 回到 1.58.0（会自动快照）；AstrBot 实例卸载默认保留数据，重装可复用。

## 验证

- 已自动验证：`flutter test` 90/90；`flutter analyze lib test` 0 issues（`qqbot_page.dart`/`qqbot_test.dart` 保留 `flutter/material.dart` 并加 `ignore_for_file: deprecated_member_use` 注释）；`flutter build windows --release` 成功；`tools/test-qqbot.sh` 通过；`tools/test-ctl-validate.sh` 193 passed / 8 failed（8 条既有 Windows Git Bash 资源类旧用例；QQBot 32 条全 PASS）；`tools/test_version_format.py` 8/8；`python tools/check_versions.py --line ubuntu --tag v1.55.7` 通过；`GrayRouter-1.59.0.zip` 验签与候选包校验通过。
- 真机（192.168.60.1）：脚本包 1.59.0（caps 103，含 13 条 qqbot）；镜像 `soulter/astrbot:v4.30.5` 2.91 GB 拉取成功；AstrBot 容器 `grayrouter-qqbot-astrbot` 运行，`0.0.0.0:6185` HTTP 200；`qqbot-status`/`qqbot-catalog`/ctl 日志可读；`qqbot-backend-backup` / `qqbot-backend-restore` 真机实测通过（`astrbot-20261227-120953.tar.gz` 21,122 B，恢复后 WebUI 仍 HTTP 200）；`onebot-connect` 未创建适配器时按预期报预检失败且未改 NapCat 配置。
- 发布记录（2026-12-27）：项目仓 main `b053e26`、tag `v1.55.7`（Release 流水线 run `52054312985` success，Ubuntu Client CI run `52054306666` success）；Release `v1.55.7` 已发布并成为 Latest，资产 `UbuntuSoftRouter-1.55.7-windows-x64.zip` 13,494,670 B sha256 `0e0642c1179e4d71218eea248614dac471a78f0b8004c7fa9db3da6938b76bba`、`GrayRouter-1.59.0.zip` 6,650,767 B sha256 `5da15076f19fd0e454f0baacb6fb4ad4c396d201fafecf2f8d0115fd1d27756a`、`SHA256SUMS`、`release-v1.55.7.md`；预发布 `scriptpack-v1.59.0` 同脚本包哈希。
