#!/usr/bin/env bash
# Restore a preserved GrayRouter script package without pruning older snapshots.
set -uo pipefail
umask 077

SNAP_DIR=${GR_SNAP_DIR:-/var/lib/grayrouter/snapshots}
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
RESTORE=${GR_RESTORE_SCRIPT:-}
VERSION_FILE=${GR_VERSION_FILE:-/var/lib/grayrouter/VERSION}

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

rollback_snapshots() {
  local file name had_nullglob=0
  shopt -q nullglob && had_nullglob=1
  shopt -s nullglob
  for file in "$SNAP_DIR"/scripts-*.tar.gz; do
    name=${file##*/}
    [[ "$name" =~ ^scripts-([0-9]+\.[0-9]+\.[0-9]+)\.tar\.gz$ ||
       "$name" =~ ^scripts-[0-9]{8}_[0-9]{6}_pre-(install|update-[0-9]+|rollback)\.tar\.gz$ ]] || continue
    printf '%s\n' "$file"
  done
  [ "$had_nullglob" -eq 1 ] || shopt -u nullglob
}

snapshot_version() {
  local file="$1" name version
  name=${file##*/}
  if [[ "$name" =~ ^scripts-([0-9]+\.[0-9]+\.[0-9]+)\.tar\.gz$ ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  elif [ -r "$file.version" ] && IFS= read -r version < "$file.version" &&
       [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf '%s\n' "$version"
  else
    printf 'unknown\n'
  fi
}

installed_files() {
  local file had_nullglob=0
  shopt -q nullglob && had_nullglob=1
  shopt -s nullglob
  for file in \
    /usr/local/bin/grayrouter-* \
    /opt/grayrouter/bin/grayrouter-* \
    /etc/systemd/system/grayrouter-* \
    /etc/systemd/system/ua3f.service \
    /etc/tmpfiles.d/60-grayrouter.conf; do
    [ -f "$file" ] || [ -L "$file" ] || continue
    printf '%s\n' "$file"
  done | sort -u
  [ "$had_nullglob" -eq 1 ] || shopt -u nullglob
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
      snapshots=$(rollback_snapshots)
      [ -n "$snapshots" ] || say_error 'rollback snapshot not found' 3
      snapshot=$(printf '%s\n' "$snapshots" | xargs -r ls -1t -- 2>/dev/null | head -n 1)
      [ -n "$snapshot" ] || say_error 'rollback snapshot not found' 3
    else
      [[ "$target" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || say_error 'invalid version' 2
      snapshot="$SNAP_DIR/scripts-$target.tar.gz"
      if [ ! -f "$snapshot" ]; then
        snapshot=$(while IFS= read -r file; do
          [ -r "$file.version" ] || continue
          IFS= read -r saved_version < "$file.version" || continue
          [ "$saved_version" = "$target" ] && printf '%s\n' "$file"
        done < <(rollback_snapshots) | xargs -r ls -1t -- 2>/dev/null | head -n 1)
      fi
      [ -n "$snapshot" ] && [ -f "$snapshot" ] || say_error 'version snapshot not found' 3
    fi

    resolved_version=$(snapshot_version "$snapshot")
    snapshot_name=${snapshot##*/}
    bash "$restore" verify "$snapshot_name" >/dev/null 2>&1 || say_error 'version snapshot is invalid' 3

    if [ "$yes" -ne 1 ]; then
      printf 'Restore %s after saving current scripts. Continue? [y/N] ' "$snapshot_name"
      IFS= read -r answer || answer=''
      [ "$answer" = y ] || say_error 'cancelled' 2
    fi

    mapfile -t current_scripts < <(installed_files)
    [ "${#current_scripts[@]}" -gt 0 ] || say_error 'no current scripts to preserve' 4

    pre="$SNAP_DIR/scripts-$(date '+%Y%m%d_%H%M%S')_pre-rollback.tar.gz"
    [ ! -e "$pre" ] || say_error 'pre-rollback snapshot already exists' 4
    tar czf "$pre" -P -- "${current_scripts[@]}" 2>/dev/null || {
      rm -f -- "$pre"
      say_error 'could not save pre-rollback snapshot' 4
    }

    if ! bash "$restore" restore "$snapshot_name" --yes >/dev/null 2>&1; then
      say_error "restore failed; pre-rollback snapshot retained: ${pre##*/}" 5
    fi
    printf '%s\n' "$resolved_version" > "$VERSION_FILE" || say_error 'rollback completed but version marker write failed' 5
    printf 'ROLLBACK_OK|%s|%s\n' "$resolved_version" "${pre##*/}"
    ;;
  *)
    say_error 'usage: list | rollback <X.Y.Z|previous> [--yes]' 2
    ;;
esac
