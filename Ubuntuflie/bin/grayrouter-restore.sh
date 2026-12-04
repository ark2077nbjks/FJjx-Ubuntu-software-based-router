#!/bin/bash
# ============================================================
#  grayrouter-restore.sh —— 从备份包恢复配置
#
#  用法：grayrouter-restore.sh <备份包.tar.gz>
#
#  安全设计：
#   1. 只接受白名单路径（etc-grayrouter/、dnsmasq-shared.d/、connections/、meta/）
#      包里有任何别的路径 → 整包拒绝，不解包
#   2. 含 .. 的路径直接拒绝（防目录穿越）
#   3. 恢复前自动把当前配置再备份一份（pre-restore）
#   4. 恢复后跑自检：SQM 服务 + 整形状态 + 网卡清单
#
#  回滚：恢复前的备份包路径会打印出来，再恢复它即回到原状
# ============================================================
set -uo pipefail

SCRIPT_PATH=$(readlink -f -- "${BASH_SOURCE[0]}")
SCRIPT_DIR=$(cd -- "$(dirname -- "$SCRIPT_PATH")" && pwd)
. "$SCRIPT_DIR/grayrouter-backup-paths.sh"
ROOT=${GR_RESTORE_ROOT:-}
SRC=${1:-}
LOG=${GR_RESTORE_LOG:-/var/log/grayrouter-restore.log}
log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$LOG" 2>/dev/null || true; }

HARDEN_SCRIPT=/usr/local/bin/grayrouter-harden.sh
UNHARDEN_SCRIPT=/usr/local/bin/grayrouter-unharden.sh
if [ -n "${GR_HARDEN_SCRIPT:-}" ]; then HARDEN_SCRIPT=$GR_HARDEN_SCRIPT; fi
if [ -n "${GR_UNHARDEN_SCRIPT:-}" ]; then UNHARDEN_SCRIPT=$GR_UNHARDEN_SCRIPT; fi

parse_intent() {
  local intent="$TMP/intent.valid.json" report="$TMP/intent.report"
  if [ ! -f "$TMP/intent.json" ]; then
    echo "旧备份，加固和 UA3F 需手动重设"
    return 0
  fi
  python3 - "$TMP/intent.json" "$intent" > "$report" <<'PY'
import json
import re
import sys

source_path, output_path = sys.argv[1:]
try:
    with open(source_path, encoding="utf-8") as stream:
        source = json.load(stream)
except (OSError, json.JSONDecodeError):
    source = None

valid = {}
if not isinstance(source, dict) or type(source.get("version")) is not int:
    print("__skip_intent__")
    print("intent.json 格式无效，跳过意图区域")
elif source["version"] != 1:
    print("__skip_intent__")
    print(f"intent.json 版本不支持（{source['version']}），跳过意图区域")
else:
    if type(source.get("harden")) is bool:
        valid["harden"] = source["harden"]
    elif "harden" in source:
        print("意图 harden 类型无效，跳过该项")

    mode = source.get("boot_mode")
    if mode in ("router", "hotspot"):
        valid["boot_mode"] = mode
    elif mode is not None:
        print("意图 boot_mode 值无效，跳过该项")

    ua3f = source.get("ua3f")
    if isinstance(ua3f, dict):
        valid_ua3f = {}
        agent = ua3f.get("user-agent")
        if isinstance(agent, str) and agent and agent.isascii() and all(32 <= ord(char) <= 126 for char in agent):
            valid_ua3f["user-agent"] = agent
        elif "user-agent" in ua3f:
            print("意图 UA3F user-agent 类型或范围无效，跳过该项")
        if type(ua3f.get("ipid")) is bool:
            valid_ua3f["ipid"] = ua3f["ipid"]
        elif "ipid" in ua3f:
            print("意图 UA3F ipid 类型无效，跳过该项")
        nested = ua3f.get("l3-rewrite")
        if isinstance(nested, dict) and type(nested.get("ipid")) is bool:
            valid_ua3f["l3-rewrite.ipid"] = nested["ipid"]
        elif isinstance(nested, dict) and "ipid" in nested:
            print("意图 UA3F l3-rewrite.ipid 类型无效，跳过该项")
        elif "l3-rewrite" in ua3f:
            print("意图 UA3F l3-rewrite 结构无效，跳过该项")
        if isinstance(nested, dict):
            for extra in set(nested) - {"ipid"}:
                print(f"意图 UA3F l3-rewrite 字段不在白名单，跳过：{extra}")
        for extra in set(ua3f) - {"user-agent", "ipid", "l3-rewrite"}:
            print(f"意图 UA3F 字段不在白名单，跳过：{extra}")
        if valid_ua3f:
            valid["ua3f"] = valid_ua3f
    elif "ua3f" in source:
        print("意图 UA3F 结构无效，跳过该项")

    devices = source.get("devices")
    if isinstance(devices, list):
        valid_devices = []
        seen = set()
        for index, device in enumerate(devices):
            if not isinstance(device, dict):
                print(f"意图 devices[{index}] 结构无效，跳过该项")
                continue
            extra = set(device) - {"mac", "name", "blocked"}
            if extra:
                print(f"意图 devices[{index}] 字段不在白名单，跳过该项：{','.join(sorted(extra))}")
                continue
            mac = device.get("mac")
            name = device.get("name", "")
            blocked = device.get("blocked")
            if not isinstance(mac, str) or not re.fullmatch(r"(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}", mac):
                print(f"意图 devices[{index}] MAC 无效，跳过该项")
                continue
            mac = mac.lower()
            if mac in seen:
                print(f"意图 devices[{index}] MAC 重复，跳过该项")
                continue
            if not isinstance(name, str) or type(blocked) is not bool:
                print(f"意图 devices[{index}] 字段类型或范围无效，跳过该项")
                continue
            seen.add(mac)
            valid_devices.append({"mac": mac, "name": name, "blocked": blocked})
        valid["devices"] = valid_devices
    elif "devices" in source:
        print("意图 devices 结构无效，跳过该项")
    for extra in set(source) - {"version", "harden", "boot_mode", "ua3f", "devices"}:
        print(f"intent.json 字段不在白名单，跳过：{extra}")

with open(output_path, "w", encoding="utf-8") as stream:
    json.dump(valid, stream, ensure_ascii=True, separators=(",", ":"))
PY
  sed '/^__skip_intent__$/d; s/^/! /' "$report"
}

ua3f_template() {
  if [ -n "${GR_UA3F_TEMPLATE:-}" ]; then
    printf '%s\n' "$GR_UA3F_TEMPLATE"
  elif [ -f "$SCRIPT_DIR/../etc/ua3f.yaml" ]; then
    printf '%s\n' "$SCRIPT_DIR/../etc/ua3f.yaml"
  else
    printf '%s\n' /opt/grayrouter/etc/ua3f.yaml
  fi
}

apply_intent() {
  local valid="$TMP/intent.valid.json" report="$TMP/intent.report" template output harden
  [ -f "$TMP/intent.json" ] || { parse_intent; return 0; }
  parse_intent
  if grep -q '^__skip_intent__$' "$report"; then return 0; fi

  python3 - "$valid" "$TMP" <<'PY'
import json
import sys
from pathlib import Path

data = json.load(open(sys.argv[1], encoding="utf-8"))
root = Path(sys.argv[2])
if "boot_mode" in data:
    (root / "boot-mode").write_text(data["boot_mode"] + "\n", encoding="utf-8")
if "devices" in data:
    devices = {item["mac"]: {"name": item["name"], "blocked": item["blocked"]} for item in data["devices"]}
    (root / "devices.json").write_text(json.dumps({"devices": devices}, ensure_ascii=True, separators=(",", ":")) + "\n", encoding="utf-8")
PY

  local name target
  for name in boot-mode devices.json; do
    [ -f "$TMP/$name" ] || continue
    target="$ROOT/etc/grayrouter/$name"
    mkdir -p "$(dirname "$target")"
    if [ -f "$target" ]; then cp -a "$target" "$target.bak_还原_$(date '+%Y%m%d-%H%M%S')"; fi
    cp "$TMP/$name" "$target" && chmod 644 "$target" || echo "! 意图 $name 写入失败"
    echo "意图 $name 已恢复"
  done

  template=$(ua3f_template)
  output="$TMP/ua3f.yaml"
  if python3 - "$template" "$valid" "$ROOT/etc/grayrouter/ua3f.yaml" "$output" <<'PY'
import json
import re
import sys
from pathlib import Path

template_path, intent_path, current_path, output_path = map(Path, sys.argv[1:])
text = template_path.read_text(encoding="utf-8")
agent_pattern = re.compile(r'^user-agent:\s*("(?:\\.|[^"])*")\s*$', re.M)
top_pattern = re.compile(r'^(ipid:\s*)(true|false)(\s*)$', re.M)
nested_pattern = re.compile(r'^(\s+ipid:\s*)(true|false)(\s*)$', re.M)
if len(agent_pattern.findall(text)) != 1 or len(top_pattern.findall(text)) != 1 or len(nested_pattern.findall(text)) != 1:
    raise SystemExit("可信 UA3F 模板字段缺口")
defaults = {
    "user-agent": json.loads(agent_pattern.findall(text)[0]),
    "ipid": top_pattern.findall(text)[0][1] == "true",
    "l3-rewrite.ipid": nested_pattern.findall(text)[0][1] == "true",
}
if current_path.is_file():
    current_text = current_path.read_text(encoding="utf-8")
    current_agents = agent_pattern.findall(current_text)
    current_ipids = top_pattern.findall(current_text)
    current_nested = nested_pattern.findall(current_text)
    if len(current_agents) == 1:
        candidate = json.loads(current_agents[0])
        if candidate and candidate.isascii() and all(32 <= ord(char) <= 126 for char in candidate):
            defaults["user-agent"] = candidate
    if len(current_ipids) == 1:
        defaults["ipid"] = current_ipids[0][1] == "true"
    if len(current_nested) == 1:
        defaults["l3-rewrite.ipid"] = current_nested[0][1] == "true"
data = json.load(intent_path.open(encoding="utf-8")).get("ua3f", {})
data = {**defaults, **data}
if "user-agent" in data:
    text = agent_pattern.sub("user-agent: " + json.dumps(data["user-agent"], ensure_ascii=True), text, count=1)
if "ipid" in data:
    text = top_pattern.sub(lambda m: m.group(1) + str(data["ipid"]).lower() + m.group(3), text, count=1)
if "l3-rewrite.ipid" in data:
    text = nested_pattern.sub(lambda m: m.group(1) + str(data["l3-rewrite.ipid"]).lower() + m.group(3), text, count=1)
output_path.write_text(text, encoding="utf-8")
PY
  then
    target="$ROOT/etc/grayrouter/ua3f.yaml"
    mkdir -p "$(dirname "$target")"
    if [ -f "$target" ]; then cp -a "$target" "$target.bak_还原_$(date '+%Y%m%d-%H%M%S')"; fi
    cp "$output" "$target" && chmod 644 "$target" && echo "意图 UA3F 已按可信模板生成"
  else
    echo "! 可信 UA3F 模板无法安全映射，跳过 UA3F"
  fi

  harden=$(python3 - "$valid" <<'PY'
import json
import sys
value = json.load(open(sys.argv[1], encoding="utf-8")).get("harden")
print("true" if value is True else "false" if value is False else "skip")
PY
)
  case "$harden" in
    true) GR_ETC="$ROOT/etc/grayrouter" GR_OPT="$ROOT/opt/grayrouter" GR_SANDBOX="${GR_SANDBOX:-0}" bash "$HARDEN_SCRIPT" || echo "! 意图 harden 执行失败" ;;
    false) GR_ETC="$ROOT/etc/grayrouter" GR_OPT="$ROOT/opt/grayrouter" GR_SANDBOX="${GR_SANDBOX:-0}" bash "$UNHARDEN_SCRIPT" || echo "! 意图取消 harden 执行失败" ;;
  esac
}

[ -n "$SRC" ] || { echo "用法：grayrouter-restore.sh <备份包.tar.gz>"; exit 1; }
[ -f "$SRC" ] || { echo "× 文件不存在：$SRC"; exit 1; }
[ -n "$ROOT" ] || [ "$(id -u)" = "0" ] || { echo "需要 root：sudo bash $0 $SRC"; exit 1; }

TMP=$(mktemp -d "${GR_RESTORE_TMPDIR:-${TMPDIR:-/tmp}}/grrs.XXXXXX") || { echo "× 无法创建临时目录"; exit 1; }
trap 'rm -rf "$TMP"' EXIT

tar tzf "$SRC" > "$TMP/list.txt" 2>/dev/null || { echo "× 不是合法的 tar.gz"; exit 2; }

# 只接受普通文件和目录，拒绝链接及其它特殊成员，避免解包时创建非普通文件。
if tar tvzf "$SRC" 2>/dev/null | awk 'substr($0, 1, 1) != "-" && substr($0, 1, 1) != "d" { found=1 } END { exit found }'; then
  :
else
  echo "现象：备份包包含不允许的特殊成员，已拒绝整个恢复。"
  echo "可能原因：恢复包只允许普通文件和目录。"
  echo "解决办法：重新生成仅包含普通文件和目录的备份包后重试。"
  log "拒绝非普通文件/目录成员：$SRC"
  exit 3
fi

while IFS= read -r member; do
  case "$member" in
    *..*) echo "× 包里含 .. 路径，拒绝恢复（防目录穿越）"; log "拒绝 .. : $SRC"; exit 3 ;;
  esac
  if ! grayrouter_backup_allowed_member "$member"; then
    echo "× 包里出现白名单之外的路径，拒绝恢复：$member"
    log "拒绝白名单外路径: $member"
    exit 3
  fi
done < "$TMP/list.txt"

tar xzf "$SRC" -C "$TMP" 2>/dev/null || { echo "× 解包失败"; exit 4; }

if [ -d "$TMP/dnsmasq-shared.d" ] && ! python3 - "$TMP/dnsmasq-shared.d" <<'PY'
import os
import sys

root = sys.argv[1]
allowed = (b"dhcp-host=", b"cache-size=", b"min-cache-ttl=")
for directory, _, files in os.walk(root):
    for name in files:
        path = os.path.join(directory, name)
        if not os.path.isfile(path):
            continue
        try:
            with open(path, "rb") as stream:
                for number, raw_line in enumerate(stream, 1):
                    line = raw_line.rstrip(b"\r\n")
                    if b"\0" in line or not (
                        line == b"" or line.startswith(b"#") or line.startswith(allowed)
                    ):
                        print(f"不合格项：{os.path.relpath(path, root)}:{number}")
                        raise SystemExit(1)
        except OSError as error:
            print(f"读取失败：{os.path.relpath(path, root)}：{error}")
            raise SystemExit(1)
PY
then
  echo "发生了什么：备份包中的 dnsmasq 配置包含不允许的内容，整包已拒绝。"
  echo "可能原因：配置含非白名单指令，或配置文件无法读取。"
  echo "下一步：移除不支持的行后重新导出备份，再执行恢复。"
  log "拒绝 dnsmasq 白名单外配置：$SRC"
  exit 3
fi

echo "① 恢复前先备份当前配置…"
# 备份脚本可能只在用户家目录（面板「导出配置备份」用的就是它）
BACKUP_BIN=${GR_BACKUP_BIN:-}
if [ -z "${GR_BACKUP_BIN+x}" ]; then
  for c in /usr/local/bin/grayrouter-backup.sh /usr/bin/grayrouter-backup.sh; do
    [ -x "$c" ] && { BACKUP_BIN=$c; break; }
  done
  if [ -z "$BACKUP_BIN" ]; then
    BACKUP_BIN=$(ls -1t /home/*/grayrouter-backup.sh 2>/dev/null | head -1)
  fi
fi
PRE=""; BMSG=""
if [ -n "$BACKUP_BIN" ]; then
  mkdir -p "$ROOT/var/lib/grayrouter/backups"
  BMSG=$(bash "$BACKUP_BIN" "$ROOT/var/lib/grayrouter/backups" 2>&1 | tail -2)
  case "$BMSG" in
    */grayrouter-backup-*.tar.gz) PRE=$(printf '%s' "$BMSG" | tail -1) ;;
  esac
fi
if [ -n "$PRE" ]; then
  echo "  已备份：$PRE"
else
  echo "  ! 恢复前备份失败：${BMSG:-找不到 grayrouter-backup.sh}"
  echo "    继续恢复，但回滚只能靠 /var/lib/grayrouter/snapshots 里的旧快照"
fi

if [ -d "$TMP/etc-grayrouter" ]; then
  # 这些文件会被 root source，不能从不可信备份包恢复。
  find "$TMP/etc-grayrouter" -mindepth 1 \
    \( -name 'ctl.conf' -o -name 'config.env' -o -name '*.env' \
       -o -name 'cron.conf' -o -name 'limits.conf' \) \
    -exec rm -rf -- {} +
  # 这些区域由 intent.json 白名单校验后从可信数据重新生成。
  rm -f "$TMP/etc-grayrouter/ttl.nft" "$TMP/etc-grayrouter/ua3f.yaml" \
    "$TMP/etc-grayrouter/devices.json" "$TMP/etc-grayrouter/boot-mode"
  mkdir -p "$ROOT/etc/grayrouter"
  cp -a "$TMP/etc-grayrouter/." "$ROOT/etc/grayrouter/" 2>/dev/null || true
  chown -R root:root "$ROOT/etc/grayrouter" 2>/dev/null || true
  find "$ROOT/etc/grayrouter" -type f -exec chmod 644 {} \; 2>/dev/null || true
  echo "② /etc/grayrouter 已恢复（$(ls -1 "$TMP/etc-grayrouter" | wc -l) 项，属主已校正为 root）"
else
  echo "② 包里没有 etc-grayrouter，跳过"
fi

if [ -d "$TMP/dnsmasq-shared.d" ]; then
  mkdir -p "$ROOT/etc/NetworkManager/dnsmasq-shared.d"
  cp -a "$TMP/dnsmasq-shared.d/." "$ROOT/etc/NetworkManager/dnsmasq-shared.d/" 2>/dev/null || true
  chown -R root:root "$ROOT/etc/NetworkManager/dnsmasq-shared.d" 2>/dev/null || true
  find "$ROOT/etc/NetworkManager/dnsmasq-shared.d" -type f -exec chmod 644 {} \; 2>/dev/null || true
  echo "③ 静态租约已恢复"
else
  echo "③ 包里没有静态租约，跳过"
fi

apply_intent

echo "④ 重启 SQM 服务…"
if [ -z "$ROOT" ] && systemctl restart grayrouter-sqm.service >/dev/null 2>&1; then
  echo "  ✓ grayrouter-sqm.service 已重启"
else
  echo "  ! SQM 服务重启失败（可能本来没装，不影响上网）"
fi

echo "--- 自检 ---"
if [ -z "$ROOT" ] && systemctl is-active grayrouter-sqm.service >/dev/null 2>&1; then echo "SQM 服务：active"; else echo "SQM 服务：未运行"; fi
if [ -z "$ROOT" ]; then
  bash /usr/local/bin/grayrouter-sqm.sh status 2>/dev/null | head -2
  tc qdisc show dev eno1 2>/dev/null | head -1 | cut -c1-90
  ip -br addr show 2>/dev/null | awk '$1!="lo"{print "网卡："$0}' | head -4
fi

echo
echo "完成。要回到恢复前的状态，用下面这个包再恢复一次："
if [ -n "$PRE" ]; then echo "  sudo bash /usr/local/bin/grayrouter-restore.sh $PRE";
else echo "  （刚才的备份没成功，请手动检查 /etc/grayrouter）"; fi
log "restore ok: $SRC (pre=$PRE)"
