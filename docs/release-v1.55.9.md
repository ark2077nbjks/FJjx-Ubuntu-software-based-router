# Ubuntu Soft Router 1.55.9 · 客户端 + 脚本包 1.59.2（QQBot 登录稳定性修复：探测不再限流、切号对齐自动登录、面板密码自动托管）（2026-12-27）

在 `v1.55.8` 基础上修 QQBot 三处真实问题：状态轮询每次重登 NapCat 触发限流导致「有时检测到有时检测不到」；切号后 `webui.json.autoLoginAccount` 仍是旧 QQ，下一次重启卡在旧账号登录失效；AstrBot 面板初始密码丢失后无法自动登录。客户端新增页内二维码与面板密码一键复制（需脚本包 1.59.2+）。

## 下载

| 文件 | 说明 |
|---|---|
| `UbuntuSoftRouter-1.55.9-windows-x64.zip` | 客户端 1.55.9（GitHub 流水线构建，白名单打包不含本机配置）；解压后双击 `ubuntu_soft_router.exe`；13,560,306 B，sha256 `5c6bd9ea33991ae97cca0b6faa616c39989d0ce355587e4d03d82ad6f274fc74` |
| `GrayRouter-1.59.2.zip` | 脚本包 1.59.2（已签名；`GrayRouter-1.59.2/SHA256SUMS`，Ed25519 k1；另托管在预发布 `scriptpack-v1.59.2`；6,663,934 B，sha256 `1c33974027743f35c73de3e87f0113d570e0d8241fa5b39df891aeccd53f641d`） |
| `SHA256SUMS` | 客户端与脚本包 zip 的 SHA256 |

- 客户端 zip 不含本机配置（`config.json` / `known_hosts.json` / `window.json` / `speedtest_custom.json` 不含，首次运行生成）。
- 脚本包 1.59.2 已签名并支持脚本更新验签/防降级；升级前自动快照，可用系统页「回滚上一版」或 `grayrouter-ctl.sh script-rollback previous` 回到 1.59.1。

## 根因与修复（1.55.8 → 1.55.9 / 1.59.2）

- **检测时有时无**：旧版每次 `qqbot-status` 都调用 `/api/auth/login` 取新凭证；NapCat `loginRate: 10` 窗口内很快触发 HTTP 200 `{"code":-1,"message":"login rate limit"}`，旧版把缺少凭证误标为「已开启两步验证」并返回 `available=false`，窗口滑过后又恢复。1.59.2 改为按配置目录+端口+token 散列缓存凭证（`napcat-auth.json`，root 0600，TTL 600 秒），轮询复用凭证查状态；缓存凭证失效（HTTP 200 + `code:-1`）才自动重登一次；`login rate limit`、HTTP 429/403/503 及任意登录失败都进入 15 秒冷却，限流时回退最近 90 秒内有效快照（`stale=true`）并提示「NapCat 登录接口繁忙，稍后自动重试」，不再误报两步验证。
- **切号后登录失效**：旧版只迁移 `onebot11_<QQ>.json`，没有更新 NapCat `webui.json.autoLoginAccount`；重启时 NapCat 仍快速登录旧 QQ 并报「登录态已失效，请重新登录」停在扫码页。1.59.2 新增 `set_auto_login` 原子写入并备份 `webui.json.autoLoginAccount`；`put_entry`/`migrate_entry` 真检测差异（无变化不写盘不备份）；仅当 NapCat 配置迁移有变化或 NapCat 未运行时才重启，同号接入/只补 autoLogin 不误杀当前会话；失败路径回滚 onebot 与 webui 文件。
- **AstrBot 面板密码**：1.59.2 新增 `generate_panel_password` / `panel_info` / `set_panel_password`（24 位含大小写与数字；写 `pbkdf2_sha256$600000$<salt>$<digest>` 主口令与旧版 MD5 兼容值，`password_storage_upgraded=true`、`password_change_required=false`，保留 `onboarding_pending`）；仅在「无托管密码，且面板无密码或 `password_change_required=true`」时于 `onebot-connect` 合并到同一次停/写/启动事务中生成，成功后明文只存 root 0600 `secrets.json` 的 `panelAuth`；面板已由主人自设密码时不覆盖。状态返回 `panelAuth{username,password,managed}`，仅配置摘要仍匹配时给出明文密码。
- **客户端 QQBot 页**：等待扫码时用 `qr_flutter` 本地渲染二维码（随 3 秒状态轮询自动换新，过期后 NapCat 返回新 `qrUrl` 即自动刷新），扫码后显示「已扫码，请在手机上确认」；浏览器打开扫码页降级为辅助按钮（打开失败时保留复制的地址，不再覆盖面板密码）；接入成功后 20 秒恢复期显示「正在恢复登录 QQ …」并暂停自动重连判定；AstrBot 面板按钮显示账号提示，点击先打开面板，成功后复制面板密码并提示（使用 `panelAuth` 托管有效时；旧脚本包/主人改密后自动退回普通按钮）。

## 真机验收（192.168.60.1，2026-12-27）

- 脚本包 1.59.2 已部署：`script-update preview` 列出 `astrbot_driver.py`/`backends.py`/`cli.py`/`napcat.py`/`VERSION`，`apply --dry-run` 生成升级前快照 `scripts-20261227_090058_pre-update-1798362058563104078.tar.gz`；审查加固后同版本覆盖更新（第二次快照 `scripts-20261227_091414_pre-update-1798362854101451166.tar.gz`）；真机 `/var/lib/grayrouter/VERSION` = 1.59.2，4 个 Python 文件 sha256 与本地一致（napcat `ea8ec624…`、backends `d23f171e…`、astrbot_driver `a78a46e2…`、cli `d77f1a45…`）。
- 连续探测实测：最终版部署后以约 3.7 秒/次连续 61 次（17:14:46–17:18:34，约 3 分 48 秒）调用 `qqbot-status`，61/61 `available=true`、`stale=false`、`timeout=0`、`qrUrl` 均存在；`/var/lib/grayrouter/qqbot/napcat-auth.json` 为 root:root 0600。
- 经主人确认只重启 AstrBot 一次：`qqbot-onebot-connect astrbot` 返回 `ok=true`、`adapterChanged=false`、`migratedEntries=0`、`autoLoginChanged=true`、`napcatRestarted=false`、`backup=webui.json.bak_qqbot_20261227-173718`；`webui.json.autoLoginAccount` 已回读为 `3908995825`；`secrets.json` root:root 0600。
- 面板密码实测：状态 `panelAuth{username:astrbot, managed:true}`，密码长度 24；AstrBot 容器内回读 `password_storage_upgraded=true`、`password_change_required=false`、`onboarding_pending=true`、存在 `pbkdf2_password` 与 `password`；用状态里的密码调用 `POST http://127.0.0.1:6185/api/auth/login` 返回 HTTP 200 且 `data.token` 非空；AstrBot WebUI 200。
- NapCat 未被重启：`login.available=true`、`isLogin=false`、`phase=waiting_qrcode`、`qrAccepted=false`、`stale=false`，二维码持续可读；页面内二维码待扫码验证。

## 验证

- `flutter analyze` 0 issues；`flutter test --no-pub` 93/93 通过（新增二维码面板语义/扫码确认文案用例）；`flutter build windows --release` 成功；`tools/pack_ubuntu_client.py` 本机构建白名单打包 25 项（24 个文件，无运行期配置）、13,279,752 B、sha256 `8d3efada80626ce97c51ca46ebf79cc576e1589fc1e3ac58517a1d8bf296da00`；GitHub 流水线构建的 Release 资产为 13,560,306 B、sha256 `5c6bd9ea33991ae97cca0b6faa616c39989d0ce355587e4d03d82ad6f274fc74`（流水线机器与本地工具链的输出字节差异，以 Release/SHA256SUMS 为准）。
- `tools/test-qqbot.sh` 通过：新增凭证缓存/失效重登/限流回退与冷却/qrAccepted、`put_entry`/`migrate_entry` 无变化、`set_auto_login` 备份回滚、AstrBot 密码格式（PBKDF2/MD5 校验）与 secrets 保留、面板托管/主人自设密码不覆盖用例。
- `tools/test-ctl-validate.sh`：200 passed / 8 failed（8 条为既有 Windows Git Bash 资源类旧用例，与本次未改 ctl 无关；需临时 PATH 提供 `python3` 包装才能跑出该基线）。
- `python tools/check_versions.py --line ubuntu --tag v1.55.9` 通过；签名包 `GrayRouter-1.59.2.zip` 通过 `sign_release.py verify` 与 `prepare_router_candidate.py --validate`。
- 只读审查：客户端与后端由 `qwen3.8-27b` 完成只读审查（当时 provider 可用模型：`glm-5.3` 子审查两次未产出最终结论，`kimi-k2.6` 未在当前会话授权）。已修客户端：二维码仅在等待扫码状态渲染、面板打开失败不再覆盖密码、测试断言改用 `semanticsLabel` 且 `findsOneWidget`；已修后端：AstrBot 面板已有主人自设密码时不覆盖、HTTP 429/403/503 与任意失败登录进入冷却、stale 保留当前错误；对『已扫码时手动重连』确认后端快速路径不重启 NapCat，故保留按钮可用。

## 发布记录（2026-12-27）

- GitHub Release `v1.55.9`（Latest，tag `v1.55.9`，提交 `18e5a25`；Release 流水线 run [`52090751176`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/actions/runs/52090751176) success；Ubuntu Client CI run [`52090657873`](https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/actions/runs/52090657873) success）：https://github.com/ark2077nbjks/FJjx-Ubuntu-software-based-router/releases/tag/v1.55.9
- 预发布 `scriptpack-v1.59.2`（tag 同提交 `18e5a25`，资产 `GrayRouter-1.59.2.zip` 6,663,934 B sha256 `1c33974027743f35c73de3e87f0113d570e0d8241fa5b39df891aeccd53f641d`，与 Release 资产同哈希）。
- Release 资产（API 回读）：`UbuntuSoftRouter-1.55.9-windows-x64.zip` 13,560,306 B sha256 `5c6bd9ea33991ae97cca0b6faa616c39989d0ce355587e4d03d82ad6f274fc74`、`GrayRouter-1.59.2.zip` 6,663,934 B sha256 `1c33974027743f35c73de3e87f0113d570e0d8241fa5b39df891aeccd53f641d`、`SHA256SUMS` 196 B（两行与上述一致）、`release-v1.55.9.md`（与本记录同步）。
- 远端下载验证（`gh release download v1.55.9`）：客户端 zip 13,560,306 B sha256 `5c6bd9ea33991ae97cca0b6faa616c39989d0ce355587e4d03d82ad6f274fc74`、脚本包 zip 6,663,934 B sha256 `1c33974027743f35c73de3e87f0113d570e0d8241fa5b39df891aeccd53f641d`、`SHA256SUMS` 均与 GitHub API digest/清单一致；客户端 zip 解压 24 个文件（白名单清单 25 项含顶层目录），无 `config.json`/`known_hosts.json`/`window.json`/`speedtest_custom.json`；全文件含 exe 字节扫描未出现 `adminzyfy`/`D:\Users`/`C:\Users`/`E:\Ai`/`dsh-3agent`/QQ 号 `3908995825`/`3033363202`；`zy-star` 与 `192.168.60.1` 仅命中 `data/app.so` 中内置默认主机地址与目录示例常量（`lib/core/config.dart`、`lib/core/docker.dart`、`lib/ui/pages/docker_page.dart`），exe 本身 0 命中；脚本包 147 个文件同样无本机路径/用户名/QQ 号（仅 `192.168.60.1` 为产品默认路由 IP 常量）。
- Release note 附件 `release-v1.55.9.md` 已同步为本记录版本（`gh release edit` + `gh release upload --clobber`）。

## 已知限制与待主人

- NapCat 当前仍停在扫码等待（`isLogin=false / waiting_qrcode`）：请安装客户端 1.55.9 后打开 QQBot 页，直接用页内二维码或「打不开二维码？用浏览器登录」用手机 QQ 扫码；登录后页面自动完成接入。
- 名单当前为空（管理员未设置）：请在 QQBot 页填自己的管理员 QQ 号并保存（会重启 AstrBot 一次）。
- 模型服务商/API Key 仍在 AstrBot 管理面板配置；面板账号 `astrbot`，在 QQBot 页点「模型/高级设置（自动复制密码）」后会复制密码并打开面板；`onboarding_pending=true` 按方案保留，如果 AstrBot 仍弹引导页，按提示完成模型配置即可。
- 客户端 QQBot 页目视/点击验收待主人完成（本地 Windows release 构建成功；旧版窗口在构建前已友好关闭，新版未自动弹出）。
