#!/usr/bin/env bash
# Import only the allow-listed intent and static DHCP leases from an R1-b export.
set -uo pipefail
umask 077

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ARCHIVE=${1:-}
TMP=""
SNAP=""
ROLLBACK_NEEDED=0
HARDEN_TOUCHED=0
DEVICES_TOUCHED=0
UA3F_TOUCHED=0
LEASES_TOUCHED=0
UA3F_WAS_ACTIVE=0

error3() {
  printf '现象：%s\n可能原因：%s\n解决办法：%s\n' "$1" "$2" "$3" >&2
}

cleanup() {
  local status=$?
  if [ "$ROLLBACK_NEEDED" -eq 1 ]; then
    if rollback; then
      error3 "导入意外中断，配置已自动回滚。" "导入过程未能正常完成。" "查看保留的快照后重试：$SNAP"
    else
      error3 "导入意外中断，自动回滚未能完整完成。" "配置恢复或运行态恢复遇到错误。" "检查快照并手动恢复：$SNAP"
    fi
  fi
  [ -z "$TMP" ] || rm -rf -- "$TMP"
  return "$status"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

rollback() {
  local path relative saved temporary failed=0
  for path in \
    /etc/grayrouter/ttl.nft \
    /etc/grayrouter/boot-mode \
    /etc/grayrouter/ua3f.yaml \
    /etc/grayrouter/devices.json \
    /etc/grayrouter/limits.conf \
    /etc/NetworkManager/dnsmasq-shared.d/10-static-leases.conf; do
    relative=${path#/}
    saved="$SNAP/files/$relative"
    if [ -f "$saved" ]; then
      mkdir -p -- "$(dirname -- "$path")" || { failed=1; continue; }
      temporary=$(mktemp "${path}.rollback.XXXXXX") || { failed=1; continue; }
      if cp -p -- "$saved" "$temporary" && mv -f -- "$temporary" "$path"; then
        :
      else
        rm -f -- "$temporary"
        failed=1
      fi
    elif [ -f "$SNAP/absent/$relative" ]; then
      rm -f -- "$path" || failed=1
    fi
  done

  if [ "$HARDEN_TOUCHED" -eq 1 ]; then
    if ! restore_nft_table ip grayrouter "$SNAP/runtime/ip-grayrouter"; then failed=1; fi
  fi
  if [ "$DEVICES_TOUCHED" -eq 1 ]; then
    if ! restore_nft_table inet gray_dev "$SNAP/runtime/inet-gray_dev"; then failed=1; fi
  fi
  if [ "$UA3F_TOUCHED" -eq 1 ] && [ "$UA3F_WAS_ACTIVE" -eq 1 ]; then
    systemctl restart ua3f.service >/dev/null 2>&1 || failed=1
  fi
  if [ "$LEASES_TOUCHED" -eq 1 ]; then
    bash "$SCRIPT_DIR/grayrouter-lease.sh" apply >/dev/null 2>&1 || failed=1
  fi
  [ "$failed" -eq 0 ]
}

restore_nft_table() {
  local family=$1 table=$2 saved=$3
  command -v nft >/dev/null 2>&1 || return 1
  if nft list table "$family" "$table" >/dev/null 2>&1; then
    nft delete table "$family" "$table" >/dev/null 2>&1 || return 1
  fi
  if [ -f "$saved" ]; then
    nft -f "$saved" >/dev/null 2>&1 || return 1
    nft list table "$family" "$table" >/dev/null 2>&1
  else
    ! nft list table "$family" "$table" >/dev/null 2>&1
  fi
}

fail_import() {
  local observed=$1 reason=$2 solution=$3
  local rollback_ok=1
  if [ "$ROLLBACK_NEEDED" -eq 1 ]; then
    rollback || rollback_ok=0
    ROLLBACK_NEEDED=0
  fi
  if [ "$rollback_ok" -eq 1 ]; then
    error3 "$observed 已停止，配置已自动回滚。" "$reason" "$solution"
  else
    error3 "$observed 已停止，自动回滚未能完整完成。" "$reason" "检查快照并手动恢复：$SNAP。$solution"
  fi
  exit 1
}

confirm() {
  local answer
  [ -t 0 ] || return 1
  printf '%s [y/N] ' "$1" > /dev/tty
  IFS= read -r answer < /dev/tty || answer=""
  case "$answer" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

safe_target_paths() {
  local path directory
  for directory in /etc/grayrouter /etc/NetworkManager /etc/NetworkManager/dnsmasq-shared.d; do
    [ ! -L "$directory" ] || return 1
    [ ! -e "$directory" ] || [ -d "$directory" ] || return 1
  done
  for path in \
    /etc/grayrouter/ttl.nft \
    /etc/grayrouter/boot-mode \
    /etc/grayrouter/ua3f.yaml \
    /etc/grayrouter/devices.json \
    /etc/grayrouter/limits.conf \
    /etc/NetworkManager/dnsmasq-shared.d/10-static-leases.conf; do
    [ ! -L "$path" ] || return 1
    [ ! -e "$path" ] || [ -f "$path" ] || return 1
  done
  for directory in /var/lib/grayrouter /var/lib/grayrouter/snapshots; do
    [ ! -L "$directory" ] || return 1
    [ ! -e "$directory" ] || [ -d "$directory" ] || return 1
  done
}

install_config() {
  local source=$1 target=$2 temporary
  mkdir -p -- "$(dirname -- "$target")" || return 1
  temporary=$(mktemp "${target}.import.XXXXXX") || return 1
  if ! install -m 644 -- "$source" "$temporary" || ! mv -f -- "$temporary" "$target"; then
    rm -f -- "$temporary"
    return 1
  fi
}

save_snapshot() {
  local path relative destination
  local -a paths=(
    /etc/grayrouter/ttl.nft
    /etc/grayrouter/boot-mode
    /etc/grayrouter/ua3f.yaml
    /etc/grayrouter/devices.json
    /etc/grayrouter/limits.conf
    /etc/NetworkManager/dnsmasq-shared.d/10-static-leases.conf
  )
  mkdir -p -m 700 /var/lib/grayrouter/snapshots || return 1
  SNAP=$(mktemp -d "/var/lib/grayrouter/snapshots/intent-import-$(date '+%Y%m%d_%H%M%S').XXXXXX") || return 1
  mkdir -p -m 700 "$SNAP/files" "$SNAP/absent" "$SNAP/runtime" || return 1
  for path in "${paths[@]}"; do
    relative=${path#/}
    if [ -f "$path" ]; then
      destination="$SNAP/files/$relative"
      mkdir -p -- "$(dirname -- "$destination")" || return 1
      cp -p -- "$path" "$destination" || return 1
      cmp -s -- "$path" "$destination" || return 1
    else
      destination="$SNAP/absent/$relative"
      mkdir -p -- "$(dirname -- "$destination")" || return 1
      : > "$destination" || return 1
    fi
  done
  if command -v nft >/dev/null 2>&1; then
    nft list table ip grayrouter > "$SNAP/runtime/ip-grayrouter" 2>/dev/null || rm -f "$SNAP/runtime/ip-grayrouter"
    nft list table inet gray_dev > "$SNAP/runtime/inet-gray_dev" 2>/dev/null || rm -f "$SNAP/runtime/inet-gray_dev"
  fi
  if systemctl is-active --quiet ua3f.service; then
    UA3F_WAS_ACTIVE=1
    : > "$SNAP/runtime/ua3f-active"
  fi
  chmod -R go-rwx "$SNAP" || return 1
}

build_ua3f_config() {
  local target=/etc/grayrouter/ua3f.yaml template="$SCRIPT_DIR/../etc/ua3f.yaml"
  [ -f "$template" ] || template=/opt/grayrouter/etc/ua3f.yaml
  python3 - "$TMP/intent.valid.json" "$target" "$template" "$TMP/ua3f.yaml" "$TMP/report" <<'PY'
import json
import re
import sys
from pathlib import Path

intent_path, current_path, template_path, output_path, report_path = map(Path, sys.argv[1:])
data = json.loads(intent_path.read_text(encoding="utf-8")).get("ua3f")
if not isinstance(data, dict):
    raise SystemExit(0)
base = current_path if current_path.is_file() else template_path
try:
    text = base.read_text(encoding="utf-8")
except OSError:
    with report_path.open("a", encoding="utf-8") as report:
        for key in data:
            report.write(f"UA3F {key} 无可信配置模板，跳过该项\n")
    raise SystemExit(0)

patterns = {
    "user-agent": re.compile(r'^user-agent:[ \t]*("(?:\\.|[^"\\])*")[ \t]*$', re.M),
    "ipid": re.compile(r'^ipid:[ \t]*(true|false)[ \t]*$', re.M),
    "l3-rewrite.ipid": re.compile(r'^[ \t]+ipid:[ \t]*(true|false)[ \t]*$', re.M),
}
updated = False
for key, value in data.items():
    pattern = patterns[key]
    matches = list(pattern.finditer(text))
    if len(matches) != 1:
        with report_path.open("a", encoding="utf-8") as report:
            report.write(f"UA3F {key} 当前配置结构不唯一，跳过该项\n")
        continue
    if key == "user-agent":
        replacement = "user-agent: " + json.dumps(value, ensure_ascii=True)
        text = pattern.sub(lambda _: replacement, text, count=1)
    else:
        indent = re.match(r"^[ \t]*", matches[0].group(0)).group(0)
        replacement = indent + "ipid: " + str(value).lower()
        text = pattern.sub(lambda _: replacement, text, count=1)
    updated = True

if updated:
    output_path.write_text(text, encoding="utf-8")
PY
}

if [ -z "$ARCHIVE" ] || [ "$#" -ne 1 ]; then
  printf '用法：sudo bash %s <grayrouter-export.tar.gz>\n' "$0" >&2
  exit 2
fi
if [ "$(id -u)" -ne 0 ]; then
  error3 "导入未开始。" "该操作需要 root 权限。" "使用 sudo 重新运行导入脚本。"
  exit 1
fi
if [ ! -f "$ARCHIVE" ]; then
  error3 "导入未开始。" "找不到指定的导出包。" "检查路径并选择 R1-b backup-export 生成的 .tar.gz 文件。"
  exit 1
fi
if ! safe_target_paths; then
  error3 "导入未开始。" "目标配置路径包含符号链接或非普通文件。" "先检查 /etc/grayrouter 与 NetworkManager 静态租约目录。"
  exit 1
fi
TMP=$(mktemp -d "${TMPDIR:-/tmp}/grayrouter-import.XXXXXX") || {
  error3 "导入未开始。" "无法创建私有临时目录。" "检查临时目录空间与权限后重试。"
  exit 1
}

if ! python3 - "$ARCHIVE" "$TMP/intent.valid.json" "$TMP/static-leases.conf" "$TMP/report" 2>/dev/null <<'PY'
import json
import re
import sys
import tarfile
from pathlib import Path

archive_path, intent_out, leases_out, report_out = map(Path, sys.argv[1:])
reports = []
intent = {}
lease_rows = []
lease_found = False
lease_unsupported = 0

def field_label(value):
    label = json.dumps(value, ensure_ascii=True)
    return label if len(label) <= 80 else label[:77] + "..."

def canonical_ipv4(value):
    parts = value.split(".")
    if len(parts) != 4 or not all(re.fullmatch(r"[0-9]{1,3}", part) and int(part, 10) <= 255 for part in parts):
        return None
    return ".".join(str(int(part, 10)) for part in parts)

try:
    package = tarfile.open(archive_path, "r:gz")
except (OSError, tarfile.TarError):
    print("不能读取 R1-b 导出包", file=sys.stderr)
    raise SystemExit(1)

with package:
    members = package.getmembers()
    intent_members = [member for member in members if member.name == "intent.json"]
    lease_members = [member for member in members if member.name == "dnsmasq-shared.d/10-static-leases.conf"]
    limit_members = [member for member in members if member.name in ("etc-grayrouter/limits.conf", "./etc-grayrouter/limits.conf")]

    if len(intent_members) == 1 and intent_members[0].isfile():
        stream = package.extractfile(intent_members[0])
        try:
            source = json.loads(stream.read().decode("utf-8")) if stream is not None else None
        except (UnicodeDecodeError, json.JSONDecodeError):
            source = None
        if not isinstance(source, dict) or type(source.get("version")) is not int:
            reports.append("intent.json 格式或版本字段无效，跳过意图区域")
        elif source["version"] != 1:
            reports.append("intent.json 版本不支持，跳过意图区域")
        else:
            if type(source.get("harden")) is bool:
                intent["harden"] = source["harden"]
            elif "harden" in source:
                reports.append("意图 harden 类型无效，跳过该项")

            mode = source.get("boot_mode")
            if mode in ("router", "hotspot"):
                intent["boot_mode"] = mode
            elif mode is not None:
                reports.append("意图 boot_mode 值无效，跳过该项")

            ua3f = source.get("ua3f")
            if isinstance(ua3f, dict):
                accepted = {}
                agent = ua3f.get("user-agent")
                if isinstance(agent, str) and agent and agent.isascii() and all(32 <= ord(char) <= 126 for char in agent):
                    accepted["user-agent"] = agent
                elif "user-agent" in ua3f:
                    reports.append("意图 UA3F user-agent 类型或范围无效，跳过该项")
                if type(ua3f.get("ipid")) is bool:
                    accepted["ipid"] = ua3f["ipid"]
                elif "ipid" in ua3f:
                    reports.append("意图 UA3F ipid 类型无效，跳过该项")
                nested = ua3f.get("l3-rewrite")
                if isinstance(nested, dict):
                    if type(nested.get("ipid")) is bool:
                        accepted["l3-rewrite.ipid"] = nested["ipid"]
                    elif "ipid" in nested:
                        reports.append("意图 UA3F l3-rewrite.ipid 类型无效，跳过该项")
                    for extra in set(nested) - {"ipid"}:
                        reports.append(f"意图 UA3F l3-rewrite 不支持字段 {field_label(extra)}，跳过该项")
                elif "l3-rewrite" in ua3f:
                    reports.append("意图 UA3F l3-rewrite 结构无效，跳过该项")
                for extra in set(ua3f) - {"user-agent", "ipid", "l3-rewrite"}:
                    reports.append(f"意图 UA3F 不支持字段 {field_label(extra)}，跳过该项")
                if accepted:
                    intent["ua3f"] = accepted
            elif "ua3f" in source:
                reports.append("意图 UA3F 结构无效，跳过该项")

            devices = source.get("devices")
            if isinstance(devices, list):
                accepted = []
                seen = set()
                for index, device in enumerate(devices):
                    if not isinstance(device, dict):
                        reports.append(f"意图 devices[{index}] 结构无效，跳过该设备")
                        continue
                    if set(device) - {"mac", "name", "blocked"}:
                        reports.append(f"意图 devices[{index}] 含不支持字段，跳过该设备")
                        continue
                    mac = device.get("mac")
                    name = device.get("name", "")
                    blocked = device.get("blocked")
                    if not isinstance(mac, str) or not re.fullmatch(r"(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}", mac):
                        reports.append(f"意图 devices[{index}] MAC 无效，跳过该设备")
                        continue
                    mac = mac.lower()
                    if mac in seen:
                        reports.append(f"意图 devices[{index}] MAC 重复，跳过该设备")
                        continue
                    if not isinstance(name, str) or type(blocked) is not bool:
                        reports.append(f"意图 devices[{index}] 字段类型无效，跳过该设备")
                        continue
                    seen.add(mac)
                    accepted.append({"mac": mac, "name": name, "blocked": blocked})
                if accepted or not devices:
                    intent["devices"] = accepted
                else:
                    reports.append("意图 devices 无有效记录，保留当前设备表")
            elif "devices" in source:
                reports.append("意图 devices 结构无效，跳过该项")

            for extra in set(source) - {"version", "harden", "boot_mode", "ua3f", "devices"}:
                reports.append(f"intent.json 不支持字段 {field_label(extra)}，跳过该项")
    elif len(intent_members) > 1:
        reports.append("intent.json 成员重复，跳过意图区域")
    else:
        reports.append("导出包缺少 intent.json，跳过意图区域")

    if len(lease_members) == 1 and lease_members[0].isfile():
        lease_found = True
        stream = package.extractfile(lease_members[0])
        try:
            lease_text = stream.read().decode("utf-8") if stream is not None else ""
        except UnicodeDecodeError:
            lease_text = None
        if lease_text is None:
            reports.append("静态租约文件编码无效，跳过该项")
            lease_found = False
        else:
            seen_macs = set()
            seen_ips = set()
            for number, raw_line in enumerate(lease_text.splitlines(), 1):
                line = raw_line.strip()
                if not line or line.startswith("#"):
                    continue
                if not line.startswith("dhcp-host="):
                    reports.append(f"静态租约文件第 {number} 行不是白名单记录，跳过该行")
                    lease_unsupported += 1
                    continue
                parts = line[len("dhcp-host="):].split(",")
                if len(parts) not in (2, 3):
                    reports.append(f"静态租约文件第 {number} 行结构无效，跳过该行")
                    lease_unsupported += 1
                    continue
                mac, address = parts[:2]
                name = parts[2] if len(parts) == 3 else ""
                if not re.fullmatch(r"(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}", mac):
                    reports.append(f"静态租约文件第 {number} 行 MAC 无效，跳过该行")
                    lease_unsupported += 1
                    continue
                address = canonical_ipv4(address)
                if address is None:
                    reports.append(f"静态租约文件第 {number} 行 IPv4 地址无效，跳过该行")
                    lease_unsupported += 1
                    continue
                if name and not re.fullmatch(r"[A-Za-z0-9_.+-]{1,32}", name):
                    reports.append(f"静态租约文件第 {number} 行备注无效，跳过该行")
                    lease_unsupported += 1
                    continue
                mac = mac.lower()
                if mac in seen_macs or address in seen_ips:
                    reports.append(f"静态租约文件第 {number} 行 MAC 或 IP 重复，跳过该行")
                    lease_unsupported += 1
                    continue
                seen_macs.add(mac)
                seen_ips.add(address)
                row = f"dhcp-host={mac},{address}"
                if name:
                    row += "," + name
                lease_rows.append(row)
            if lease_rows or lease_unsupported == 0:
                Path(leases_out).write_text("".join(row + "\n" for row in lease_rows), encoding="utf-8")
            else:
                lease_found = False
                reports.append("静态租约文件没有有效记录，保留当前租约配置")
    elif len(lease_members) > 1:
        reports.append("静态租约文件成员重复，跳过该项")
    else:
        reports.append("导出包未包含静态租约文件，跳过该项")

    if limit_members:
        reports.append("限速配置不在 backup-export 导出白名单中，跳过该项")
    else:
        reports.append("当前 backup-export 不导出 limits.conf，跳过限速项")

Path(intent_out).write_text(json.dumps(intent, ensure_ascii=True, separators=(",", ":")), encoding="utf-8")
Path(report_out).write_text("".join(line + "\n" for line in reports), encoding="utf-8")
if lease_found and Path(leases_out).is_file():
    Path(leases_out + ".present").write_text("1\n", encoding="ascii")
PY
then
  error3 "导入未开始。" "导出包损坏或无法读取。" "重新从 backup-export 导出包后重试。"
  exit 1
fi
if ! build_ua3f_config 2>/dev/null; then
  error3 "导入未开始。" "无法解析 UA3F 白名单配置。" "检查目标 UA3F 配置文件后重试。"
  exit 1
fi

printf '需要在新面板里重新输入。\n'
if [ -s "$TMP/report" ]; then cat "$TMP/report"; fi
python3 - "$TMP/intent.valid.json" <<'PY' > "$TMP/summary"
import json
import sys

data = json.load(open(sys.argv[1], encoding="utf-8"))
print("true" if data.get("harden") is True else "false" if data.get("harden") is False else "skip")
print(data.get("boot_mode", "skip"))
print("yes" if "devices" in data else "no")
PY
mapfile -t SUMMARY < "$TMP/summary"
HARDEN=${SUMMARY[0]}
BOOT_MODE=${SUMMARY[1]}
HAS_DEVICES=${SUMMARY[2]}
HAS_UA3F=no
[ -f "$TMP/ua3f.yaml" ] && HAS_UA3F=yes
HAS_LEASES=no
[ -f "$TMP/static-leases.conf.present" ] && HAS_LEASES=yes

if [ "$HARDEN" = skip ] && [ "$BOOT_MODE" = skip ] && [ "$HAS_DEVICES" = no ] && [ "$HAS_UA3F" = no ] && [ "$HAS_LEASES" = no ]; then
  printf '没有可导入的白名单配置项。\n'
  exit 0
fi

printf '将导入：'
[ "$HARDEN" = skip ] || printf '加固开关 '
[ "$BOOT_MODE" = skip ] || printf '启动模式 '
[ "$HAS_UA3F" = no ] || printf 'UA3F '
[ "$HAS_DEVICES" = no ] || printf '设备表 '
[ "$HAS_LEASES" = no ] || printf '静态租约 '
printf '\n'
confirm "确认导入以上配置并覆盖对应本机配置吗？" || {
  error3 "导入已取消，未修改配置。" "没有在终端确认导入。" "重新运行并输入 y 确认，或按默认值取消。"
  exit 1
}

UA3F_ACTIVE=0
if [ "$HAS_UA3F" = yes ] && systemctl is-active --quiet ua3f.service; then UA3F_ACTIVE=1; fi
NEEDS_SECOND_CONFIRM=0
[ "$HAS_LEASES" = no ] || NEEDS_SECOND_CONFIRM=1
if [ "$HAS_DEVICES" = yes ] && python3 - "$TMP/intent.valid.json" <<'PY'
import json
import sys
raise SystemExit(0 if any(item["blocked"] for item in json.load(open(sys.argv[1], encoding="utf-8"))["devices"]) else 1)
PY
then NEEDS_SECOND_CONFIRM=1; fi
[ "$UA3F_ACTIVE" -eq 0 ] || NEEDS_SECOND_CONFIRM=1
SKIP_RISKY=0
if [ "$NEEDS_SECOND_CONFIRM" -eq 1 ] && ! confirm "静态租约会重启共享连接，设备封锁或 UA3F 重载可能中断连接。继续应用这些项目吗？"; then
  SKIP_RISKY=1
  printf '二次确认已取消，跳过静态租约、含封锁设备的设备表和运行中的 UA3F 配置。\n'
fi
if [ "$SKIP_RISKY" -eq 1 ]; then
  [ "$HAS_LEASES" = no ] || rm -f "$TMP/static-leases.conf.present"
  if [ "$HAS_DEVICES" = yes ] && python3 - "$TMP/intent.valid.json" <<'PY'
import json
import sys
raise SystemExit(0 if any(item["blocked"] for item in json.load(open(sys.argv[1], encoding="utf-8"))["devices"]) else 1)
PY
  then HAS_DEVICES=no; fi
  if [ "$UA3F_ACTIVE" -eq 1 ]; then rm -f "$TMP/ua3f.yaml"; HAS_UA3F=no; fi
fi
HAS_LEASES=no
[ -f "$TMP/static-leases.conf.present" ] && HAS_LEASES=yes
if [ "$HARDEN" = skip ] && [ "$BOOT_MODE" = skip ] && [ "$HAS_DEVICES" = no ] && [ "$HAS_UA3F" = no ] && [ "$HAS_LEASES" = no ]; then
  printf '没有剩余可应用的配置项。\n'
  exit 0
fi

if ! save_snapshot; then
  error3 "导入未开始。" "无法完整快照当前白名单配置。" "检查 /var/lib/grayrouter/snapshots 的空间和权限后重试。"
  exit 1
fi
printf '导入前快照：%s\n' "$SNAP"
ROLLBACK_NEEDED=1

if [ "$HARDEN" != skip ]; then
  command -v nft >/dev/null 2>&1 || fail_import "加固配置应用失败" "系统缺少 nftables 命令。" "安装并确认 nftables 可用后重试。"
  HARDEN_TOUCHED=1
  if [ "$HARDEN" = true ]; then
    GR_ETC=/etc/grayrouter GR_OPT=/opt/grayrouter bash "$SCRIPT_DIR/grayrouter-harden.sh" || fail_import "加固配置应用失败" "nftables 未能应用导入配置。" "检查 nftables 状态后重新导入。"
    [ -f /etc/grayrouter/ttl.nft ] && nft list table ip grayrouter >/dev/null 2>&1 || fail_import "加固配置应用失败" "TTL 规则未达到预期状态。" "检查 nftables 与本机配置后重试。"
  else
    GR_ETC=/etc/grayrouter GR_OPT=/opt/grayrouter bash "$SCRIPT_DIR/grayrouter-unharden.sh" || fail_import "加固配置应用失败" "nftables 未能撤销导入配置。" "检查 nftables 状态后重新导入。"
    [ ! -e /etc/grayrouter/ttl.nft ] && ! nft list table ip grayrouter >/dev/null 2>&1 || fail_import "加固配置应用失败" "TTL 规则仍处于启用状态。" "检查 nftables 与本机配置后重试。"
  fi
fi

if [ "$BOOT_MODE" != skip ]; then
  printf '%s\n' "$BOOT_MODE" > "$TMP/boot-mode" || fail_import "启动模式写入失败" "无法准备启动模式配置。" "检查本机存储后重试。"
  install_config "$TMP/boot-mode" /etc/grayrouter/boot-mode || fail_import "启动模式写入失败" "无法安全更新启动模式文件。" "检查目标目录权限后重试。"
fi

if [ "$HAS_UA3F" = yes ]; then
  install_config "$TMP/ua3f.yaml" /etc/grayrouter/ua3f.yaml || fail_import "UA3F 配置写入失败" "无法安全更新 UA3F 白名单设置。" "检查目标目录权限后重试。"
  UA3F_TOUCHED=1
  if [ "$UA3F_ACTIVE" -eq 1 ]; then
    systemctl restart ua3f.service >/dev/null 2>&1 || fail_import "UA3F 配置应用失败" "ua3f.service 重启失败。" "检查服务状态后重新导入。"
  fi
fi

if [ "$HAS_DEVICES" = yes ]; then
  command -v nft >/dev/null 2>&1 || fail_import "设备表应用失败" "系统缺少 nftables 命令。" "安装并确认 nftables 可用后重试。"
  python3 - "$TMP/intent.valid.json" "$TMP/devices.json" <<'PY'
import json
import sys

source = json.load(open(sys.argv[1], encoding="utf-8"))
devices = {item["mac"]: {"name": item["name"], "blocked": item["blocked"]} for item in source["devices"]}
with open(sys.argv[2], "w", encoding="utf-8") as stream:
    json.dump({"devices": devices}, stream, ensure_ascii=True, separators=(",", ":"))
    stream.write("\n")
PY
  install_config "$TMP/devices.json" /etc/grayrouter/devices.json || fail_import "设备表写入失败" "无法安全更新设备白名单配置。" "检查目标目录权限后重试。"
  DEVICES_TOUCHED=1
  bash "$SCRIPT_DIR/grayrouter-devices.sh" apply || fail_import "设备表应用失败" "设备封锁规则未能应用。" "检查 nftables 与设备管理服务后重试。"
  nft list set inet gray_dev blocked > "$TMP/devices-set.nft" 2>/dev/null || fail_import "设备表应用失败" "设备封锁规则无法读取验证。" "检查 nftables 与设备管理服务后重试。"
  python3 - "$TMP/devices.json" "$TMP/devices-set.nft" <<'PY'
import json
import re
import sys

devices_path, rules_path = sys.argv[1:]
devices = json.load(open(devices_path, encoding="utf-8"))["devices"]
expected = {mac for mac, item in devices.items() if item["blocked"]}
text = open(rules_path, encoding="utf-8").read()
match = re.search(r"\belements\s*=\s*\{([^}]*)\}", text, re.S)
actual = set(re.findall(r"(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}", match.group(1) if match else ""))
if {mac.lower() for mac in actual} != expected:
    raise SystemExit(1)
PY
  [ "$?" -eq 0 ] || fail_import "设备表应用失败" "运行中的封锁规则与导入设备表不一致。" "检查 nftables 状态后重新导入。"
fi

if [ "$HAS_LEASES" = yes ]; then
  install_config "$TMP/static-leases.conf" /etc/NetworkManager/dnsmasq-shared.d/10-static-leases.conf || fail_import "静态租约写入失败" "无法安全更新静态租约配置。" "检查 NetworkManager 配置目录权限后重试。"
  LEASES_TOUCHED=1
  bash "$SCRIPT_DIR/grayrouter-lease.sh" apply || fail_import "静态租约应用失败" "共享网络连接未能重新加载租约配置。" "检查 NetworkManager 连接状态后重新导入。"
fi

ROLLBACK_NEEDED=0
printf '导入完成。未从导出包读取其他文件，也未导入限速配置。\n'
printf '导入前快照保留在：%s\n' "$SNAP"
