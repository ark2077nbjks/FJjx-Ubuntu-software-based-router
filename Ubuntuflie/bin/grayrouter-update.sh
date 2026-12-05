#!/usr/bin/env bash
# GrayRouter script-pack update gate with automatic rollback on failed verification.
set -u
umask 077

INSTALLER=/tmp/grayrouter-m6/install.sh
RESTORE=/usr/local/bin/grayrouter-restore-scripts.sh
SNAP_DIR=/var/lib/grayrouter/snapshots
VERSION_FILE=/var/lib/grayrouter/VERSION
SNAPSHOT_NAME=
SNAPSHOT_VERSION=unknown

usage() {
  printf '用法：%s preview | apply --dry-run\n' "$0" >&2
}

error_result() {
  printf '现象：%s\n可能原因：%s\n解决办法：%s\n' "$1" "$2" "$3" >&2
}

run_preview() {
  [ -f "$INSTALLER" ] || {
    printf '找不到更新安装器：%s\n' "$INSTALLER" >&2
    return 11
  }
  bash "$INSTALLER" --dry-run --noninteractive
}

save_snapshot() {
  local file snapshot_path existing_version
  local -a files=()

  for file in \
    /usr/local/bin/grayrouter-* \
    /opt/grayrouter/bin/grayrouter-* \
    /etc/grayrouter/*.conf \
    /etc/grayrouter/ua3f.yaml \
    /opt/grayrouter/etc/*.conf \
    /opt/grayrouter/etc/ua3f.yaml \
    /etc/systemd/system/grayrouter-* \
    /etc/systemd/system/grayrouter-*/*.conf \
    /etc/systemd/system/ua3f.service \
    /etc/systemd/system/ua3f.service.d/*.conf \
    /etc/sysctl.d/*grayrouter*.conf \
    /etc/tmpfiles.d/*grayrouter*.conf; do
    [ -f "$file" ] || [ -L "$file" ] || continue
    files+=("$file")
  done
  [ "${#files[@]}" -gt 0 ] || return 1

  mkdir -m 700 -p "$SNAP_DIR" || return 1
  if [ -r "$VERSION_FILE" ] && IFS= read -r existing_version < "$VERSION_FILE" &&
     [[ "$existing_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    SNAPSHOT_VERSION=$existing_version
  fi
  SNAPSHOT_NAME="scripts-$(date '+%Y%m%d_%H%M%S')_pre-update-$$.tar.gz"
  snapshot_path="$SNAP_DIR/$SNAPSHOT_NAME"
  tar czf "$snapshot_path" -P -- "${files[@]}" || {
    rm -f "$snapshot_path"
    return 1
  }
  if ! printf '%s\n' "$SNAPSHOT_VERSION" > "$snapshot_path.version" ||
     ! chmod 600 "$snapshot_path.version"; then
    rm -f "$snapshot_path" "$snapshot_path.version"
    return 1
  fi
  GR_SNAP_DIR="$SNAP_DIR" bash "$RESTORE" verify "$SNAPSHOT_NAME" || {
    rm -f "$snapshot_path" "$snapshot_path.version"
    return 1
  }
}

restore_snapshot() {
  GR_SNAP_DIR="$SNAP_DIR" bash "$RESTORE" restore "$SNAPSHOT_NAME" --yes
}

rollback_failure() {
  local symptom="$1" cause="$2" fix="$3"
  if restore_snapshot; then
    error_result "$symptom，已自动恢复更新前脚本。" "$cause" "$fix"
    return 0
  fi
  error_result "$symptom，自动恢复失败，快照为 $SNAPSHOT_NAME。" \
    "恢复脚本未能还原快照。" \
    "在软路由本地执行 sudo grayrouter-restore-scripts.sh restore $SNAPSHOT_NAME --yes，并检查输出。"
  return 1
}

apply_update() {
  local status

  [ "$(id -u)" -eq 0 ] || {
    error_result "无法应用脚本包更新。" "更新需要 root 权限。" "使用 sudo 运行更新命令。"
    return 2
  }
  [ -f "$RESTORE" ] || {
    error_result "无法应用脚本包更新。" "找不到脚本快照恢复工具。" "先恢复 grayrouter-restore-scripts.sh，再重试更新。"
    return 12
  }

  if bash "$INSTALLER" --dry-run --noninteractive >/dev/null; then
    :
  else
    status=$?
    error_result "更新前演练未通过，尚未改动脚本。" "安装器 dry-run 返回错误码 $status。" "检查安装器输出并解决检查项后重新预演。"
    return 11
  fi

  if save_snapshot; then
    printf 'UPDATE|SNAPSHOT|%s\n' "$SNAPSHOT_NAME"
  else
    error_result "更新前快照创建或校验失败，更新已取消。" "当前脚本无法安全打包或校验。" "检查快照目录权限和 restore-scripts 工具后重试。"
    return 12
  fi

  if bash "$INSTALLER" --yes --noninteractive; then
    :
  else
    status=$?
    if rollback_failure "脚本包安装失败" "安装器返回错误码 $status。" "检查安装器输出，确认旧脚本已恢复后再重试。"; then
      return 13
    fi
    return 15
  fi

  if bash "$INSTALLER" --verify; then
    printf 'UPDATE|APPLY|OK\n'
    return 0
  else
    status=$?
  fi

  if rollback_failure "更新后的安装自检未通过" "安装器 --verify 返回错误码 $status。" "检查 CHECK 和 VERIFY_SUMMARY 输出，确认旧版本可用后修复并重新预演。"; then
    return 14
  fi
  return 15
}

case "${1:-}" in
  preview)
    [ "$#" -eq 1 ] || { usage; exit 2; }
    if run_preview; then
      printf 'UPDATE|PREVIEW|OK\n'
      exit 0
    else
      status=$?
    fi
    exit "$status"
    ;;
  apply)
    [ "$#" -eq 2 ] && [ "$2" = "--dry-run" ] || { usage; exit 2; }
    apply_update
    exit "$?"
    ;;
  *)
    usage
    exit 2
    ;;
esac
