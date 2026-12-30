# Ubuntu Soft Router 客户端 + GrayRouter 脚本包 · 变更日志

> 本文件只记录 Ubuntu 线（`UbuntuClient/` 客户端 + `Ubuntuflie/` 脚本包）；2026-12-23 从根 `CHANGELOG.md` 原样搬出（原第 235–362 行）。
> 版本源：客户端 `UbuntuClient/pubspec.yaml` + `lib/core/app_version.dart`；脚本包 `Ubuntuflie/VERSION`。发布前跑 `python tools/check_versions.py --line ubuntu`。
> OpenWrt 线（`openwrt-lite/`）见 [`openwrt-lite/CHANGELOG.md`](../openwrt-lite/CHANGELOG.md)。

## 未发布

### Docker 页隐藏轮询门控与 README 小修（2026-12-30，纯客户端 + 文档、0 后端改动）

- Docker 页 15 秒轮询在窗口最小化/隐藏（`AppState.windowHidden`）时跳过，恢复可见后下一拍继续刷新；连接/忙碌/加载/拉取/旧脚本包等既有判定不变。
- 文档：根 `README.md` 的 `Windowsfile/` 目录链接改为指向 GitHub main 的绝对地址（sparse 工作树也可点）；`UbuntuClient/README.md` 系统页说明中的「客户端 v1.55.6」改为当前客户端版本号（信息卡随构建显示 `kAppVersion`）。
- 验证：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 94/94 通过（新增 1 条窗口隐藏/恢复轮询用例）。

## Ubuntu Soft Router 客户端 1.55.10 + GrayRouter 脚本包 1.59.2 · 2026-12-29

> 全站多主题 UI 视觉统一 + 移除客户端 QQBot 管理页（9→8 页）并清 QQBot 孤儿代码/依赖 + 新增 `docs/qqbot-manual.md` 供 AI/网页管理；客户端 1.55.10+1，脚本包 1.59.2 无改动沿用。已发布（2026-12-29）：GitHub Release `v1.55.10`（tag `v1.55.10`，流水线与资产哈希见 `docs/release-v1.55.10.md`）。

### 移除客户端 QQBot 管理页 + QQBot AI/网页管理手册（2026-12-29，纯客户端、0 后端改动）

- 页面与导航：客户端 9→8 页，删除 QQBot 导航项与页面（`kNavItems` 8 项：测速 5、Docker 6、连接默认 7）；`USR_START_PAGE` 范围改为 0..7；顶栏刷新/时间分支不再引用 QQBot 页。
- 孤儿清理：删除 `lib/ui/pages/qqbot_page.dart`、`lib/core/qqbot.dart`、`lib/core/poll_gate.dart`、`lib/core/url_opener.dart`、`test/qqbot_test.dart`、`test/poll_gate_test.dart`；移除仅 QQBot 页使用的 `GrStatusHero`/`GrSectionCard`；移除 `qr_flutter` 直接依赖与锁文件中 `qr`/`qr_flutter`；`ctl_client.dart` 只读白名单去掉 6 条 `qqbot-*`。
- 文档：新增 `docs/qqbot-manual.md`（AI ctl 队列 Python 模板、14 条命令与错误码、副作用、AstrBot 6185 / NapCat 6099 网页操作、忘记密码兜底）；同步根 `README.md`、`UbuntuClient/README.md`、`docs/README.md` 的 8 页口径与手册链接。
- 验证：`flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 93/93（原有 107 条减去 QQBot 专属 10 条与 `poll_gate` 4 条）；Windows release 构建成功；8 页 × 1280×720 × 深/浅 16 张截图 + OCR（AI Profile `plans/screenshots/remove-qqbot/`）；真机只读核验 ctl `qqbot-status astrbot`、AstrBot 6185、NapCat `/webui/`（不重启容器）。
- 边界与发布：后端 `Ubuntuflie/` 零改动，QQBot 容器、扫码登录状态、名单、备份、AstrBot 面板均未动；本项随 1.55.10 发布。

### 全站多主题 UI 视觉统一（2026-12-28，纯客户端、0 新依赖、0 后端改动）

- 外观：新增 6 套内置主题（深海蓝 / 松石青 / 苔原绿 / 琥珀 / 绯霞 / 暮山紫）× 深色 / 浅色 / 跟随系统；标题栏调色盘打开「外观」面板实时预览并写入 `config.json`（`themePreset` + `themeMode`，缺省/非法值回落深海蓝/深色）；窗口标题栏亮度随解析主题同步。
- 令牌与页面：新增 `lib/core/appearance.dart`、`lib/ui/theme_presets.dart`、`lib/ui/theme_tokens.dart`；重写 `lib/ui/theme.dart`/`lib/ui/widgets.dart`/`lib/ui/shell.dart` 主题与外壳取色；9 页统一 `GrPageHeader`/`GrSectionCard`/`GrCard`/`GrInset` 令牌并移除裸色、`SurfaceLevel` 直取、自造半透明底与硬编码色板；无线频谱与总览趋势图改用固定低饱和图表色板；状态色跨主题固定、二维码固定黑白；内容区实色、玻璃仅外壳；顶栏去掉与页头重复的标题副标题，改紧凑面包屑。
- 测试：新增 `test/ui_token_gate_test.dart`（扫描 9 页禁止裸色/`SurfaceLevel`/固定状态色/白名单外 `withValues` 并要求 `GrPageHeader`）、`test/theme_tokens_test.dart`（6×2 对比度与 ColorScheme 对齐）、`test/theme_menu_test.dart`（外观面板切换与持久化），扩展 `test/appearance_test.dart`；`flutter analyze lib test` 0 issues，`flutter test` 107/107 通过，Windows release 构建成功。
- 验证：156 张多主题截图（默认 54 + 其余主题 90 + 外观面板 12）与 OCR/颜色审计存 AI Profile `68-现状快照-2026-12-28-全站多主题UI视觉统一.md` 与 `plans/screenshots/ui-v3/`；最终观感、实机切换与标题栏亮度待主人目视验收；本项随 1.55.10 发布（2026-12-29 移除 QQBot 页后为 8 页）。

### 前端优化 P0（2026-12-27，纯客户端、0 新依赖、0 后端改动）

- 公共件：`GrPageHeader` / `GrStatusHero` / `GrSectionCard`（`lib/ui/widgets.dart`）+ 纯函数轮询门控 `lib/core/poll_gate.dart`；日志/诊断复用 `SideSheetHost` 右侧滑出面板；按钮/确认框继续复用现有公共组件。
- QQBot 页重做（`lib/ui/pages/qqbot_page.dart`）：页面收敛为状态主卡（唯一主动作 + 次要动作）→ 账号/连接提示 → 权限名单 → 默认折叠的「高级详情」；主流程文案改为「机器人程序 / QQ 登录 / 平台账号」，NapCat 字样只在高级详情；字段缺失（无 `napcat` / `panelAuth`）时静默降级；日志/诊断改为右侧侧栏；保留 1.59.2 的安装、扫码、接入、切号、名单、断开、备份恢复、复制密码、卸载全部路径与自动接入/冷却/断开暂停逻辑，ctl 命令与参数未改。
- 轮询与可见性：等待扫码/恢复期 5s、已登录过渡 10s、运行稳定 30s、空闲/未支持/多实例 15s；连续失败 2 次退避 60s；窗口隐藏/最小化暂停、恢复后补刷一次；忙碌中不轮询；页面显示最近更新时间；顶栏刷新联动本页并显示该页同步时间。
- 导航修正：QQBot 图标由 `puzzle` 改为 `qrCode`，描述改为「QQ 机器人：一键登录、接入与名单管理」，不再与组件页重复。
- 验证：`flutter analyze` 0 issues；`flutter test` 100/100 通过（新增 `poll_gate_test.dart` 与 QQBot 状态矩阵/侧栏/中立文案用例）；`flutter build windows --release` 成功；9 页 × 1000×640/1280×720/1920×1080 × 深/浅主题截图存 AI Profile `plans/screenshots/p0-frontend/`。
- 说明：本轮只有 1 个用户可见大项，当时按月度窗口攒批；随 1.55.10 一并发布（QQBot 页后在 2026-12-29 移除）。Docker 等其他页面统一、Docker Timer 隐藏门控留 P1。

## Ubuntu Soft Router 客户端 1.55.9 + GrayRouter 脚本包 1.59.2 · 2026-12-27

> QQBot 登录链路可靠性修正：NapCat 状态探测改为复用登录凭证并缓存上次有效快照，不再每次轮询都打 `/api/auth/login` 触发限流来回跳（也不会再把限流误报成「两步验证」）；切号时把目标 QQ 写入 `webui.json.autoLoginAccount` 并在配置无变化时跳过 NapCat 重启；AstrBot 面板自动生成并托管强密码（面板已由主人自设密码时不覆盖），客户端一键复制密码并打开面板；客户端 QQBot 页直接显示二维码并自动刷新，扫码确认阶段有明确提示。客户端 1.55.9+1、脚本包 1.59.2。已发布（2026-12-27）：GitHub Release `v1.55.9`（全局 Latest，tag `v1.55.9`，提交 `18e5a25`；Release 流水线 run `52090751176` success、Ubuntu Client CI run `52090657873` success；Release 资产 `UbuntuSoftRouter-1.55.9-windows-x64.zip` 13,560,306 B sha256 `5c6bd9ea33991ae97cca0b6faa616c39989d0ce355587e4d03d82ad6f274fc74`、`GrayRouter-1.59.2.zip` 6,663,934 B sha256 `1c33974027743f35c73de3e87f0113d570e0d8241fa5b39df891aeccd53f641d`、`SHA256SUMS`、`release-v1.55.9.md`；预发布 `scriptpack-v1.59.2` 资产同哈希）。真机 192.168.60.1 已部署 1.59.2 并实测：61 次连续探测无失败/无 stale；经主人确认仅重启 AstrBot 一次后托管密码写入成功且 `/api/auth/login` HTTP 200 返回 token，`autoLoginAccount` 对齐 3908995825，NapCat 未重启、当前等待主人扫码。

### 脚本包 1.59.2

- NapCat 登录状态：新增 `napcat-auth.json`（root 0600）凭证缓存（按配置目录+端口+token 散列，TTL 600 秒），轮询不再重复登录；缓存凭证失效（HTTP 200 + `code:-1`）自动重登一次；`/api/auth/login` 触发 `login rate limit`、HTTP 429/403/503 或任意失败登录时进入 15 秒冷却并回退最近 90 秒内的有效快照（`stale=true`），提示改为「NapCat 登录接口繁忙，稍后自动重试」；状态新增 `qrAccepted`。
- 切号与无变化快速路径：`put_entry`/`migrate_entry` 真检测差异（无变化不备份不写盘）；`set_auto_login` 原子更新 `webui.json.autoLoginAccount`（写前备份、可回滚）；仅当 NapCat 配置迁移有变化或 NapCat 未运行时才重启，避免同号接入/仅补 autoLogin 时误杀会话；返回新增 `autoLoginChanged`/`napcatRestarted`。
- AstrBot 面板凭据：`astrbot_driver.py` 新增 `generate_panel_password`/`panel_info`/`set_panel_password`（24 位含大小写与数字，PBKDF2-SHA256 600000 轮 + 旧版 MD5 兼容，`password_storage_upgraded=true`、`password_change_required=false`，保留 `onboarding_pending`）；`onebot-connect` 仅在无托管密码且面板无密码/仍强制改密时生成强密码并与适配器改动合并到同一次停/写/启动事务，面板已由主人自设密码时不覆盖；成功后明文只存 root 0600 `secrets.json` 的 `panelAuth`；状态返回通用 `panelAuth{username,password,managed}`（仅配置摘要匹配时给出明文密码，面板自行改密后自动隐去）。
- 测试：`tools/test-qqbot.sh` 新增凭证缓存/失效重登/限流回退与冷却/qrAccepted、`put_entry` 与 `migrate_entry` 无变化、`set_auto_login` 备份回滚、AstrBot 密码格式与 secrets 保留、面板托管视图用例。

### 桌面客户端（1.55.9+1）

- QQBot 页：等待扫码时用纯 Dart `qr_flutter` 在页面内直接渲染二维码（每 3 秒随状态刷新，过期自动换新），已扫码时显示「已扫码，请在手机上确认」；浏览器打开扫码页降级为辅助按钮。
- 自动接入后 20 秒恢复期：期间显示「正在恢复登录 QQ …」并暂停自动重连判定，避免 NapCat 重启/快速登录窗口内二维码闪烁或重复触发接入；状态轮询保持 3 秒。
- AstrBot 面板：状态带 `panelAuth` 且托管有效时，QQBot 页显示「AstrBot 面板账号：astrbot；点“模型/高级设置”会自动复制密码」；按钮点击先复制密码再打开面板并提示按键结果；托管失效/旧脚本包自动退回普通「模型/高级设置」。
- 依赖：新增 `qr_flutter 4.1.0`（BSD-3，传递 `qr 3.0.3`），仅本地生成二维码，不依赖后端图片或浏览器。

### 验证

- `flutter analyze` 0 issues；`flutter test` 93/93 通过（新增二维码面板渲染/扫码确认文案用例）；Windows release 构建成功；本机白名单打包 25 项（24 个文件，无运行期配置）、13,279,752 B sha256 `8d3efada80626ce97c51ca46ebf79cc576e1589fc1e3ac58517a1d8bf296da00`；GitHub 流水线 Release 资产 13,560,306 B sha256 `5c6bd9ea33991ae97cca0b6faa616c39989d0ce355587e4d03d82ad6f274fc74`，远端下载哈希与 API/`SHA256SUMS` 一致，全文件/exe 字节扫描无本机路径、用户名与 QQ 号（仅 `app.so` 含内置默认主机与目录示例常量）；`qr_flutter 4.1.0`（传递 `qr 3.0.3`）已写入 `pubspec.lock`。
- `tools/test-qqbot.sh` 通过（新增缓存/限流冷却与回退/无变化写入/autoLogin 备份回滚/面板密码格式与托管视图用例）；`tools/test-ctl-validate.sh` 200 passed / 8 failed（8 条为既有 Windows 资源类旧用例）；签名包 `GrayRouter-1.59.2.zip` 6,663,934 B sha256 `1c33974027743f35c73de3e87f0113d570e0d8241fa5b39df891aeccd53f641d` 通过 `sign_release.py verify` 与 `prepare_router_candidate.py --validate`；`check_versions.py --line ubuntu --tag v1.55.9` 通过。
- 真机（192.168.60.1）：脚本包 1.59.2 已部署且 4 个后端文件 sha256 与本地一致（升级快照 `scripts-20261227_090058_pre-update-1798362058563104078.tar.gz`；审查加固覆盖更新快照 `scripts-20261227_091414_pre-update-1798362854101451166.tar.gz`）；最终版约 3.7 秒/次连续 61 次（约 3 分 48 秒）`qqbot-status` 全为 `available=true/stale=false/无超时`，`napcat-auth.json` 与 `secrets.json` 均 root:root 0600。
- 真机接入：经主人确认仅重启 AstrBot 一次，`qqbot-onebot-connect astrbot` 返回 `autoLoginChanged=true`、`napcatRestarted=false`、`migratedEntries=0`、`adapterChanged=false`、`backup=webui.json.bak_qqbot_20261227-173718`；`webui.json.autoLoginAccount=3908995825`；`panelAuth` 已托管（`managed=true`，密码 24 位），AstrBot 内 `password_storage_upgraded=true/password_change_required=false/onboarding_pending=true`，用托管密码调 `/api/auth/login` HTTP 200 且返回 token；AstrBot WebUI 200；NapCat 未重启、仍 `waiting_qrcode` 待主人扫码。详见 `docs/release-v1.55.9.md`。

## Ubuntu Soft Router 客户端 1.55.8 + GrayRouter 脚本包 1.59.1 · 2026-12-27

> QQBot 全自动管理：一键安装并接入、NapCat 登录后自动检测当前 QQ 并自动接入/切换、名单直接填 QQ/群号（保存后自动重启 AstrBot 一次生效）、技术细节统一折叠到「高级详情」；脚本包 1.59.1 新增后端驱动与 NapCat 账号迁移/回滚。客户端 1.55.8+1、脚本包 1.59.1。已发布（2026-12-27）：GitHub Release `v1.55.8`（全局 Latest，tag `778b282`；Release 流水线 run `52068585566` success，Ubuntu Client CI run `52068546808` success；资产 `UbuntuSoftRouter-1.55.8-windows-x64.zip` 13,525,938 B sha256 `b61ee752772735bf746ef3aadd377d16f9307abd83abfd22475e836cdb789712`、`GrayRouter-1.59.1.zip` 6,660,746 B sha256 `2711b895b797ab8f14d6729b09d7c76ec65bd16e3b5a64164908cb915b70afd2`、`SHA256SUMS`、`release-v1.55.8.md`；预发布 `scriptpack-v1.59.1` 资产同哈希）。真机（192.168.60.1）已升级脚本包并完成 `onebot-connect` 实测：自动创建并启用 `grayrouter-onebot` 适配器、把受管条目迁入现有 `onebot11_3033363202.json`（保留 `nb2` 与未知字段、写前备份）、NapCat 重启成功、预检通过、AstrBot WebUI 200；NapCat 当前 `isLogin=false / waiting_qrcode`，待主人扫码后验证真实收发。

### 脚本包 1.59.1（已签名并真机部署）

- 新增框架驱动 `Ubuntuflie/lib/qqbot/astrbot_driver.py`（`ensure_adapter` 自动创建/复用 aiocqhttp 适配器，修正停用/loopback/空 token/非法端口，网关模式强制端口；`build_access`/`apply_access` 名单 QQ↔UMO 映射，保留其他平台/未知名单条目、管理员占位 `astrbot`、空名单不限制；`summary_from_config` 通用 sections 不含 Key/token）；`manifests/astrbot.json` 增加 `"driver": "astrbot"`，`catalog.py` 校验 driver；`package-files.txt` 纳管驱动文件；`VERSION` → 1.59.1；`release-ubuntu.yml` 的 `SCRIPT_PACK_TAG` / `SCRIPT_PACK_VERSION` → `scriptpack-v1.59.1` / `1.59.1`。
- 自动化接入：`onebot-connect` 改为先确保适配器就绪（AstrBot 配置停容器→备份→原子写 BOM→启动等 WebUI→失败回滚；无需改动时快速路径不重启），再预检（改动后最长重试 ~12s），按「NapCat 当前登录 QQ > 已绑定 QQ > 唯一历史配置」选目标账号，把受管条目 `grayrouter-astrbot` 迁入 `onebot11_<QQ>.json`（无配置文件则按默认结构创建空网络；逐文件备份；清理其他账号文件里的受管条目；保留 `nb2` 等原条目与未知字段），重启 NapCat 失败逐文件回滚并恢复服务；成功写回实例绑定，返回通俗中文结果。旧状态（无 `account` 字段）自动兼容。
- NapCat：新增只读登录状态探测（WebUI token → `sha256(token+".napcat")` 登录 → `CheckLoginStatus`/`GetQQLoginInfo`，2FA/不可达自动降级）、账号列表/QQ 解析、`ensure_account_file`、`migrate_entry`、`rollback_changes`；`webui_info` 兼容 UTF-8 BOM。
- 名单管理：ctl 新增写命令 `qqbot-access-save <实例> <base64url(JSON)>`（校验 16–6000、id 小写正则；服务端仅接受驱动声明的字段并校验 4–15 位数字、去重、每名单 ≤200、未知字段报错；保存走安全配置写入，失败回滚）。`tools/test-qqbot.sh` 扩展驱动/名单/迁移回滚用例。
- 审查加固：`napcat.rollback_changes` 逐项尝试恢复、单文件失败不阻断其余回滚；AstrBot 配置回滚不再强制 `chmod 0644`；新增 `autoPausedFor` 断连暂停状态（`onebot_connect` 清除、`onebot_disconnect` 记录、状态接口返回）；安装卡片显示清单通俗描述（驱动清单文案改为白话）。

### 桌面客户端（1.55.8+1）

- 重写 `qqbot_page.dart` 为大白话一键页：单个状态卡+主动作（未安装=「一键安装并启动」；已登录且已接入=「已接入 QQ … 正在工作」；发现新 QQ=「发现新 QQ … / 切换到 QQ …」；等待扫码=「等待手机 QQ 扫码登录」+「打开扫码登录页」；未登录=「一键接入 QQ」）；NapCat 登录页 URL 自动带上 token 直接打开，无需复制；通俗错误文案。
- 自动流程：`installAndConnect` 串联拉镜像→安装→轮询就绪→自动连接；页面自动只读检测（等待扫码/未接入 3 秒，稳定连接后 12 秒），发现 NapCat 已登录的新 QQ 且未绑定/未连接时自动调 `onebot-connect` 完成接入/切号；自动接入失败后显示失败提示并 45 秒冷却后重试（可手动点按钮），成功/切号后自动复位；「断开 QQ 连接」记录当前 QQ 的暂停状态（`autoPausedFor`），不会被自动接入立刻重连，手动「一键接入」或新 QQ 登录后自动流程恢复；切换前有确认；所有重启类动作先确认。
- 旧脚本包门槛：要求 `caps` 同时含 `qqbot-catalog` 与 `qqbot-access-save`（1.59.1+），1.59.0 会显示升级脚本包提示而不是空等名单表单；NapCat 登录信息不可读（如开启两步验证）时连接卡注明以 NapCat 面板为准。
- 名单表单：只暴露「管理员 QQ 号 / 允许私聊的 QQ 号 / 允许的 QQ 群号」三栏，纯 QQ/群号输入（换行/逗号/顿号/空格/分号分隔、去重、前端即时校验并给通俗提示），不含 UMO/OneBot 术语；保存后自动重启 AstrBot 一次并提示结果；空名单=不限制。表单与摘要由后端通用 `access`/`sections` 契约驱动，未来新增框架无需改客户端。
- 高级详情折叠：容器/HTTP/镜像/网络、QQ 接入目标与预检、适配器、token 掩码+复制、NapCat 状态与 token 复制、重启/启停/日志/诊断/备份/恢复/断开/卸载、通用摘要 sections、脱敏日志与诊断。`qqbot.dart` 新增 `plainError`、`parseQqList`、`refreshStatusOnly`、`installAndConnect`、`saveAccess`、轻量状态轮询互斥；`test/qqbot_test.dart` 扩到 6 条。

### 验证

- `flutter analyze --no-pub` 0 issues；`flutter test --no-pub` 92/92 通过（本机 Flutter SDK 路径含全角括号会使 shader `#include` 失败，使用 ASCII 目录联接 `D:\flutter_ascii` 运行通过；`flutter build windows --release` 成功）；`tools/test-qqbot.sh` 通过（新增驱动适配器补齐/复用/强制端口/id 冲突、名单映射/保留未知条目/占位/校验、NapCat 迁移/新账号创建/回滚/`nb2` 保留、summary sections 不含密钥）；`tools/test-ctl-validate.sh` 200 passed / 8 failed（8 条为既有 Windows Git Bash 资源类旧用例；本轮新增 `qqbot-access-save` 5 条与分派/驱动清单断言全 PASS）；签名包 `GrayRouter-1.59.1.zip` 6,660,746 B sha256 `2711b895b797ab8f14d6729b09d7c76ec65bd16e3b5a64164908cb915b70afd2` 通过 `sign_release.py verify` 与 `prepare_router_candidate.py --validate`。
- 真机（192.168.60.1，2026-12-27）：`script-update preview` → `apply --dry-run` 升级到 1.59.1（快照 `scripts-20261227_055306_pre-update-1798350786575188925.tar.gz`，可 `script-rollback previous`）；`caps` 104 条含 `qqbot-access-save`；`qqbot-status` 返回 `access` 三字段、通用 sections、NapCat 登录态（`isLogin=false, waiting_qrcode`）；`qqbot-onebot-connect astrbot` 成功（`adapterCreated=true`、`adapterId=grayrouter-onebot`、`port=6199`、`account=3033363202`、`accountCreated=false`、`preflight.reachable=true`、备份 `onebot11_3033363202.json.bak_qqbot_20261227-135432`）；回读：AstrBot `summary.platforms=[grayrouter-onebot/aiocqhttp/enabled]`、WebUI 200、NapCat 配置 `clients=[nb2(保留 debug), grayrouter-astrbot(新 url/token, enable)]`；`qqbot-access-save` 空名单无变化路径返回 `changed=false` 且不重启（`lastOperation` 仍为 onebot-connect）；审查修复后同版本覆盖部署，`onebot-disconnect` 返回 `removed=true/autoPausedFor=3033363202`，`onebot-connect` 重新接入返回 `adapterChanged=false/account=3033363202`，状态 `connected=true/autoPausedFor=""`。
- 待主人：打开 QQBot 页「打开扫码登录页」用手机 QQ 扫码（或浏览器打开 NapCat 面板），登录后页面自动接入/切换；再在名单里填自己的管理员 QQ 号并保存；模型服务商/API Key 仍在 AstrBot 面板配置；客户端 QQBot 页目视/点击验收待主人完成。

## Ubuntu Soft Router 客户端 1.55.7 + GrayRouter 脚本包 1.59.0 · 2026-12-27

> 批次 3：QQBot 管理（复用成熟开源 AstrBot 容器 + NapCat OneBot 接线；不自研 bot 引擎）。客户端 1.55.7+1、脚本包 1.59.0；新增第 9 页「QQBot」。已发布（2026-12-27）：GitHub Release `v1.55.7`（全局 Latest，tag `b053e26`；Release 流水线 run `52054312985` success，Ubuntu Client CI run `52054306666` success；资产 `UbuntuSoftRouter-1.55.7-windows-x64.zip` 13,494,670 B sha256 `0e0642c1179e4d71218eea248614dac471a78f0b8004c7fa9db3da6938b76bba`、`GrayRouter-1.59.0.zip` 6,650,767 B sha256 `5da15076f19fd0e454f0baacb6fb4ad4c396d201fafecf2f8d0115fd1d27756a`、`SHA256SUMS`、`release-v1.55.7.md`；预发布 `scriptpack-v1.59.0` 资产同哈希）。仍待主人：AstrBot 面板改密并创建/启用 OneBot v11 适配器、NapCat 扫码登录、点「连接 OneBot」完成真实收发链路，以及客户端 QQBot 页目视/点击验收。

### 脚本包 1.59.0（已签名并真机部署）

- 新增 `Ubuntuflie/lib/qqbot/`（`util.py` / `store.py` / `catalog.py` / `napcat.py` / `backends.py` / `cli.py` + `manifests/astrbot.json`）与 `Ubuntuflie/bin/grayrouter-qqbot.sh`（SSH 直连只用于 `pull-image`，其余经 ctl root 调用）；`grayrouter-ctl.sh` 新增校验与分派 13 条：只读 `qqbot-catalog` / `qqbot-status` / `qqbot-backends` / `qqbot-backend-logs` / `qqbot-backups` / `qqbot-diag`，写 `qqbot-install` / `qqbot-backend-control` / `qqbot-backend-backup` / `qqbot-backend-restore` / `qqbot-onebot-connect` / `qqbot-onebot-disconnect` / `qqbot-backend-remove`；`package-files.txt` 纳管 8 个文件；`VERSION` → 1.59.0；`release-ubuntu.yml` 的 `SCRIPT_PACK_TAG` / `SCRIPT_PACK_VERSION` → `scriptpack-v1.59.0` / `1.59.0`。
- 事务与安全：install 预检（实例名/端口/镜像已存在/磁盘 ≥3GiB）→ 生成实例 compose（`no-new-privileges`、内存上限、绑定 `0.0.0.0:<WebUI>`、独立 bridge 网络、数据卷挂载，`docker compose up -d --pull never --no-build` 快速返回）→ state 原子写（`.bak` 保留最近合法状态）；`qqbot-install` 的 base64url JSON 16–6000 字符、`backend-control` 仅 start/stop/restart、`restore` 备份名严格正则；AstrBot 摘要只读白名单，不返回 API Key；NapCat 仅维护受管条目 `grayrouter-astrbot`（保留 `nb2`/未知字段、写入前备份、原子写；连接前 `curl` 预检 `AstrBot:6199/ws`，失败不改配置；重启 NapCat 一次失败恢复备份并报错）；备份保留最近 5 份并支持恢复失败自动回滚；卸载默认保留数据（可选 purge 由 CLI 支持）。
- 兼容/修复：脚本包部署映射补齐 `lib/qqbot/manifests/*.json`，`_installed_targets`/快照/恢复覆盖嵌套 `lib/qqbot`（旧快照兼容）；`_atomic_write` 与更新创建目录保持 755（面板账号直连自测可读）；`install.sh` 全新安装复制 `lib/qqbot`；`tools/sign_release.py` 加纯标准库 Ed25519 签名回退（无 `cryptography` 环境也可签名，与内置纯标准库验签同源）；AstrBot 4.30.x 带 UTF-8 BOM 的 `cmd_config.json` 摘要解析兼容；直连 `logs` 在读不到 root 0600 state 时跳过状态校验。
- **升级注意**：从 ≤1.58.0 升级到 1.59.0 需执行两遍脚本更新——旧 scriptpack 不认识 `lib/qqbot/manifests/*.json` 且目录会建成 0700，第一遍先换 scriptpack 自身，第二遍才铺清单并修正目录为 755；1.59.0 起一次即可。
- 真机（2026-12-27，192.168.60.1）：经 ctl `script-update preview` → `apply --dry-run` 升级到 1.59.0（自动快照 `scripts-20261227_034744_pre-update-1798343264474874356.tar.gz`，可 `script-rollback previous` 回滚）；caps 103 条含 13 条 qqbot；`qqbot-catalog` 返回 astrbot 清单，`qqbot-status` 返回 NapCat/实例状态；镜像 `soulter/astrbot:v4.30.5` 直连拉取成功（2.91 GB，主源 85.5s，未用镜像站）；`qqbot-install` 成功，容器 `grayrouter-qqbot-astrbot` 运行中、`0.0.0.0:6185` 可达（HTTP 200），状态摘要可读；`qqbot-backend-backup` / `qqbot-backend-restore` 真机实测通过（`astrbot-20261227-120953.tar.gz` 21,122 B，恢复后 WebUI 仍 HTTP 200）；`qqbot-onebot-connect` 预检失败路径返回 `E_ONEBOT_UNREACHABLE` 且未改 NapCat 配置（等待在 AstrBot 面板创建 OneBot v11 适配器后连真实链路）。初始用户名 `astrbot`，初始密码由 AstrBot 首次启动日志打印（本机 2026-12-27 为 `8426GcrQ05zq2ZwLbMnhi8ov`，登录后请修改）；NapCat QQ 登录待主人扫码（WebUI `http://192.168.60.1:6099/webui/`，token 在 QQBot 页可复制）。

### 桌面客户端（1.55.7+1）

- 新增 `UbuntuClient/lib/core/qqbot.dart`（JSON 信封解析、base64url 编码、只读/写命令分层超时 20/45/60s、安装两段式：SSH 直连 `pull-image` 最长 620s → ctl `qqbot-install` → 轮询状态到 WebUI 就绪；失败/超时提示保留已有状态）与 `lib/core/url_opener.dart`（Windows 打开系统浏览器，失败回退复制地址）；新增 `lib/ui/pages/qqbot_page.dart`（QQBot 页：鱼缸式概览 + 实例状态/WebUI 入口/初始密码引导、安装/启动/停止/重启/备份/恢复/卸载（保留数据）、OneBot 连接参数与受管条目/预检/日志确认状态、NapCat 状态与 WebUI 入口、6 条只读命令的诊断/日志/备份列表）；`shell.dart` 导航在 Docker 后新增 QQBot（索引 7，连接顺延 8，共 9 页）；`ctl_client.dart` 只读白名单加 6 条 qqbot 只读命令（写命令不自动重试）；`pubspec.yaml` → 1.55.7+1；`app_version.dart` → 1.55.7；README 同步 9 页、索引 0..8 与 QQBot 说明。
- 旧脚本包门禁：进入页面先探 `caps`，缺 `qqbot-catalog` 显示升级到 1.59.0+ 提示并可刷新重探；未连接时显示未连接引导，不发起 ctl。

### 验证

- 已自动验证：`flutter test` 90/90 通过（新增 `test/qqbot_test.dart` 4 条：信封解析/base64url/只读白名单/未连接页面；`docker_page_test.dart` 导航断言更新为 9 页索引 7/8）；`flutter analyze lib test` 0 issues（`qqbot_page.dart`/`qqbot_test.dart` 保留 `flutter/material.dart` 并加 `ignore_for_file: deprecated_member_use` 注释：项目使用 prism_ui，未引入 material_ui）；`flutter build windows --release` 成功（`UbuntuClient/build/windows/x64/runner/Release/ubuntu_soft_router.exe`）；`tools/test-qqbot.sh` 通过（清单校验、compose 渲染、NapCat 配置保留/回滚、state 原子写与 .bak 恢复、摘要白名单、payload 判定）；`tools/test-ctl-validate.sh` 193 passed / 8 failed（8 条为既有 Windows Git Bash 资源类旧用例；QQBot 相关 32 条全 PASS）；`tools/test_version_format.py` 8/8；`python tools/check_versions.py --line ubuntu --tag v1.55.7` 通过；签名包 `GrayRouter-1.59.0.zip`（6650767 B，sha256 `5da15076f19fd0e454f0baacb6fb4ad4c396d201fafecf2f8d0115fd1d27756a`）已过 `sign_release.py verify` 与 `prepare_router_candidate.py --validate`。
- 真机状态：脚本包 1.59.0 + AstrBot 已部署运行（见上）；待主人：① 浏览器打开 `http://192.168.60.1:6185`（用户名 `astrbot`，初始密码见上/日志）改密，在 AstrBot 面板新增并启用 OneBot v11 适配器（host `0.0.0.0`、port `6199`、path `/ws`、token 用 QQBot 页复制），② 打开 NapCat WebUI 扫码登录 QQ（如需），③ 客户端 QQBot 页点「连接 OneBot」完成真实链路验证，并目视验收 QQBot 页；AstrBot 的 API Key/模型/权限配置在 AstrBot WebUI 完成。

## Ubuntu Soft Router 客户端 1.55.6 + GrayRouter 脚本包 1.58.0 · 2026-12-26

> 本版合并批次 1（单实例 / 多主题 / 版式对齐）与批次 2（Docker 管理）；客户端 1.55.6+1、脚本包 1.58.0。已于 2026-12-26 发布：GitHub Release `v1.55.6`（脚本包预发布 `scriptpack-v1.58.0`，含签名包 `GrayRouter-1.58.0.zip`），真机脚本包已升 1.58.0；界面目视/点击验收仍待主人完成。

### 批次 2：Docker 管理（D1 + D2a + D2b；按方案 53 v2）

#### 脚本包 1.58.0（已签名发布并部署）

- 新增 `Ubuntuflie/bin/grayrouter-docker.sh`（755）：bash wrapper + 内嵌 python3；子命令 `overview`、`logs <name> [lines]`、`action <name> <start|stop|restart>`、`remove <name>`、`create <base64url(JSON)>`、`image-rm <repo:tag|id>`、`pull <image>`；`docker` CLI 全部 `subprocess.run` 参数数组，不经过 shell；单行 JSON envelope `{ok,code,message,data}` ≤60000 字节。
- `grayrouter-ctl.sh`：新增校验与分派 `docker-overview`、`docker-logs`、`docker-action`、`docker-remove`、`docker-create`（仅 `A-Za-z0-9_-`、长度 16–6000、校验失败不写结果）、`docker-image-rm`；`package-files.txt` 纳管新脚本；`VERSION` → 1.58.0；`.github/workflows/release-ubuntu.yml` 的 `SCRIPT_PACK_TAG` / `SCRIPT_PACK_VERSION` → `scriptpack-v1.58.0` / `1.58.0`（已发预发布 `scriptpack-v1.58.0`）。
- 安全/边界契约：只启停/重启/删除明确指定的容器，不重启 dockerd、不 prune、不删除数据卷；运行中容器删除返回 `E_STATE`；被使用镜像删除返回 `E_IN_USE`；新建容器只接受已本地存在镜像（不自动拉取）、仅 `v:1` 字段（不含 command override）、host 网络 + 端口映射返回 `E_BAD_ARG`、启动失败返回 `E_START_FAILED` 且保留容器；仅新建容器带 `grayrouter.managed=1` 标签（不接管既有无标签容器如 napcat/dozzle）；日志去 ANSI/NUL、尾部 ≤32KiB；overview 限制 80 容器 / 100 镜像并带 `truncated` 标记。
- 验证：`tools/test-ctl-validate.sh` 新增 22 条 Docker 校验/分派/打包检查全部 PASS（全量 161 passed / 8 failed，8 条为既有 Windows Git Bash 资源类旧用例，与本次无关）；`tools/check_versions.py --line ubuntu --tag v1.55.6` 通过（客户端 1.55.6 / 脚本包 1.58.0）；`tools/prepare_router_candidate.py` 生成候选 ZIP。真机 192.168.60.1 以 `zy-star` 直接运行脚本自测：overview/logs/pull busybox/create/start/stop/restart/remove/image-rm 及 E_NOT_FOUND/E_BAD_ARG/E_NAME_EXISTS/E_STATE/E_IN_USE 均符合预期，临时容器/主机目录/busybox 已清理（恢复 3 容器 3 镜像）。注：2026-12-26 已签名发布 `scriptpack-v1.58.0` 并经 ctl `script-update` 真机升级到 1.58.0（升级前快照 `scripts-20261226_112314_pre-update-1798284194557719998.tar.gz`，可 `script-rollback previous` 回滚；caps 含 6 条 Docker 命令，`docker-overview` / `docker-logs` 真机实测通过）。

#### 桌面客户端（1.55.6+1）

- 新增 `lib/core/docker.dart`（envelope 解析、overview 模型、表单校验、base64url payload 编码；原始配置 JSON 上限 4096 字节并在表单/AppState 预检，超限本地报 `E_BAD_ARG`，避免超长 token 被 ctl 校验静默拒绝后空等 30s）与 `lib/ui/pages/docker_page.dart`（Docker 页：存储占用、容器列表/详情侧栏/日志侧栏、启停重启、停止后删除、新建容器表单、镜像列表/拉取/删除；停止/重启/删除/删镜像全部确认，运行中容器禁删，旧脚本包显示 1.58.0+ 升级提示与「重新检查」）；导航在测速后新增 Docker（索引 6，连接改为 7），顶栏刷新与 15s 页内轮询只在页面挂载时运行；拉镜像走 SSH 直连脚本 `pull`（600s，超时断开并提示重连确认），其余操作走 ctl；`CtlClient.readOnlyCommands` 只加 `docker-overview`、`docker-logs`，写命令一次执行不自动重试。README 同步 8 页功能表、Docker ctl 约定与 `USR_START_PAGE=0..7`。
- 测试/构建：`flutter analyze` 0 issues；`flutter test` 86/86 通过（新增 `test/docker_test.dart` 12 条、`test/docker_page_test.dart` 4 条，并扩展 `test/frontend_enhancements_test.dart` 只读命令断言；含 create 原始 JSON 4096 字节上限/超长表单拦截回归）；`flutter build windows --release` 成功（`UbuntuClient/build/windows/x64/runner/Release/ubuntu_soft_router.exe`）。
- 发布/验收：项目仓 `main` `0e4d15d`、tag `v1.55.6` 已推送；Release 流水线 run `51940450112` success（Ubuntu Client CI `51940411149` success），Release `v1.55.6` 资产含 `UbuntuSoftRouter-1.55.6-windows-x64.zip`（13,065,548 B，sha256 `c76ccc1e…5de94f4`）、`GrayRouter-1.58.0.zip`（6,629,566 B，sha256 `0a3a41e3…f22ccaf`）、`SHA256SUMS`、`release-v1.55.6.md`；脚本包 `scriptpack-v1.58.0` 已签名预发布并真机升级到 1.58.0。仍待主人：客户端 Docker 页真机目视/点击验收（含启停/删除/新建/拉取/旧脚本包提示）、批次 1 浅色目视/主题菜单/单实例真机点验。

### 批次 1：单实例 + 多主题 + 版式对齐（零网络影响）

- **单实例防重开**：新增 `lib/core/single_instance.dart`，启动时用 Win32 会话级命名互斥体（`Local\UbuntuSoftRouter.SingleInstance.v1`，经 `package:ffi` 调用 `CreateMutexW`）；检测到已运行实例后，经 `user32.dll` 的 `EnumWindows` 枚举顶层窗口，按标题匹配且排除当前进程 PID（避免误认 Flutter runner 在第二实例里提前创建的同名窗口），再以 `IsIconic` / `ShowWindow` / `SetForegroundWindow` 恢复并置前第一实例主窗口（最小化则 `SW_RESTORE`，否则 `SW_SHOW`），随后第二个进程 `exit(0)`；冷启动窗口尚未创建时最多轮询约 2s；FFI 失败或非 Windows 一律放行启动。互斥体句柄随进程存活；`release()` 供单测复原。
- **深色 / 浅色 / 跟随系统主题**：标题栏新增调色盘主题菜单（`GrThemeMenuButton`），选择即时生效并写入 exe 同目录 `config.json` 的 `themeMode` 字段（`dark` / `light` / `system`；缺省 `dark` 保持旧界面，非法值回退深色）。`config.dart` / `app_state.dart` 增加主题字段与切换入口；`main.dart` 的 `UsrApp` 只在主题模式变化时重建 `PrismApp`，采样/刷新通知不牵动根应用。`theme.dart` 新增浅色无障碍主色对（`#0062CC` / 白字，outline 压深到 `#667085`）与明暗两套 `GrThemeTokens`（环境光、面板遮罩），标题栏窗口按钮跟随当前亮度。
- **视觉对齐**：`PageScroll`、总览四/二列网格、顶栏与忙碌进度条的水平内边距统一为左右 24px（原来 24/28、顶栏 24/18 不对称），卡片边缘与标题、刷新按钮及窗口右缘对齐；右侧详情面板遮罩改用主题令牌（浅色下 30% 黑，深色保持原 40% 黑）。
- **回归**：`flutter analyze` 0 issues；`flutter test` 70 个测试全部通过（新增 `appearance_test.dart`、`single_instance_test.dart`、`theme_menu_test.dart`；`design_contrast_test.dart` 扩为深/浅两套关键配色达 WCAG AA 4.5:1，浅色 `outline/卡片` 4.25 → 通过）。零脚本包改动、零路由器网络影响；本批未发版，待月度窗口与主人真机目视验收。

## Ubuntu Soft Router 客户端 1.55.5 + GrayRouter 脚本包 1.57.0 · 2026-12-25

### 总览与交互修复（P0，纯客户端零网络影响）

- 总览「在线设备」改用与设备页同一份 `dev-list` 快照与统计口径（`AppState.onlineDeviceCount` / `blockedDeviceCount`），修复邻居表把 FAILED/STALE、跨网段 192.168.50.x 与旁路由算进去导致显示 7（实际在线 3 / 总数 4）的问题；旧脚本包拿不到 `dev-list` 时回退到只计 REACHABLE/DELAY/PROBE 的邻居数。`hostProbeCommand` 的 `##CLIENTS` 同步收紧为有效状态过滤；`refreshOverview` 只额外调一次只读 `dev-list`，不拉租约。
- 总览「自动刷新 / 实时速率」两个开关合并为一个「自动刷新」总开关：开 = 15 秒状态刷新 + 2 秒速率采样，关 = 两个定时器全部停止；删除 `liveSpeed/setLiveSpeed` 与两处重复 `_ToggleTile`；采样/刷新间隔收进 `AppState` 常量。
- 总览等页面的右侧详情面板改用内容区自建 `SideSheetHost`（FlClash 同款思路）：遮罩只覆盖右侧内容区，左侧导航栏保持原亮度且可点，切换页面自动关闭；保留 `prism_ui.showSheet` 作为宿主外兜底；关闭按钮走 `onClose` 回调，避免误触 `Navigator.pop`。
- 发版节奏写入 `AGENTS.md`：未发布改动先进 CHANGELOG 未发布段，月度窗口 + 用户可见改动满 3 项才发版，仅 P0 热修例外；本批并入客户端 1.55.5（4 项 P0 + P1 频段图，满足攒批条件）。

### 无线频段频谱图 + 周边 Wi-Fi 扫描（P1，脚本包 1.57.0 + 客户端）

脚本包 1.57.0（预发布 `scriptpack-v1.57.0` 已托管签名包 `GrayRouter-1.57.0.zip`）：

- 新 `Ubuntuflie/bin/grayrouter-wifi-scan.sh`（无参数，root ctl 调用，只读不改持久配置；单行 JSON schema=1，最多 80 条，同 BSSID 留最强，按信号降序，隐藏 SSID 清理为 `hidden:true`，security 归一 `开放/WEP/WPA/WPA2/3`，freq→channel/band 校验 2g/5g/6g）。
- 扫描顺序按驱动能力自动选择：1) `iw dev <AP> scan ap-force`（支持 AP 扫描的网卡，零中断，`source=iw`）；2) 单接口驱动（本机 RTL8821CE/rtw88 实测 AP 模式扫描报 `-95`、临时 managed 接口 up 报 `EBUSY`）→ 短暂 `nmcli connection down` AP 连接 → 接口切 managed → 等系统扫描结果进 `iw dev scan dump`（或补发 `iw scan`）→ 立即 `nmcli connection up` 恢复 AP，EXIT trap 兜底，`source=iw-managed`；3) `nmcli device wifi list` 缓存兜底，`source=nmcli`。失败输出 `scan_failed` JSON，不中断有线网络。
- `Ubuntuflie/bin/grayrouter-ctl.sh`：新增 `wifi-scan`（空参校验、`DEVCAP=1`、`validate_request` 放行、分派 `/opt/grayrouter/bin/grayrouter-wifi-scan.sh`）；`package-files.txt` 增脚本；`VERSION` 1.57.0；`release-ubuntu.yml` 改 `SCRIPT_PACK_TAG=scriptpack-v1.57.0` / `SCRIPT_PACK_VERSION=1.57.0`；`tools/test-ctl-validate.sh` 加 3 条 `wifi-scan` 用例；`tools/check_versions.py` 支持 `## 未发布` 无版本标题段。
- 真机实测（2026-12-25，192.168.60.1，RTL8821CE/rtw88，AP `wlp2s0` ch36）：`wifi-scan` 约 5.1 秒，命中真实邻居 `R4AC-OpenWrt` ch6 -39 dBm、`Xiaomi_4624` ch11 -40 dBm（`source=iw-managed`），扫描后 `wlp2s0` 自动恢复 AP `Gray-Router` ch36 且 NM 连接 connected；期间 WiFi 约短暂 3–8 秒，有线 LAN 不受影响。
- 升级注意（1.56.0 → 1.57.0）：本次不带随包组件变更，一次脚本更新即可生效；`scriptpack-v1.57.0` prerelease 需附签名 `GrayRouter-1.57.0.zip`。

客户端 1.55.5：

- 新 `lib/core/wifi_scan.dart`：`WifiScanResult.parse`（解析成功/失败 JSON、BSSID 校验、缺 channel/band 由 freq 推导、隐藏 SSID 清理）、`WifiScanSnapshot.merge`（本次缺失的旧条目保留为「上次遗留」淡化，记录 `source` 与 fresh/stale 计数）、`WifiScanResult|Snapshot.source`。
- 新 `lib/core/wifi_spectrum.dart`：2.4 GHz（1–13）/5 GHz（36/40/44/48/149/153/157/161/165）信道表、本机 AP 信道判定、dBm→归一化坐标、按频段过滤/排序/遗留标记的频谱点纯函数。
- `lib/core/app_state.dart`：`ctlCaps`/`systemProbeCommand` 识别 `wifi-scan`；`scanWifi()` 只读 ctl `wifi-scan`（35 秒超时，单飞，busy/connecting 跳过，旧脚本包 `unknown`→unsupported，失败保留旧快照，断线走 `_lost`）；5 分钟缓存（单接口网卡每次扫描短暂停 AP，自动入口节流）；连接/切频段清理扫描状态，切频段成功后强制重扫。
- `lib/ui/pages/wireless_page.dart`：无线页新增「周边频段图」卡片 —— 2.4/5 GHz 页签、CustomPainter 平面直角坐标（x=信道、y=dBm）、本机 AP 竖带标记、周边网络散点按 BSSID 派生颜色、隐藏 SSID 标签、上次遗留淡化、明细列表（SSID/信道/信号/安全/BSSID）；自动首扫 + 手动重新扫描按钮 + 扫描进度；`source=iw-managed` 时明确提示「单接口网卡：扫描时短暂停 AP 约 3–8 秒，已自动恢复；有线不受影响」，`nmcli` 时提示缓存口径；旧脚本包提示升级 1.57.0。
- `test/wifi_scan_test.dart`：7 条（JSON 解析/错误/坏条目、merge 遗留与 source、坐标、点过滤/排序/stale、本机 AP 判定）；`flutter analyze` 0；`flutter test` 62/62 全通过；`flutter build windows --release` 成功；真机扫描已验证（见上）；客户端无线页目视待主人点验。

## Ubuntu Soft Router 客户端 1.55.4 + GrayRouter 脚本包 1.56.0 · 2026-12-24

### 测速功能：左侧新增「测速」页（网速 / 网站连通性 / 游戏延迟），测量全在路由器上执行

脚本包 1.56.0（新增 `comp-call` 与随包组件机制）：

- `Ubuntuflie/bin/grayrouter-ctl.sh`：新增 `comp-call <id> <子命令> [参数…]` —— `valid_comp_call` 白名单校验（id `^[a-z][a-z0-9-]{1,31}$`，参数只许 `[A-Za-z0-9_.:@+=/-]`、不许空格/分号），分派到 `/opt/grayrouter/components/<id>/cli.sh`（`DEVCAP=1`、`bash` 直跑字面参数）；执行前校验入口必须是 root 所有普通文件、非软链（否则 res error 66）；`comp-call` 加入 `validate_request`（非法参数写 res error 67）。
- 随包组件机制（脚本包自带组件，安装 / 脚本更新 / 回滚 / 卸载全程托管）：`Ubuntuflie/components/<id>/`（`_` 开头为模板不部署）；`install.sh` 铺装到 `/opt/grayrouter/components/<id>/` 与 `/etc/grayrouter/components.d/<id>.json`（校验 id / manifest JSON / 清单 `*_cmd` 指向文件存在）；`uninstall.sh` 清理；`lib/scriptpack.py` 部署、快照、回滚都含 `components/<id>/**` 与 `components.d/<id>.json`；`grayrouter-components.sh` 的 `comp_backup_paths` 含清单与组件目录，`.meta` 增 off 标志；`package-files.txt` 增 16 条。`Ubuntuflie/docs/组件清单规范.md` 追加「随包组件 / `_template` 按需工具型 / `comp-call` 协议 / `speedtest` 组件」章节。
- 新组件 `Ubuntuflie/components/speedtest/`：`engine.py`（纯标准库：HTTP 下载/上传测速（10s 窗口、预热 2s、75MB 预算、上传按 25MB/请求，总时限 55s）、网站连通性（DNS/TCP/TLS/HTTP 首字节/劫持页识别，不下载整页）、游戏延迟（ICMP / TCP 建连 / A2S，平均/抖动/丢包）、错误码 `E_*`，离线 `selftest` 14 项）；`targets.json` 12 条预设（清华 TUNA / 腾讯云 / 华为云 / 阿里云 / Cloudflare；bilibili / baidu / GitHub / ChatGPT；CS2 完美世界 / CS2 Steam / 完美平台）；`cli.sh`（`targets/run/poll/cancel`；run 经 `systemd-run --unit=grayrouter-speedtest-<job> --collect` 独立单元执行，避开 ctl oneshot 的 cgroup 清理，fallback `setsid` + 关闭 fd 9；`.lock` 单实例）；`manifest.json` + 5 个动作脚本（`status.sh` 按文件存在报 INSTALLED，`enable/disable` 删写 `/etc/grayrouter/speedtest.off`）；`_template/` 通用按需工具型模板。
- `tools/test-ctl-validate.sh`：追加 11 条 `comp-call` 用例（targets/run/poll/cancel/自定义 spec 接受；缺参数/缺 id/大写/分号拒绝；contains 分派 + 入口所有权校验）。
- 升级注意（≤1.55.0 → 1.56.0）：旧版 `scriptpack.py` 不认识随包组件，第一次更新只替换脚本本体（`VERSION` 变 1.56.0，但不铺 `components/`）；再执行一次脚本更新（校验清单列出 `components/…` 与 `components.d/speedtest.json`）才铺装 `speedtest` 组件。1.56.0 → 1.57+ 不需要两遍。
- 真机实测（2026-12-25，192.168.60.1，脚本包 1.56.0）：`comp-list` / `comp-detail speedtest` = `GROUP=custom INSTALLED=1 ENABLED=1 VER=1.56.0`；`web-baidu` 可访问 HTTP 200（首字节 30ms / TLS 78ms）；`game-cs2-pw` ICMP 10.5ms / 抖动 0.8ms / 0% 丢包；`speed-tuna` 下载 77.5Mbps（该源只测下载）。客户端测速页面目视、取消与组件关闭/重装状态卡待点验。

客户端 1.55.4：

- 新页「测速」（`lib/ui/pages/speedtest_page.dart` + `lib/core/speedtest.dart`，侧栏顺序：总览 / 设备 / 无线 / 组件 / 系统 / 测速 / 连接）：三板块预设目标（来自 `comp-call speedtest targets`）+「自定义…」目标对话框（speed：下载/上传地址；web：网址；game：host/port/proto）→ `comp-call speedtest run` → 650ms 轮询任务 JSON 显示阶段/结果卡（下载/上传 Mbps、HTTP 状态/首字节/TLS/TCP/DNS/总耗时、游戏平均/抖动/丢包/方式）→「取消」；自定义目标存本机 `speedtest_custom.json`（与 config.json 同目录，每类最多 5 条，去重）；仅保留本页会话内每类最近一次结果，无历史。
- 兜底：组件缺失 / 关闭 / 异常 / 脚本包太旧（`comp-list` 返回 unknown 或 `comp-call` unknown）都出状态卡 +「去组件页 / 去系统页 / 重新检查」；ctl 超时/传输失败 3 次重试后报错；任务 90 秒无终态则客户端兜底取消并报 E_TIMEOUT；错误码映射中文说明；客户端未把 `comp-call` 加入只读重试（run 重试会重复起任务）。
- `lib/ui/shell.dart`：加第 6 项导航「测速」（`AppGlyphs.speed`），连接页 index 5→6。`test/speedtest_test.dart` 7 条 → 51 单测。
- 版本：客户端 1.55.4（pubspec `1.55.4+1`）；脚本包 1.56.0。CI：`ubuntu-client.yml` paths 加 `Ubuntuflie/**` + `engine.py selftest` 步骤；`release-ubuntu.yml` `SCRIPT_PACK_TAG=scriptpack-v1.56.0`、`SCRIPT_PACK_VERSION=1.56.0`。`flutter analyze` 0；`flutter test` 51/51；`engine.py selftest` 14/14；`tools/test-ctl-validate.sh` 135 passed（仅 Windowsfile 旧 NetPanel 用例因 sparse 未签出失败，与本次无关）。

## Ubuntu Soft Router 客户端 1.55.3 · 2026-12-23

### 连接探测 P2：mDNS 浏览 +「扫描局域网」+ autoConnect 失败自动轻量发现

- `lib/core/net_probe.dart`：`CandidateSource` 加 `mdns` / `scan`（标签「mDNS 服务」「局域网扫描」）；`subnetHosts`（掩码收敛 /24、跳网络/广播/自身）、`pickScanAddress`、`readPrefixLength`、`scanSubnet`（并发 24、单主机 500ms、只回成功、可取消）、`mdnsServiceTypes`（`_grayrouter._tcp` / `_ssh._tcp` / `_workstation._tcp`）、`mdnsSeeds`（PTR→SRV→A，三类型并发 + 1.8s 总预算；Windows 用 interfacesFactory 排除 loopback 规避 joinMulticast 10042）。
- `app_state.dart`：`scanLan()` / `cancelScan()`（只由用户点按钮触发；合并候选，已有失败探测由扫描结果补全并保留更高优先级来源）；`runLightDiscovery()` 并入 `mdnsSeeds()`。`main.dart`：autoConnect 失败（非 hostKeyPrompt / 非 deviceGate）且未跑过发现 → 自动跑一次轻量发现。
- `connect_page.dart`：候选面板「扫描局域网」按钮 + 扫描进度行（`正在扫描局域网 x/y…` + 取消扫描）+ 结果提示行。
- 依赖 `multicast_dns 0.3.3+1`（BSD-3，许可文本 `assets/licenses/multicast_dns-BSD-3-Clause.txt`，THIRD_PARTY 同步）。
- 版本 1.55.3（pubspec `1.55.3+1`）；`test/net_probe_test.dart` 9 条 → 44 单测；analyze 0；test 44/44；真机实测扫描 253 地址约 5.5s 命中 192.168.60.1/.2；autoConnect 失败回退实测通过；截图 `screenshots/40-p2-*.png`（4 张）。

## Ubuntu Soft Router 客户端 1.55.2 · 2026-12-23

### 设备类型识别 +「只连 Ubuntu」门禁

- `lib/core/device_type.dart`（新）：`classifyBanner` / `bannerBlocksConnect` / `bannerBadge`、`parseDeviceProbe`（`##K/##ID/##GR`：`uname -s` + `/etc/os-release` 的 ID/PRETTY_NAME + `/var/lib/grayrouter/VERSION`）、`classifyDevice`（grayRouter / ubuntu / otherLinux / unknown）、`DeviceGate.fromBanner` / `fromReport`、`deviceProbeCommand`（只读）。
- `app_state.dart`：`connect()` 加 L1 banner 预检（dropbear / 未标 Ubuntu 的 OpenSSH → `deviceGate` 卡片，**不发起 SSH、不发凭据**；banner 读不到 → 不拦；配置不完整 → 跳过预检）+ L2 认证后 os-release 判定（非 Ubuntu → `ssh.close()` + gate）；`approveDeviceGateAndConnect()` / `dismissDeviceGate()`；放行按 `host:port` 只对当前目标有效，`disconnect()` 复位。
- `connect_page.dart`：`_DeviceGateCard`（[仍然连接（不推荐）] / [取消|知道了]）、`_CandidateRow` 类型徽标（`非 Ubuntu 设备 · Dropbear` 红字）、`_IdentityBar` 按类型变色（绿 Ubuntu 软路由 / 橙 Ubuntu 无脚本包 / 红 非 Ubuntu 已放行）。
- 版本 1.55.2（pubspec `1.55.2+1`）；`test/device_type_test.dart` 9 条 → 40 单测；analyze 0；test 40/40；截图 `screenshots/38-*.png`。

## Ubuntu Soft Router 客户端 1.55.1 · 2026-12-23（补记）

- 连接探测（自动发现·轻量）P1：`lib/core/net_probe.dart`（本机 IPv4 / 默认网关 PowerShell Get-NetRoute / ARP 邻居 / TCP 22 + SSH banner；`classifyProbeError`、`mergeCandidateSeeds`、`parseArpIps`）；连接页打开自动 `runLightDiscovery()` → 候选（上次地址 / known_hosts / 网关 / ARP）；候选卡点一下填 host；连接失败后 22 端口诊断一句；已连接身份条（GrayRouter 版本）。
- `known_hosts.dart` 加 `keys()`；`USR_NO_AUTOCONNECT=1` 联调钩子；`test/net_probe_test.dart` 5 条 → 31 单测。

## Ubuntu Soft Router 客户端 1.54.2 · 2026-12-22（补记）

- 最小化 / 隐藏暂停采样：`samplingGate(pageMounted, windowHidden, connected)` 纯函数 + `_samplingWanted/_windowHidden`；`WindowListener.onWindowMinimize/onWindowRestore` + `AppLifecycleListener` → `setWindowHidden()`；停→启 `speed.rebase()` 一次；`USR_TEST_MIN=1` 探针（Windows 实测最小化 true→false→true；锁屏不暂停）。
- `test/sampling_gate_test.dart` 3 条 → 26 单测。

## Ubuntu Soft Router 客户端 1.54.1 · 2026-12-22（补记）

- 前端布局精进 U1–U10：删重复刷新圆钮；系统页 4 个分组；无线说明默认折叠；总览服务 4 格可点跳组件页；「系统信息」→「版本与环境」；快照/备份文案区分；Tooltip 补齐；切页滚动位置保持（`PageStorageKey`）；`_MiniIconButton` 三页重复 → `GrMiniIconButton`；设备页段控（设备｜DHCP 租约｜静态租约）+ 搜索。
- 版本 1.54.1；单测 23。

## Ubuntu Soft Router 客户端 1.54.0 · 2026-12-22（补记）

- 总览「流量趋势」右侧面板：`traffic-report <days>`（近 7 / 30 天）→ 合计卡 + 堆叠柱状图 + 峰值日；打开面板才拉；`models.dart` 的 `TrafficDay` / `TrafficReport.parse`；`USR_OPEN_TREND=1`；`test/traffic_report_test.dart` 2 条。

## GrayRouter 脚本包 1.55.0 · 2026-12-22

### 组件全量自定义管理（全部可 开/关/重装/卸载）+ 自检组件 selftest

- `grayrouter-components.sh`：`comp_can` 内置组件统一 `en,dis,re,rm`（原来 core 空、usbnet 只 re、其余 base 无 rm）。
- `usbnet`（模板单元）：开关改用标志文件 `/etc/grayrouter/usbnet.off`（`grayrouter-usbnet-up.sh` 见到就退出）；`eval_state` template 分支：未关闭时按「运行中/可用」计；`comp_files` 加 `/etc/udev/rules.d/70-grayrouter-usbnet.rules`。
- `core`（ctl 通道）：`enable`→`enable --now grayrouter-ctl.path`；`disable`→`disable`+`stop` 只动 `.path`（**绝不 `--now ctl.service`——那是正在跑本脚本的 oneshot，会自杀**）；`remove`→删两个 unit + daemon-reload；只能 SSH `sudo bash /opt/grayrouter/bin/grayrouter-components.sh enable|reinstall core` 恢复。
- 新增内置 **自检组件 `selftest`**（`bin/grayrouter-selftest.sh` + `grayrouter-selftest.service`，oneshot+RemainAfterExit，no-op 不联网）：用来验证 开/关/重装/卸载；unit 由 components 脚本现场生成（script-update 不部署 /etc/systemd/system）。
- 客户端 1.55.0：组件页 core 二次确认 + 成功后弹窗给 SSH 恢复命令；impact 文案补 core/selftest/usbnet；`componentAction` 对 core 的 disable/remove 不再刷新（否则白等 30–60s 超时）。
- 版本 1.55.0；契约测试常量 1.55.0；`package-files.txt` 加 `bin/grayrouter-selftest.sh`。

## GrayRouter 脚本包 1.54.0 · 2026-12-22

### 更新包签名（Ed25519 分离签名）+ 防降级

- `lib/scriptpack.py`：新增纯标准库 Ed25519 验签（RFC 8032，不依赖 cryptography）；`validate_package()` 里 **preview 与 apply 都验签**：zip 根 `SHA256SUMS.sig`（`GRSIG1 <key-id> <base64>`）签的是 `SHA256SUMS` 原样字节；缺签名 / 未知 key / 验签失败 → 退出码 16，不改文件、不建快照。内置 `TRUSTED_RELEASE_KEYS`（k1）。
- 防降级：`update()` 拒绝比当前 `VERSION` 低的包（退出码 17），回退走 `script-rollback` 快照。
- 签名文件放 **zip 根**（与 `GrayRouter-<ver>/` 同级）→ 旧 scriptpack（≤1.53.3）只扫版本目录，升级不会被「多出来的文件」卡住（bootstrap 兼容）。
- 新工具 `tools/sign_release.py`：`keygen` / `sign`（就地重写 zip，重复签名替换旧 sig 不重复条目）/ `verify` / `show-keys`；`tools/prepare_router_candidate.py --validate` 允许并校验根级 sig。
- 新文档 `Ubuntuflie/docs/发布签名.md`：格式、验证点、密钥保管与轮换。
- 版本：`VERSION` 1.53.3 → 1.54.0；签名后 zip sha256 `ff3b7fc39913a977830e7114797ada82d01d6b61b48d37bbbb6906e1cd5d69bb`；`Windowsfile/src/assets/GrayRouter.zip` 同步；`test_release_contract.py` 升 1.54.0 + 新增 4 项（RFC 8032 向量 / 签名候选包与篡改 / scriptpack 拒未签名 / 拒降级）→ 11 项全过。

## GrayRouter 脚本包 1.53.3 · 2026-12-22

### 能力发现 caps + 时间源可配置

- 新增 `bin/grayrouter-caps.sh`：输出 `CAPS_VERSION=1` / `VERSION=<脚本包>` / `CAP=<ctl 命令名>`（从 grayrouter-ctl.sh 的 case 分支自动抓，新增命令不必再改客户端探针）。
- `grayrouter-ctl.sh`：新增只读 `caps`。
- `grayrouter-time.sh`：支持 `/etc/grayrouter/time.conf`（`GR_TIME_SOURCES="https://... https://..."` 覆盖默认 baidu/qq/aliyun 三源）。
- 客户端 1.53.3：能力探测改走 `ctl caps`（旧包回退 SSH grep 探针）；`AppConfig.autoConnect`（config.json 的 `autoConnect` + 连接页「启动时自动连接」开关）。
- `package-files.txt` 加 `bin/grayrouter-caps.sh`；`VERSION` 1.53.2 → 1.53.3；重打 zip（sha256 `cb00905d97ab4e10101c406eb19d2bbc5db2a4287c6236932e120200bca4acb5`）；`test_release_contract.py` 1.53.3；`test-ctl-validate.sh` 加 caps 3 条 → 133/133。

## GrayRouter 脚本包 1.53.2 · 2026-12-22

### 新增：只读体检 / 日志查看（grayrouter-diagnose.sh + ctl diag / log-sources / log-tail）

- 新增 `bin/grayrouter-diagnose.sh`（**只读、不做网络请求**）：`report`（一键体检：版本/主机/内核/负载、连接与默认路由/DNS、grayrouter·ua3f 单元 is-active/is-enabled 与 failed 数、监听端口、nft 表与 UA3F tproxy 规则数、comp-list、时间同步、watch/ctl/audit 日志摘要）、`sources`（`file:<grayrouter-*.log>` 与 `unit:<单元>` 列表，`id|title|size|mtime`）、`tail <id>`（最后 200 行；file 用 tail，unit 用 journalctl，id 白名单 `^(file|unit):[A-Za-z0-9@._-]{1,64}$`）。
- `grayrouter-ctl.sh`：新增只读 `diag` / `log-sources` / `log-tail <id>` 白名单校验与分发（DEVCAP=1）。
- 客户端（1.53.2）：系统页底部新增「日志与诊断」卡——「一键体检」弹报告、「查看日志」右侧 SideSheet 选源看 tail；`readOnlyCommands` 加 `diag`/`log-sources`/`log-tail`；旧脚本包显示「需升级脚本包」。
- `package-files.txt` 加 `bin/grayrouter-diagnose.sh`；`VERSION` 1.53.1 → 1.53.2；重打 `Windowsfile/src/assets/GrayRouter.zip`（sha256 `5f7553a58014f66ce7cb5b752f9e1e8353f593939e4be91d0e766d171d6d4fe3`）；`tools/test_release_contract.py` 常量同步 1.53.2；`tools/test-ctl-validate.sh` 加 diag/log-* 11 条 → 130/130。
- 真机（2026-12-22）：`script-update` 1.53.2；`diag` / `log-sources` / `log-tail file:grayrouter-watch.log` / `log-tail unit:grayrouter-watch.service` 正常；只读体检不影响上网。

## GrayRouter 脚本包 1.53.1 · 2026-12-22

### 对时（HTTPS Date，UDP 123 被封）+ 快照保留分目录

- 校园网实测 UDP 123 全超时（chrony 8 个源 reach=0）→ 新增 `bin/grayrouter-time.sh`：`status`（只读：SYNC/OFFSET/SOURCE/NOW/LAST）、`sync`（取 `https://www.baidu.com` / `www.qq.com` / `www.aliyun.com` 的 HTTPS `Date:` 头 → 偏差 ≥1s 才 `date -s` → `hwclock -w`）、`setup`（写 `grayrouter-time.service` + `.timer`：OnBootSec=2min、OnUnitActiveSec=1h，enable --now）。只发 HTTPS GET，**不碰 netplan / NetworkManager / nft / 路由 / DNS**。
- `grayrouter-ctl.sh`：新增 `time-status`（只读）/ `time-sync` / `time-setup`（写）白名单 + 分发（DEVCAP=1）。
- `grayrouter-snapshot.sh`：`do_save` 的 KEEP=10 轮转**排除 `scripts-*`**（脚本快照归 scriptpack 管），并清掉对应 tar 已不在的孤儿 `scripts-*.tar.gz.version`。
- `lib/scriptpack.py`：`create_snapshot` 成功后 `_prune_script_snapshots(keep=4)`（脚本快照留最近 4 份 + 清孤儿 .version）。
- `package-files.txt` 加 `bin/grayrouter-time.sh`；`VERSION` 1.53.0 → 1.53.1；重打 `Windowsfile/src/assets/GrayRouter.zip`（sha256 `b1426895139aea88649463c259309028d43d2076f31e02e0323c049a8bf57219`）；`tools/test_release_contract.py` 常量同步 1.53.1；`tools/test-ctl-validate.sh` 加 time-* 6 条 → 119/119。
- 真机（2026-12-22）：`script-update` 1.53.1；`time-status` OFFSET=162 → `time-sync` 调整 162s → OFFSET=-1（与 PC 一致）；`time-setup` → timer active；`snapshot-save` 后孤儿 .version 清掉、`scripts-*` 仍保留；上网体检全过（三连接 activated、默认路由 eno1、ping 47ms、DNS、curl 200、failed 0）。

## GrayRouter 脚本包 1.53.0 · 2026-12-22

### 新增：组件分区后端 —— 组件列表 / 开启 / 关闭 / 重装 / 卸载 + 自定义组件清单

- 新增 `bin/grayrouter-components.sh`：
  - 只读：`list`（每组件一行 `GROUP=..|ID=..|NAME=..|STATE=..|INSTALLED=..|ENABLED=..|VER=..|CAN=..|CUSTOM=..|DESC=..`；有未完成事务时首行 `TXN=<id>|<op>|<phase>|<ts>|<backup>`）、`detail <id>`（UNIT / FILE / LAST）。
  - 写（root）：`enable|disable|reinstall|remove <id>`；固定兜底流程 `flock(comp.lock)` → `comp.txn` → `grayrouter-snapshot.sh save comp-<id>-<op>` → 组件备份（unit+文件 → `/var/lib/grayrouter/comp-backup/<id>-<ts>.tar.gz(.meta)`，每组件留 6 份）→ 执行 → 校验 → 失败自动回滚 → 清 txn；日志 `/var/log/grayrouter-components.log`。
  - 4 组 16 项：`base`（core、watch、wanfail、beacon、audit、traffic、sqm、opt、band、boot、limit、devices、lan2、usbnet）/ `auth`（深澜认证）/ `camo`（ua3f）/ `custom`（`/etc/grayrouter/components.d/<id>.json` + `/opt/grayrouter/components/<id>/`）。
  - CAN 策略：base 不可卸载、core 不可关闭（CAN 空）、usbnet 模板单元只可重装；auth / camo 可开关卸重装。
  - camo 关闭：`systemctl disable --now ua3f.service` + `ua3f-rules.sh clear`；开启：`enable --now` + `ua3f-rules.sh apply`。auth 关闭：写 `/etc/grayrouter/auth.off`（`grayrouter-auth.sh` 见到就拒绝：`认证组件已关闭`）。auth 卸载/重装按备份恢复 `~/bitsrun`、`~/Config.yaml`、`grayrouter-auth.sh` 与 `/usr/local/bin` 软链（原属主）。
  - 自定义清单校验：id `^[a-z][a-z0-9-]{1,31}$`；`*_cmd` 必须在 `/opt/grayrouter/components/<id>/` 下、普通文件、root 所有、非软链；`status_cmd` 输出 K=V（INSTALLED/ENABLED/RUNNING）；坏 JSON 显示 broken 不可操作。
- `grayrouter-ctl.sh`：新增 `comp-list` / `comp-detail <id>`（只读）与 `comp-enable|comp-disable|comp-reinstall|comp-remove <id>`（`validate_request` 白名单 `^[a-z][a-z0-9-]{1,31}$`）；`comp-remove|comp-reinstall` 入「残留高危不自动重放」。
- `grayrouter-auth.sh`：开头检查 `/etc/grayrouter/auth.off`，存在则拒绝认证。
- `Ubuntuflie/docs/组件清单规范.md`：自定义组件清单字段 + status_cmd 约定 + 模板脚本。
- `package-files.txt` 加 `bin/grayrouter-components.sh`；`VERSION` 1.52.3 → 1.53.0；重打 `Windowsfile/src/assets/GrayRouter.zip`（sha256 `3cbb9acc7f66601202ea4a3315d3e1c8f8a50006f6c315481f5d25395e4b1038`）；`tools/test_release_contract.py` 常量同步 1.53.0。
- `tools/test-ctl-validate.sh` 加 comp-* 白名单 14 条 → 113/113 通过；`test_release_contract.py` 7/7 通过。
- 真机验证（2026-12-22）：`script-update` 1.52.3 → 1.53.0；`comp-list`（14 base + auth + camo 状态与 systemctl 一致）/ `comp-detail`；watch 关→stopped→开→running；camo 关（ua3f 停、ip rule 0x1c9 与 1080 监听消失）→开恢复；auth 关→auth.sh 拒绝→开；camo 卸载→文件/unit 消失→重装恢复（16.5MB 二进制、active、规则回来）；auth 卸载→重装（bitsrun 8.4MB、Config.yaml 600、auth.sh、软链按原属主恢复）。
- 客户端（Flutter）：导航新增「组件」页（总览/设备/无线/**组件**/系统/连接）——4 组卡片、状态点、细项展开（unit/文件/最近操作）、开启/关闭/重装/卸载（确认框带影响说明）；新一轮截图 `screenshots/08–15`。

## GrayRouter 脚本包 1.52.3 · 2026-12-21

### 修复：安全重启 NetworkManager（清孤儿 dnsmasq）+ 统一 4 处 NM 重启调用

- A3 实测 `sys-power net-restart` 后发现：`systemctl restart NetworkManager` 停 NM 时偶尔不回收 shared 连接的 dnsmasq（systemd 报 remains running after unit stopped），残留占 192.168.60.1:53 → 新 NM 的 dnsmasq 绑定失败 → LAN-USB activating/failed 死循环（需重启清掉）。
- 新增 `bin/grayrouter-nm-restart.sh`：stop NM → 清 `--conf-file=/dev/null` 的 dnsmasq 残留 → start NM。
- 统一 4 处 `systemctl restart NetworkManager` 调用改调它：`grayrouter-sys.sh`(net-restart)、`grayrouter-snapshot.sh`(硬恢复)、`grayrouter-watch.sh`(自愈升级)、`grayrouter-panic.sh`(L3)。
- `package-files.txt` 加新脚本；`VERSION` 1.52.2 → 1.52.3；重打 zip（sha256 `a3bdcae01b87d5956014b004a11cd038308f6832169726b8d6f9a09fe64f2a9c`）；`tools/test_release_contract.py` 常量同步。

## GrayRouter 脚本包 1.52.2 · 2026-12-21

### 修复：静态租约备注非 ASCII 导致 dnsmasq 解析失败、shared 连接起不来

- A3 真机实测 `lease-set … 192.168.60.230 验收测试` 后 `lease-apply`：dnsmasq 报 `bad DHCP host name` / `Configuration problem (1)` → `LAN-USB`（shared）从 activated → failed 循环 → 管理口断约 2 分钟；`lease-del` 后恢复。
- `bin/grayrouter-lease.sh`：`do_set` 备注先按主机名字符清洗（`LC_ALL=C tr -c 'A-Za-z0-9._-' '-'`，去首尾，≤32）；清洗后为空就写 `dhcp-host=MAC,IP` 不带名字。`do_set` 写盘前、`do_apply` 重启前各跑 `dnsmasq --test -C <conf>`，不过就不动连接（三段式提示）。
- `do_apply`：只重启租约 IP 所在网段对应的 shared 连接；`activating` 时不再叠加 `up`；等待 7s → 20s；失败三段式。
- `Ubuntuflie/VERSION` 1.52.1 → 1.52.2；重打 `Windowsfile/src/assets/GrayRouter.zip`（sha256 `c011647bd6f88a5eab075c3b268068e0523b6e5fa9d9a2597a453b943045d05c`）；`tools/test_release_contract.py` 常量同步 1.52.2。

