#!/usr/bin/env bash
# ============================================================
#  grayrouter-wifi-scan.sh —— 只读扫描周边 Wi-Fi（root ctl 调用）
#    用法：grayrouter-wifi-scan.sh（无参数）
#    输出：单行 JSON（schema=1）
#      成功：{"schema":1,"ok":true,"iface":"wlp2s0","source":"iw|iw-managed|nmcli","count":N,"bss":[...]}
#      失败：{"schema":1,"ok":false,"error":"...","message":"..."}（exit 1）
#    不修改任何持久配置；扫描顺序：
#      1) iw dev AP scan ap-force（驱动支持 AP 扫描时零中断）；
#      2) 短暂停 NetworkManager AP 连接 → 接口切 managed → 等系统扫描缓存写入 scan dump
#         → 立即恢复 AP（rtw88 等单接口驱动走此路；WiFi 约短暂 3–8 秒，有线不受影响），
#         source=iw-managed；
#      3) nmcli 缓存兜底，source=nmcli。
#    字段：bssid / ssid / hidden / freq / channel / band / signal(dBm) / security；
#          按信号降序，最多 80 条，同 BSSID 保留最强。
# ============================================================
set -uo pipefail
export LC_ALL=C

MAX_BSS=80
SCAN_TIMEOUT=7

err_json() { # $1=error code  $2=message（自动做 JSON 转义）
  local code="$1" msg="${2:-}"
  msg="${msg//\\/\\\\}"
  msg="${msg//\"/\\\"}"
  msg="${msg//$'\r'/ }"
  msg="${msg//$'\n'/ }"
  printf '{"schema":1,"ok":false,"error":"%s","message":"%s"}\n' "$code" "$msg"
  exit 1
}

command -v iw >/dev/null 2>&1 || err_json "no_iw" "未找到 iw 命令"
command -v python3 >/dev/null 2>&1 || err_json "no_python" "未找到 python3"

AP_IF=$(iw dev 2>/dev/null | awk '
  /^phy#/ { iface = "" }
  $1 == "Interface" && NF >= 2 { iface = $2 }
  $1 == "type" && $2 == "AP" && iface != "" { print iface; exit }
')
[ -n "$AP_IF" ] || err_json "no_ap_iface" "未找到 AP 模式的无线接口"

PY_CODE=$(cat <<'PY'
import json, re, sys

mode = sys.argv[1]
iface = sys.argv[2]
limit = int(sys.argv[3])
source = sys.argv[4] if len(sys.argv) > 4 else mode
raw = sys.stdin.buffer.read().decode("utf-8", "replace")

def band_of(freq):
    if 2412 <= freq <= 2484:
        return "2g"
    if 5000 <= freq <= 5900:
        return "5g"
    if 5955 <= freq <= 7115:
        return "6g"
    return ""

def channel_of(freq):
    if freq == 2484:
        return 14
    if 2412 <= freq <= 2472:
        return (freq - 2407) // 5
    if 5000 <= freq <= 5900:
        return (freq - 5000) // 5
    if 5955 <= freq <= 7115:
        return (freq - 5950) // 5
    return None

def split_terse(line):
    fields, cur, esc = [], [], False
    for ch in line:
        if esc:
            cur.append(ch)
            esc = False
        elif ch == "\\":
            esc = True
        elif ch == ":":
            fields.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    fields.append("".join(cur))
    return fields

def keep(out, entry):
    prev = out.get(entry["bssid"])
    if prev is None or entry["signal"] > prev["signal"]:
        out[entry["bssid"]] = entry

out = {}
if mode == "iw":
    blocks = []
    cur = None
    for line in raw.splitlines():
        if line.startswith("BSS "):
            m = re.match(r"^BSS\s+([0-9a-fA-F:]{17})", line)
            cur = {"bssid": m.group(1).lower() if m else "", "lines": []}
            blocks.append(cur)
        elif cur is not None:
            cur["lines"].append(line)
    for b in blocks:
        bssid = b["bssid"]
        if not bssid:
            continue
        ssid = ""
        freq = None
        signal = None
        privacy_line = False
        has_rsn = False
        has_wpa = False
        for line in b["lines"]:
            s = line.strip()
            if s.startswith("freq:"):
                m = re.search(r"freq:\s*([0-9]+(?:\.[0-9]+)?)", s)
                if m:
                    freq = int(float(m.group(1)))
            elif s.startswith("signal:"):
                m = re.search(r"signal:\s*(-?[0-9]+(?:\.[0-9]+)?)", s)
                if m:
                    signal = int(round(float(m.group(1))))
            elif s.startswith("SSID:"):
                raw_ssid = s[5:]
                if raw_ssid.startswith(" "):
                    raw_ssid = raw_ssid[1:]
                ssid = raw_ssid.replace("\x00", "").strip("\x01-\x1f")
                if len(ssid) > 64:
                    ssid = ssid[:64]
            elif s.startswith("capability:"):
                if "Privacy" in s:
                    privacy_line = True
            elif s.startswith("RSN:"):
                has_rsn = True
            elif s.startswith("WPA:"):
                has_wpa = True
        if freq is None or signal is None:
            continue
        ch = channel_of(freq)
        band = band_of(freq)
        if ch is None or not band:
            continue
        if has_rsn:
            security = "WPA2/3"
        elif has_wpa:
            security = "WPA"
        elif privacy_line:
            security = "WEP"
        else:
            security = "开放"
        keep(out, {
            "bssid": bssid, "ssid": ssid, "hidden": ssid == "",
            "freq": freq, "channel": ch, "band": band,
            "signal": signal, "security": security,
        })
else:
    for line in raw.splitlines():
        f = split_terse(line)
        if len(f) < 6:
            continue
        ssid, bssid, chan_s, sig_s, freq_s, security = f[:6]
        bssid = bssid.strip().lower()
        if not re.fullmatch(r"([0-9a-f]{2}:){5}[0-9a-f]{2}", bssid):
            continue
        m = re.search(r"([0-9]+)", freq_s)
        if not m:
            continue
        freq = int(m.group(1))
        ch = channel_of(freq)
        band = band_of(freq)
        if ch is None or not band:
            continue
        try:
            pct = max(0, min(100, int(float(sig_s))))
        except ValueError:
            pct = 0
        signal = int(round(pct / 2.0 - 100.0))
        if ssid in ("--", ""):
            ssid = ""
        hidden = ssid == ""
        if not hidden:
            ssid = ssid.strip("\x01-\x1f")
            if len(ssid) > 64:
                ssid = ssid[:64]
        sec = security.strip() or "开放"
        keep(out, {
            "bssid": bssid, "ssid": ssid, "hidden": hidden,
            "freq": freq, "channel": ch, "band": band,
            "signal": signal, "security": sec,
        })

rows = sorted(out.values(), key=lambda e: (-e["signal"], e["bssid"]))[:limit]
print(json.dumps({"schema": 1, "ok": True, "iface": iface, "source": source,
                  "count": len(rows), "bss": rows},
                 ensure_ascii=True, separators=(",", ":")))
PY
)

# 1) 直接扫描 AP 接口（支持的驱动零中断；rtw88 等会返回 -EOPNOTSUPP）。
IW_OUT=$(timeout "$SCAN_TIMEOUT" iw dev "$AP_IF" scan ap-force 2>&1)
IW_RC=$?
if [ "$IW_RC" -eq 0 ] && printf '%s' "$IW_OUT" | grep -q '^BSS '; then
  printf '%s\n' "$IW_OUT" | python3 -c "$PY_CODE" iw "$AP_IF" "$MAX_BSS"
  exit $?
fi
IW_NOTE="iw=$IW_RC:$(printf '%s' "$IW_OUT" | tr '\r\n' '  ' | cut -c1-100)"

AP_CONN=""
AP_DOWN=0
restore_ap() {
  if [ "$AP_DOWN" -eq 1 ]; then
    ip link set "$AP_IF" down 2>/dev/null || true
    if [ -n "$AP_CONN" ]; then
      nmcli connection up "$AP_CONN" >/dev/null 2>&1 || nmcli device connect "$AP_IF" >/dev/null 2>&1 || true
    fi
    AP_DOWN=0
  fi
}
trap restore_ap EXIT

# 2) 单接口驱动：短暂停 AP 连接 → managed 扫描（等系统扫描结果）→ 立即恢复。
AP_CONN=$(nmcli -t -f GENERAL.CONNECTION device show "$AP_IF" 2>/dev/null | sed -n 's/^GENERAL.CONNECTION://p' | head -1)
D_OUT=""
D_RC=1
if [ -n "$AP_CONN" ] && [ "$AP_CONN" != "--" ]; then
  nmcli connection down "$AP_CONN" >/dev/null 2>&1 || true
  AP_DOWN=1
  ip link set "$AP_IF" down 2>/dev/null || true
  sleep 0.2
  iw dev "$AP_IF" set type managed >/dev/null 2>&1 || true
  ip link set "$AP_IF" up >/dev/null 2>&1 || true
  # 系统（NM/wpa_supplicant）在 managed 接口上会发起扫描；先等结果进 scan dump 缓存。
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 0.6
    D_OUT=$(iw dev "$AP_IF" scan dump 2>&1); D_RC=$?
    if [ "$D_RC" -eq 0 ] && printf '%s' "$D_OUT" | grep -q '^BSS '; then break; fi
  done
  if [ "$D_RC" -ne 0 ] || ! printf '%s' "$D_OUT" | grep -q '^BSS '; then
    S_OUT=$(timeout "$SCAN_TIMEOUT" iw dev "$AP_IF" scan 2>&1); S_RC=$?
    if [ "$S_RC" -eq 0 ] && printf '%s' "$S_OUT" | grep -q '^BSS '; then
      D_OUT="$S_OUT"; D_RC=0
    else
      for _ in 1 2 3 4 5; do
        sleep 0.6
        D_OUT=$(iw dev "$AP_IF" scan dump 2>&1); D_RC=$?
        if [ "$D_RC" -eq 0 ] && printf '%s' "$D_OUT" | grep -q '^BSS '; then break; fi
      done
      if [ "$D_RC" -ne 0 ] || ! printf '%s' "$D_OUT" | grep -q '^BSS '; then D_RC=$S_RC; fi
    fi
  fi
  restore_ap
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    iw dev "$AP_IF" info 2>/dev/null | grep -q 'type AP' && break
    sleep 0.5
  done
  if [ "$D_RC" -eq 0 ] && printf '%s' "$D_OUT" | grep -q '^BSS '; then
    printf '%s\n' "$D_OUT" | python3 -c "$PY_CODE" iw "$AP_IF" "$MAX_BSS" iw-managed
    exit $?
  fi
fi

# 3) 兜底：NetworkManager 扫描缓存（可能只有本机 AP）。
NM_OUT=$(timeout 6 nmcli -t -f SSID,BSSID,CHAN,SIGNAL,FREQ,SECURITY device wifi list --rescan yes 2>/dev/null)
NM_RC=$?
if [ "$NM_RC" -eq 0 ] && [ -n "$NM_OUT" ]; then
  printf '%s\n' "$NM_OUT" | python3 -c "$PY_CODE" nmcli "$AP_IF" "$MAX_BSS"
  exit $?
fi

err_json "scan_failed" "周边扫描失败（$IW_NOTE；managed exit $D_RC；nmcli exit $NM_RC）"
