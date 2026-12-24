#!/usr/bin/env bash
# GrayRouter 组件「网络测速」的命令行入口（由 ctl comp-call speedtest ... 调用）。
# 用法：
#   cli.sh targets
#   cli.sh run <speed|web|game> <p:预设id | j:base64url(JSON)>
#   cli.sh poll <job>
#   cli.sh cancel <job>
# 输出约定：成功输出结果文本；失败第一行 ERR=<错误码>，第二行 MSG=<中文说明>，退出码非 0。
# 并发约定：同一时刻只跑一个任务（.lock 单实例锁：cli 先探锁，后台引擎持锁到进程退出）。
set -u

COMP_DIR=$(cd "$(dirname "$0")" && pwd)
ENGINE="$COMP_DIR/engine.py"
TARGETS="$COMP_DIR/targets.json"
ETC=${GR_ETC:-/etc/grayrouter}
VAR=${GR_VAR:-/var/lib/grayrouter}
STATE_DIR="$VAR/speedtest"
OFF_FLAG="$ETC/speedtest.off"
JOB_RE='^[a-z0-9]{6,24}$'
SPEC_P_RE='^p:[a-z0-9-]{1,32}$'
SPEC_J_RE='^j:[A-Za-z0-9_=-]{4,4000}$'

err() { # $1=错误码 $2=退出码 $3...=说明
  local code=$1 ec=$2
  shift 2
  echo "ERR=$code"
  [ $# -gt 0 ] && echo "MSG=$*"
  exit "$ec"
}

usage() {
  err E_BAD_ARG 2 "用法：targets | run <speed|web|game> <p:预设id|j:base64url> | poll <job> | cancel <job>"
}

cmd=${1:-}
[ $# -gt 0 ] && shift

case "$cmd" in
  targets)
    [ -f "$TARGETS" ] || err E_MISSING 66 "预设文件缺失：$TARGETS（组件页点重装试试）"
    cat "$TARGETS"
    ;;

  run)
    kind=${1:-}
    spec=${2:-}
    case "$kind" in speed|web|game) ;; *) usage ;; esac
    if ! [[ $spec =~ $SPEC_P_RE || $spec =~ $SPEC_J_RE ]]; then
      err E_BAD_ARG 2 "spec 必须是 p:<预设id> 或 j:<base64url(JSON)>"
    fi
    [ -f "$ENGINE" ] && [ -f "$TARGETS" ] || err E_MISSING 66 "测速引擎缺失（组件页点重装试试）"
    [ -e "$OFF_FLAG" ] && err E_DISABLED 3 "测速组件已关闭：请到组件页开启后再测"

    mkdir -p "$STATE_DIR" 2>/dev/null || err E_IO 5 "建不了状态目录：$STATE_DIR"
    # 单实例先探一次：真正的锁由后台引擎自己持有（systemd-run 起的进程不继承本脚本的 fd）
    exec 8>>"$STATE_DIR/.lock" || err E_IO 5 "打不开锁文件：$STATE_DIR/.lock"
    flock -n 8 || err E_BUSY 9 "上一次测速还在进行，等它跑完或点取消"

    # 清理旧结果：超过 1 天的删掉；只保留最近 20 份
    find "$STATE_DIR" -maxdepth 1 -type f -name 'j*.json' -mmin +1440 -delete 2>/dev/null || true
    ls -1t "$STATE_DIR"/j*.json 2>/dev/null | tail -n +21 | xargs -r rm -f 2>/dev/null || true

    job="j$(od -An -N4 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')"
    if ! [[ $job =~ $JOB_RE ]]; then
      job="j$(printf '%x%04x' "$(date +%s)" "${RANDOM:-0}")"
    fi
    jobfile="$STATE_DIR/$job.json"

    # prep：校验 spec + 写任务骨架；失败时它自己打印 ERR=/MSG= 并以非 0 退出
    if ! python3 -I "$ENGINE" prep --presets "$TARGETS" --kind "$kind" --spec "$spec" --job "$jobfile"; then
      exit 2
    fi

    # 后台引擎交给 systemd-run 独立单元跑：ctl 的 oneshot 服务结束时 systemd 会清理自己的 cgroup，
    # 直接 `setsid … &` 的子进程会被一起杀掉。没有 systemd-run 的环境退回直接后台起（关掉 ctl 的 fd 9，免得占着全局锁）。
    UNIT="grayrouter-speedtest-$job"
    if ! systemd-run --unit="$UNIT" --collect --quiet --property=RuntimeMaxSec=150 \
        python3 -I "$ENGINE" run --job "$jobfile" >/dev/null 2>&1; then
      setsid python3 -I "$ENGINE" run --job "$jobfile" </dev/null >/dev/null 2>&1 9>&- &
      printf '%s\n' "$!" >"$STATE_DIR/$job.pid"
    fi
    echo "JOB=$job"
    ;;

  poll)
    job=${1:-}
    [[ $job =~ $JOB_RE ]] || err E_BAD_ARG 2 "任务号不合法：$job"
    jobfile="$STATE_DIR/$job.json"
    [ -f "$jobfile" ] || err E_NO_JOB 4 "任务不存在（可能已过期清理）：$job"
    cat "$jobfile"
    echo
    ;;

  cancel)
    job=${1:-}
    [[ $job =~ $JOB_RE ]] || err E_BAD_ARG 2 "任务号不合法：$job"
    jobfile="$STATE_DIR/$job.json"
    [ -f "$jobfile" ] || err E_NO_JOB 4 "任务不存在（可能已过期清理）：$job"
    # 正常路径：引擎在 grayrouter-speedtest-<job> 独立单元里，停单元即可（SIGTERM → 引擎自己写 canceled）
    if command -v systemctl >/dev/null 2>&1; then
      systemctl stop "grayrouter-speedtest-$job" 2>/dev/null || true
    fi
    pf="$STATE_DIR/$job.pid"
    if [ -f "$pf" ]; then
      pid=$(cat "$pf" 2>/dev/null || true)
      if [ -n "${pid:-}" ] && [[ $pid =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
        kill -TERM "$pid" 2>/dev/null || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do
          kill -0 "$pid" 2>/dev/null || break
          sleep 0.1
        done
        if kill -0 "$pid" 2>/dev/null; then kill -KILL "$pid" 2>/dev/null || true; fi
      fi
    fi
    # 兜底：引擎被 KILL 或没来得及写状态时，这里补一个 canceled
    python3 -I - "$jobfile" <<'PY' 2>/dev/null || true
import json, os, sys, tempfile
path = sys.argv[1]
try:
    with open(path, "r", encoding="utf-8") as fh:
        d = json.load(fh)
except Exception:
    raise SystemExit(0)
if d.get("status") == "running":
    d["status"] = "canceled"
    d["phase"] = "done"
    d["error"] = "E_CANCELED"
    d["error_text"] = "已取消"
    d["verdict"] = {"level": "warn", "text": "已取消"}
    fd, tmp = tempfile.mkstemp(prefix=".job-", dir=os.path.dirname(os.path.abspath(path)))
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        json.dump(d, fh, ensure_ascii=False, separators=(",", ":"))
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)
PY
    cat "$jobfile"
    echo
    ;;

  *)
    usage
    ;;
esac
