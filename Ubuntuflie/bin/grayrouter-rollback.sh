#!/usr/bin/env bash
# Restore a preserved GrayRouter script package without pruning older snapshots.
set -uo pipefail
umask 077

SNAP_DIR=${GR_SNAP_DIR:-/var/lib/grayrouter/snapshots}
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
RESTORE=${GR_RESTORE_SCRIPT:-}

say_error() {
  printf 'ROLLBACK_ERROR|%s\n' "$1" >&2
  exit "$2"
}

restore_script() {
  local candidate
  if [ -n "$RESTORE" ] && [ -f "$RESTORE" ]; then
    printf '%s\n' "$RESTORE"
    return 0
  fi

  for candidate in \
    "$SCRIPT_DIR/grayrouter-restore-scripts.sh" \
    /usr/local/bin/grayrouter-restore-scripts.sh \
    /opt/grayrouter/bin/grayrouter-restore-scripts.sh; do
    if [ -f "$candidate" ]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

version_snapshots() {
  local file name
  for file in "$SNAP_DIR"/scripts-*.tar.gz; do
    [ -f "$file" ] || continue
    name=${file##*/}
    [[ "$name" =~ ^scripts-([0-9]+\.[0-9]+\.[0-9]+)\.tar\.gz$ ]] || continue
    printf '%s\n' "$file"
  done
}

case "${1:-}" in
  list)
    [ "$#" -eq 1 ] || say_error 'usage: list | rollback <X.Y.Z|previous> [--yes]' 2
    restore=$(restore_script) || say_error 'restore helper unavailable' 5
    exec bash "$restore" list
    ;;
  rollback)
    [ "$#" -ge 2 ] && [ "$#" -le 3 ] || say_error 'usage: rollback <X.Y.Z|previous> [--yes]' 2
    target=$2
    yes=0
    if [ "$#" -eq 3 ]; then
      [ "$3" = '--yes' ] || say_error 'invalid option' 2
      yes=1
    fi
    [ "$(id -u)" -eq 0 ] || say_error 'root required' 5
    restore=$(restore_script) || say_error 'restore helper unavailable' 5

    if [ "$target" = previous ]; then
      snapshots=$(version_snapshots)
      [ -n "$snapshots" ] || say_error 'version snapshot not found' 3
      snapshot=$(printf '%s\n' "$snapshots" | xargs -r ls -1t -- 2>/dev/null | head -n 1)
      [ -n "$snapshot" ] || say_error 'version snapshot not found' 3
      target=${snapshot##*/}
      target=${target#scripts-}
      target=${target%.tar.gz}
    else
      [[ "$target" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || say_error 'invalid version' 2
      snapshot="$SNAP_DIR/scripts-$target.tar.gz"
      [ -f "$snapshot" ] || say_error 'version snapshot not found' 3
    fi

    matches=0
    for file in "$SNAP_DIR"/scripts-*.tar.gz; do
      [ -f "$file" ] || continue
      case "${file##*/}" in
        *"$target"*) matches=$((matches + 1)) ;;
      esac
    done
    [ "$matches" -eq 1 ] || say_error 'version snapshot is ambiguous' 3
    bash "$restore" verify "$target" >/dev/null 2>&1 || say_error 'version snapshot is invalid' 3

    if [ "$yes" -ne 1 ]; then
      printf 'Restore scripts-%s.tar.gz after saving current scripts. Continue? [y/N] ' "$target"
      IFS= read -r answer || answer=''
      [ "$answer" = y ] || say_error 'cancelled' 2
    fi

    shopt -s nullglob
    current_scripts=(/usr/local/bin/grayrouter-*.sh /opt/grayrouter/bin/grayrouter-*.sh)
    shopt -u nullglob
    [ "${#current_scripts[@]}" -gt 0 ] || say_error 'no current scripts to preserve' 4

    pre="$SNAP_DIR/scripts-$(date '+%Y%m%d_%H%M%S')_pre-rollback.tar.gz"
    [ ! -e "$pre" ] || say_error 'pre-rollback snapshot already exists' 4
    tar czf "$pre" -P -- "${current_scripts[@]}" 2>/dev/null || {
      rm -f -- "$pre"
      say_error 'could not save pre-rollback snapshot' 4
    }

    if ! bash "$restore" restore "$target" --yes >/dev/null 2>&1; then
      say_error "restore failed; pre-rollback snapshot retained: ${pre##*/}" 5
    fi
    printf 'ROLLBACK_OK|%s|%s\n' "$target" "${pre##*/}"
    ;;
  *)
    say_error 'usage: list | rollback <X.Y.Z|previous> [--yes]' 2
    ;;
esac
