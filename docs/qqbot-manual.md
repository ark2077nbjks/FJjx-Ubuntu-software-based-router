# QQBot 后端管理与网页手动操作手册

> 适用：Ubuntu 线 GrayRouter 脚本包 **1.59.2**（QQBot 后端需 1.59.1+）、AstrBot 4.30.5、NapCat WebUI。更新：2026-12-29。
> 背景：2026-12-29 起 Ubuntu Soft Router **客户端移除了 QQBot 管理页**（客户端 8 页：总览 / 设备 / 无线 / 组件 / 系统 / 测速 / Docker / 连接）；**后端 `Ubuntuflie/` 的 QQBot 能力、AstrBot/NapCat 容器、数据、名单、备份全部保留**。以后用 AI（SSH + ctl 队列）或本手册的网页步骤管理 QQBot。
> 约定：`<ROUTER_IP>` 为路由器内网地址（示例用 192.168.60.1）；`<LINUX_USER>` 为面板 SSH 账号；实例名默认 `astrbot`。**下文输出里的明文 `panelAuth.password` 与 `napcat.webui.token` 等同密码，贴日志/截图前先打码。**

## 0. 速查

| 入口 | 地址 / 命令 | 说明 |
|---|---|---|
| AI 管理（推荐，免 sudo） | ctl 请求队列 `/run/grayrouter/request` → `/run/grayrouter/res/<rid>.json` | 面板账号可写；命令前缀 `qqbot-*`；下文 §1 |
| AI 拉镜像（例外） | 面板账号直连 `/opt/grayrouter/bin/grayrouter-qqbot.sh pull-image astrbot v4.30.5` | 不进 ctl 队列，最长约 10 分钟；本地已有镜像会自动跳过 |
| root 直连脚本 | `sudo /opt/grayrouter/bin/grayrouter-qqbot.sh <子命令> ...` | 需 root / 交互 sudo 密码；见 §1.4 |
| AstrBot 网页（人工） | `http://<ROUTER_IP>:6185/` | 端口/路径以 `status` 的 `webuiPort`/`webuiUrlPath` 为准；§2 |
| NapCat 网页（人工，扫码/切号） | `http://<ROUTER_IP>:6099/webui/`（有 token 时加 `?token=...`） | 端口/路径/token 以 `status` 的 `napcat.webui` 为准；§3 |
| 版本确认 | `/opt/grayrouter/bin/grayrouter-qqbot.sh --version` | 当前 1.59.2（面板账号可只读执行） |

> 脚本包版本要求：QQBot 后端与 14 条 ctl 命令需 **1.59.1+**；从 ≤1.58.0 升 1.59.0 需连续执行两遍脚本更新（首遍只换脚本本体，第二遍铺 `lib/qqbot` 与清单）。本手册对应 1.59.2。

## 1. AI 管理（推荐路径）

### 1.1 先弄清楚 ctl 队列，不要把它当命令行

`/opt/grayrouter/bin/grayrouter-ctl.sh` **没有参数直调入口**：它是由 systemd path 单元触发的队列处理脚本，读请求文件、把结果写到结果目录（客户端旧 QQBot 页和本手册的 AI 方式都走这个队列）。root 执行请求，面板账号（属于 `zy-star` 组）有权限读写 `/run/grayrouter`。

- 请求文件：`/run/grayrouter/request`，一行，格式 `<rid> <ctl 命令> [参数…]`。
- `rid` 必须匹配 `^[A-Za-z0-9_-]{1,40}$`（例如 `ai<毫秒时间戳>` 或随机 hex），不含空格。
- **同一时间只发一条**：request 是单槽文件，连续写两条会覆盖前一条，前一条的结果文件不会出现。
- 结果文件：`/run/grayrouter/res/<rid>.json`；只保留最近约 40 个，读取后请自己保存需要的摘要。
- **校验失败没有结果文件**：`validate_request` 不通过时只在 `/var/log/grayrouter-ctl.log` 记一行「拒绝请求：id=… cmd=…」，不会写 `res/<rid>.json`；因此等待必须设超时（30–60 秒），超时后先核对 `rid`/参数，再看 ctl 日志。
- 不认识的命令会写结果文件：`state=unknown, exit=64`，`msg` 为「不认识的命令」。
- 结果文件里 `state` 为 `running` 时是执行中的占位；要等到 `state` 变成 `done` / `error` / `unknown` 才算结束。
- 成功结束时 `res.msg` 是**字符串**，内容是 `grayrouter-qqbot.sh` 的 JSON 信封，需要**再 `json.loads` 一次**：`{schemaVersion, protocol, ok, code, msg, revision, data}`。判断 `ok` 与 `code`，不要只看 `exit=0`。
- 输出上限：脚本单行 JSON 上限 60 KB，`logs`/`diag`/`detail` 过长会截断；整体超限时 `data` 会变成 `{"truncated": true}`。遇到截断改用限定实例的 `qqbot-status astrbot`、`qqbot-diag astrbot`、`qqbot-backend-logs astrbot 120`。

### 1.2 可直接复制的 ctl 调用模板（Python）

在能 SSH 到路由器的电脑上执行（把 `CMD` 换成下表的命令；面板账号即可，无需 sudo）。本模板已按队列行为写：写请求 → 轮询终态（带超时）→ 二次解析 → 打印摘要。

```bash
ssh <LINUX_USER>@<ROUTER_IP> 'python3 -' <<'PY'
import json, re, time, pathlib
CMD = "qqbot-status astrbot"          # ← 改这里
RID = "ai%d" % int(time.time() * 1000)
assert re.fullmatch(r"[A-Za-z0-9_-]{1,40}", RID), "rid 不合法"
pathlib.Path("/run/grayrouter/request").write_text(f"{RID} {CMD}\n", encoding="utf-8")
res = pathlib.Path(f"/run/grayrouter/res/{RID}.json")
deadline = time.time() + 60
outer = None
while time.time() < deadline:
    if res.exists():
        try:
            outer = json.loads(res.read_text(encoding="utf-8"))
        except (json.JSONDecodeError, OSError):
            time.sleep(0.5)
            continue
        if outer.get("state") not in (None, "", "running"):
            break
    time.sleep(0.5)
else:
    raise SystemExit("超时：核对 rid/参数是否被 validate_request 拒绝（看 /var/log/grayrouter-ctl.log）；或 request 被并发覆盖")
print("ctl state:", outer.get("state"), "exit:", outer.get("exit"))
try:
    env = json.loads(outer.get("msg") or "")
except json.JSONDecodeError:
    env = None
if isinstance(env, dict):
    print("ok:", env.get("ok"), "code:", env.get("code"), "msg:", env.get("msg"))
    data = env.get("data")
    print("data keys:", sorted(data.keys()) if isinstance(data, dict) else type(data).__name__)
    print(json.dumps(data, ensure_ascii=False, indent=2))   # status 含明文密码/token，外发先打码
else:
    print("ctl msg:", str(outer.get("msg"))[:800])
PY
```

要点：`qqbot-status` 单次通常要几秒（NapCat 登录探测），不要把等待设成 1–2 秒；等待扫码时每 5–10 秒查一次即可，不要 1 秒一刷。

### 1.3 命令表（ctl ↔ 脚本子命令）与参数限制

脚本本体：`/opt/grayrouter/bin/grayrouter-qqbot.sh`（root 可直接调用；输入输出为同一 JSON 信封）。ctl 队列命令必须带 `qqbot-` 前缀：

| ctl 命令 | 参数（ctl 校验） | 脚本子命令 | 说明 |
|---|---|---|---|
| `qqbot-catalog` | 无 | `catalog` | 后端与清单能力 |
| `qqbot-status` | `[实例]`（可省略） | `status` | 状态、`panelAuth`、NapCat 信息；**只读** |
| `qqbot-backends` | 无 | `backends` | 已装后端列表 |
| `qqbot-diag` | `[实例]` | `diag` | 诊断；带实例含预检；**只读** |
| `qqbot-backend-logs` | `<实例> [行数]` | `logs` | 行数 ctl 校验为 1–3 位数字，脚本实际截到 10–300（建议 120） |
| `qqbot-backups` | `[实例]` | `backups` | 备份列表；**只读** |
| `qqbot-install` | `<base64url(JSON)>`，16–6000 字符、仅 `[A-Za-z0-9_-]` | `install` | 安装新实例；字段见下 |
| `qqbot-backend-control` | `<实例> <start\|stop\|restart>` | `control` | 启停/重启 AstrBot，会短暂断线 |
| `qqbot-backend-backup` | `<实例>` | `backup` | 备份；运行中会先短暂停 AstrBot，保留最近 5 份 |
| `qqbot-backend-restore` | `<实例> <备份文件名>` | `restore` | 文件名须为 `<实例>-YYYYMMDD-HHMMSS.tar.gz`；可能重启 AstrBot 与 NapCat |
| `qqbot-onebot-connect` | `<实例>` | `onebot-connect` | 迁移 NapCat 受管条目、对齐 autoLogin、配置 AstrBot 适配器；可能重启 AstrBot/NapCat |
| `qqbot-onebot-disconnect` | `<实例>` | `onebot-disconnect` | 断开受管条目并标记暂停；不退出 QQ 登录 |
| `qqbot-access-save` | `<实例> <base64url(JSON)>`，16–6000 字符、仅 `[A-Za-z0-9_-]` | `access-save` | 保存名单；可能重启 AstrBot 一次；字段见下 |
| `qqbot-backend-remove` | `<实例> [purge]` | `remove` | 默认保留数据/备份/secrets；带 `purge` 才删除 |

限制与模板：
- 实例名：`^[a-z][a-z0-9-]{1,23}$`（2–24 位，小写字母开头，字母数字连字符）。
- 备份名：`<实例>-YYYYMMDD-HHMMSS.tar.gz`；`restore` 只收基础文件名，不收路径。
- `remove` 第二个参数只能是字面量 `purge`。
- 参数带空格会被 ctl 按列拆词拒绝；b64url 参数必须**无 `=` 填充**、`+ /` 换成 `- _`，否则 ctl 校验直接拒绝且**不生成结果文件**。
- 生成 b64url（路由器或 Linux/git-bash 均可）：

```bash
printf '%s' '{"admins":["123456789"],"privateWhitelist":[],"groupWhitelist":["987654321"]}' \
  | base64 -w0 | tr '+/' '-_' | tr -d '=\n'; echo
```

- `install` 的 JSON 字段：`instanceId`（可省，默认 `astrbot`）、`imageTag`（默认 `v4.30.5`）、`webuiPort`（1024–65535，默认 6185）、`memoryMb`（256–8192，默认 1024）、`hostMode`（`shared`/`gateway`，默认 `shared`）。**安装前先拉镜像**（见 §1.4），并确认 6185 端口未被占用、磁盘可用 ≥3 GiB；实例已存在且设置不同会报 `E_CONFLICT`。
- `access-save` 的 JSON 只允许 3 个字段：`admins`（管理员 QQ 号）、`privateWhitelist`（允许私聊的 QQ 号）、`groupWhitelist`（允许的群号）；每个字段是字符串数组，每个号码为 4–15 位纯数字、每项最多 200 个；空数组表示该名单不限制；未知字段会报 `E_BAD_ARG`。保存时若配置有变化，脚本会备份并重启 AstrBot 一次使名单生效。

### 1.4 root 直连脚本与 `pull-image` 例外

- **直连脚本通常要 root**：面板账号直接运行 `/opt/grayrouter/bin/grayrouter-qqbot.sh status` 会因读取状态文件失败返回 `E_INTERNAL: PermissionError ... /var/lib/grayrouter/qqbot/state.json.bak`（1.59.2 真机实测）。该机面板账号 `sudo -n` 非交互会报 `sudo: interactive authentication is required`，所以 AI 自动化优先 §1.2 的 ctl 队列。
- 需要直连（例如脚本里有但 ctl 未暴露的动作）时，用交互终端输入 sudo 密码：

```bash
ssh -t <LINUX_USER>@<ROUTER_IP> 'sudo /opt/grayrouter/bin/grayrouter-qqbot.sh status astrbot'
```

- 少数读命令（如 `logs`）面板账号可直接读，但为统一行为建议全部走 ctl 队列。
- **`pull-image` 不进 ctl 队列**，由面板账号经 SSH 直连（旧客户端同样如此，超时 620 秒）：

```bash
ssh <LINUX_USER>@<ROUTER_IP> '/opt/grayrouter/bin/grayrouter-qqbot.sh pull-image astrbot v4.30.5'
```

主源超时 240 秒、备用源 360 秒；本地已有镜像会直接返回 `skipped=true`。

### 1.5 AI 操作顺序（照此执行）

1. **先只读**：`qqbot-status astrbot`（或模板）确认 `ok=true`、`data.instances[0]` 存在、`container.running`、`napcat.login.phase`、`onebot.connected`、`napcat.webui.port/path`、`webuiPort`。字段以实际返回为准，不在文档里假设。
2. **扫码/切号**：`napcat.login.phase=waiting_qrcode` 时让主人在 NapCat 网页（§3）扫码并确认；扫码成功后**再发一次 `qqbot-onebot-connect astrbot`**。若返回 `loggedIn=false`，按返回 `message` 提示主人扫码后再 `status` 核对；若 `E_NAPCAT_MULTI`（多个历史 QQ 且未登录/未绑定），先扫码再重试；`E_ONEBOT_UNREACHABLE` 时等几秒重试。该命令可能短暂停 AstrBot、迁移 NapCat 条目并重启 NapCat，提前告知主人会短暂断线。
3. **名单**：`qqbot-access-save astrbot <b64url>` 保存 `admins/privateWhitelist/groupWhitelist`；保存可能重启 AstrBot 一次。不要与网页同时改名单。
4. **模型/API Key/插件**：走 AstrBot 网页（§2）；**不要手改运行中容器的 `cmd_config.json`**（AstrBot 内存配置可能回写覆盖；后端修改前会先停容器）。
5. **大改前先备份**：`qqbot-backend-backup astrbot`（会短暂停 AstrBot），记下返回的备份文件名；恢复用 `qqbot-backend-restore astrbot <备份文件名>`（可能重启 AstrBot/NapCat）。
6. **删除谨慎**：`qqbot-backend-remove astrbot` 只删容器和 state 条目、保留数据/备份/secrets；`qqbot-backend-remove astrbot purge` 才清实例目录、全部备份和 secrets，不可恢复。AI 不要在未征得主人同意时 `purge` 或 `restore`。
7. **安全边界**：不要手删 AstrBot 里自动管理的 `grayrouter-onebot` 适配器或其 token；不要删 NapCat 里其它条目（如 `nb2`）；操作前后各做一次只读 `qqbot-status astrbot` 对比。

### 1.6 `status` 关键字段（给 AI 解析用）

- `data.instances[0].panelAuth`：`{username, password, managed}`。**只有 `managed=true` 时 `password` 才是脚本托管的明文密码**；`managed=false` 表示 secrets 里未保存托管密码或与当前配置摘要不一致（可能主人自设过密码），此时 `password` 为空、用自己设的口令。
- `data.instances[0].onebot`：`{configured, connected, confirmed, target, tokenSet, enabled, adapterReady, boundAccount, loginQq, targetAccount, networkAttached, adapter, preflight}` 等连接状态。
- `data.instances[0].container`：`{exists, running, status, ...}`；`webui`：`{reachable, httpCode, error, health, hint}`。
- `data.napcat.webui`：`{port, path, tokenSet, token, enable2FA}`；`data.napcat.login`：`{available, isLogin, qq, phase, error, qrAccepted, stale}`；`phase=waiting_qrcode` 即等待扫码。
- 不要手抄示例值：端口/路径/用户名以现场 `status` 为准。

## 2. AstrBot 网页（人工管理）

### 2.1 地址与账号

- 默认地址 `http://<ROUTER_IP>:6185/`（AstrBot manifest 默认端口 6185、路径 `/`，容器绑定 `0.0.0.0`）；实际值读 `status` 的 `webuiPort`/`webuiUrlPath`。同网段浏览器直接打开。
- 账号/密码以 `status` 的 `data.instances[0].panelAuth` 为准：`username` 通常为 `astrbot`；`managed=true` 时 `password` 是脚本托管的初始/当前强密码（1.59.2 首次接入时会自动生成并关闭强制改密）；`managed=false` 且 `password=""` 时用你在面板里自设的密码。不要照抄旧提示“初始密码见启动日志”。
- 取密码的只读命令（root 直连；交互 sudo）：

```bash
sudo /opt/grayrouter/bin/grayrouter-qqbot.sh status astrbot | python3 -c '
import sys, json
d = json.load(sys.stdin)
i = (d.get("data") or {}).get("instances", [{}])[0]
p = i.get("panelAuth") or {}
print("username:", p.get("username"), "managed:", p.get("managed"))
print("password:", p.get("password") if p.get("managed") else "(自设密码，status 不显示)")
'
```

AI 走 §1.2 的 ctl 模板同样能读到这些字段；**输出含明文密码，贴图/转述前打码**。

### 2.2 登录后做什么

- 配置模型服务商、API Key、模型、人格、插件、平台状态与日志：都在 AstrBot 网页完成。
- OneBot 平台适配器 `grayrouter-onebot`（aiocqhttp，默认指向 NapCat 的 OneBot 端口）由脚本自动管理：**不要删除，不要改其 token**。NapCat 的受管条目也由脚本管理（见 §3）。
- 聊天权限名单推荐用 AI 的 `qqbot-access-save`（§1.3）；若在网页改名单，避免与命令同时保存。
- 改完模型配置后可在网页测试对话；若页面进不去，看 §2.3。

### 2.3 进不去/忘记密码

- 先确认路由器在线、`status` 的 `container.running=true`、`webui.reachable=true`、`webui.httpCode` 正常；同机 `curl -s -o /dev/null -w '%{http_code}' http://<ROUTER_IP>:6185/` 期望 200。
- 跨网段/直连失败时可开 SSH 隧道：

```bash
ssh -N -L 6185:127.0.0.1:6185 <LINUX_USER>@<ROUTER_IP>
# 浏览器打开 http://127.0.0.1:6185/
```

- **忘记自设密码**（`managed=false`、`password=""`）：
  1. 若还能登录 AstrBot 网页，在账户设置中改密即可。
  2. 彻底忘记：在主人同意后执行「重置托管密码」——会短暂停 AstrBot 并重启。以下片段复用后端自己的 `set_panel_password` 与 `_save_panel_secret`，只改 `panelAuth`，保留 `onebotToken`，并做配置备份（root 执行）：

```bash
sudo python3 - <<'PY'
import sys
sys.path.insert(0, '/opt/grayrouter/lib/qqbot')
import astrbot_driver, backends, catalog
iid = 'astrbot'
manifest = catalog.get_manifest('astrbot')
pw = astrbot_driver.generate_panel_password()
st = {'user': '', 'hash': ''}
def edit(cfg):
    pr = astrbot_driver.set_panel_password(cfg, pw)
    st['user'], st['hash'] = pr['username'], pr['hash']
    return {'config': pr['config'], 'changed': pr['changed']}
with backends.locked():
    res = backends._edit_instance_config(iid, manifest, edit, ensure_running=True)
    backends._save_panel_secret(iid, st['user'] or 'astrbot', pw, st['hash'] or res.get('panelPasswordHash') or '')
print('new panel password:', pw, '(请及时保存，随后可用 status 查看 managed=true)')
PY
```

随后重新执行 `status astrbot`，`panelAuth.managed` 应回到 `true`，`password` 即新密码。

## 3. NapCat 网页（人工扫码与切号）

### 3.1 打开地址

- 基础地址 `http://<ROUTER_IP>:6099/webui/`（根路径 `/` 在真机会 301 跳到 `/webui/`；`/webui/` 返回 200）。端口/路径以 `status` 的 `data.napcat.webui.port` / `path` 为准。
- 有 token（`tokenSet=true`）时追加 `?token=<URL 编码后的 token>`；token 为空时不带参数。用下面片段从 `status` 生成准确地址（把 token 复制到占位处；token 含 `+ / =` 等字符必须编码）：

```python
from urllib.parse import urlencode
host, port, path = "<ROUTER_IP>", 6099, "/webui/"
token = "<从 status 的 data.napcat.webui.token 复制>"
print(f"http://{host}:{port}{path}" + ("?" + urlencode({"token": token}) if token else ""))
```

- `data.napcat.webui.enable2FA=true` 时登录需要输入动态验证码。**token 等同 WebUI 密码**，不要外传；两套面板都只在内网使用，不要映射到公网。
- 跨网段时用 SSH 隧道：

```bash
ssh -N -L 6099:127.0.0.1:6099 <LINUX_USER>@<ROUTER_IP>
# 浏览器打开 http://127.0.0.1:6099/webui/（有 token 时加 ?token=...）
```

### 3.2 扫码/切号标准流程

1. 先只读 `qqbot-status astrbot` 看 `napcat.login.phase` 与 `qq`（真机未扫码时通常是 `waiting_qrcode`）。
2. 打开 NapCat 网页，出现二维码用手机 QQ 扫码并确认登录；已登录要换号时在网页退出/切换到目标 QQ。若开启 2FA，按提示输入动态码。
3. 扫码成功后**必须让 AI 再跑一次 `qqbot-onebot-connect astrbot`**（或 root 直连 `onebot-connect astrbot`）。脚本会把受管条目迁移到当前登录 QQ 的 `onebot11_<QQ>.json`、保留 `nb2` 等其它条目、把目标 QQ 写入 `webui.json` 的 `autoLoginAccount`，并配置 AstrBot 适配器；期间可能短暂停 AstrBot、重启共享 NapCat（QQ 会短时断线），失败会自动回滚并报 `E_NAPCAT`/`E_ONEBOT_UNREACHABLE`。
4. 再查一次 `qqbot-status astrbot`：核对 `onebot.connected/confirmed`、`boundAccount` 与返回 `message/loggedIn/switched`。
5. 多历史 QQ 且未登录未绑定时 `onebot-connect` 会报 `E_NAPCAT_MULTI`：先完成扫码登录再 connect。
6. 只想暂停连接时用 `qqbot-onebot-disconnect astrbot`：脚本移除受管条目（必要时重启 NapCat）并设置 `autoPausedFor`，**不会退出 QQ 登录**；重新接入用 `qqbot-onebot-connect astrbot`。
7. **不要手删** AstrBot 的 `grayrouter-onebot` 适配器；**不要手删** NapCat 里其它条目（例如 `nb2`）。

## 4. 副作用与操作对照表

| 操作 | 是否停/重启 AstrBot | 是否重启 NapCat（QQ 短断） | 是否改配置/数据 | 备注 |
|---|---|---|---|---|
| `qqbot-status` / `diag` / `logs` / `backups` / `catalog` / `backends` | 否 | 否 | 只读 | `status` 通常 3–4 秒；不 1 秒一刷 |
| `qqbot-backend-control <iid> stop\|restart` | 是 | 否 | 否 | 启动用 `start` |
| `qqbot-install` | 新建并启动 | 否 | 新建实例目录/配置 | 先 `pull-image`；6185 空闲、磁盘 ≥3GiB；已存在配置不同 → `E_CONFLICT` |
| `qqbot-onebot-connect` | 配置有变化时停/启并备份回滚 | 受管条目/autoLogin 有变化或 NapCat 未运行时重启 | 改 AstrBot 适配器、NapCat 条目、`webui.json` | 可能让 QQ 短断；失败自动回滚 |
| `qqbot-onebot-disconnect` | 否 | 受管条目被移除时重启 | 移除受管条目、写 `autoPausedFor` | 不退出 QQ 登录 |
| `qqbot-access-save` | 配置有变化时备份并重启一次 | 否 | 写 AstrBot 名单配置 | 未知字段/格式错 → `E_BAD_ARG` |
| `qqbot-backend-backup` | 运行中先停后启 | 否 | 写备份包 | 保留最近 5 份；同一秒重名 → `E_CONFLICT` |
| `qqbot-backend-restore` | 停/启并校验启动 | 备份含 NapCat 配置且匹配当前账号时重启 | 还原 data/compose/meta/secret/NapCat 条目 | 备份名须是返回的 `<iid>-YYYYMMDD-HHMMSS.tar.gz` |
| `qqbot-backend-remove` | 容器被移除 | 断开 NapCat 网络 | 删 state 条目；保留实例目录/备份/secrets | 加 `purge`：连实例目录、该实例全部备份、secrets 一起删除，不可恢复 |
| `pull-image`（直连，不走 ctl） | 否 | 否 | 拉镜像 | 主源 240s、备用 360s，已存在跳过 |

## 5. 故障速查（错误码与处理）

| 现象 / code | 含义 / 处理 |
|---|---|
| ctl 等待超时、没有 `res/<rid>.json` | 很可能 `validate_request` 拒绝（看 `/var/log/grayrouter-ctl.log`「拒绝请求」）：检查 `rid` 是否 ≤40 位 `[A-Za-z0-9_-]`、参数是否多词、b64url 是否带 `=`/空格；也可能 request 被并发覆盖。重新取新 rid 再发。 |
| `state=unknown, exit=64` | ctl 不认识的命令名；对照 §1.3 表（必须 `qqbot-` 前缀）。 |
| 非 root 直调报 `E_INTERNAL ... PermissionError ... state.json.bak` | 面板账号直连脚本的权限问题；改走 ctl 队列（推荐）或 `ssh -t` 交互 sudo；`sudo -n` 在该机常不可用。 |
| `E_BAD_ARG` | 参数/JSON/base64url/名单格式错（4–15 位纯数字、每项 ≤200、未知字段、实例名或 tag 非法）。 |
| `E_CONFLICT` / `E_PORT_CONFLICT` / `E_IMAGE` / `E_DISK` | 实例已存在且配置不同 / 6185 被占 / 镜像未拉取 / 磁盘不足 3 GiB；分别核对现状、换端口、先 `pull-image`、清空间。 |
| `E_NAPCAT_MULTI` / `E_ONEBOT_UNREACHABLE` / `E_NAPCAT` | 多个历史 QQ 先扫码 / AstrBot 未就绪等几秒重试并看 `diag` / NapCat 重启失败（脚本已回滚，看日志后重试）。 |
| `E_NOT_FOUND` / `E_COMPOSE` / `E_DOCKER` / `E_TIMEOUT` / `E_MANIFEST` / `E_NETWORK` / `E_SECRET` / `E_STATE` / `E_STATE_VERSION` | 实例/容器/备份不存在、Compose/Docker/超时、清单/网络/密钥/状态版本类错误；先用 `qqbot-diag astrbot`、`qqbot-backend-logs astrbot 120` 只读排查。 |
| `E_INTERNAL` | 内部错误；先确认是否 root/队列路径正确、返回是否截断；看 logs/diag 与 `/var/log/grayrouter-ctl.log`。 |
| `data.truncated=true` 或日志被截 | 单行 JSON 超 60 KB 触发截断；改用限定实例/更少日志行数（如 `qqbot-backend-logs astrbot 120`）。 |
| 网页 6185/6099 打不开 | 确认同网段、容器运行、`webui.reachable`；NapCat 用 `/webui/`（根路径会 301）；必要时用 §2.3/§3.1 的 SSH 隧道。 |
| AstrBot 密码为空 / `managed=false` | secrets 无托管密码或摘要失配；用自设密码，忘记则按 §2.3 重置；不要删平台适配器/token。 |

## 6. 给未来 AI 的一页摘要

1. 先只读：用 §1.2 模板发 `qqbot-status astrbot`，看 `ok` 与 `data.instances[0]` 的关键字段；输出里的明文密码/token 只用于登录，外发先打码。
2. 写操作前先说明副作用（可能重启 AstrBot / 重启 NapCat 导致 QQ 短断线 / 停 AstrBot 备份 / 删除数据仅 `purge`）；有疑问先备份。
3. 扫码成功不等于接好：必须再跑一次 `qqbot-onebot-connect astrbot`，然后 `status` 核对；多账号先扫码；失败按错误码处理，不连续重发。
4. 名单用 `qqbot-access-save`；模型/API Key/插件让主人走 AstrBot 网页；不手改运行中配置；不手删 `grayrouter-onebot` / `nb2`。
5. `res.msg` 是字符串要二次 `json.loads`；`validate_request` 拒绝不产生 res 文件（看 ctl 日志）；`pull-image` 是面板账号直连、不进 ctl；`remove` 默认保留数据，`purge` 才清空。
6. 脚本包版本用 `--version` 确认（当前 1.59.2，需 1.59.1+）；本手册与 `UbuntuClient/README.md`、`docs/README.md` 互链。
