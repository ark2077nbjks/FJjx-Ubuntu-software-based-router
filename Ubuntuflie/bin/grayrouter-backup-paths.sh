#!/usr/bin/env bash

grayrouter_backup_restore_roots() {
  printf '%s\n' etc-grayrouter dnsmasq-shared.d connections meta
}

grayrouter_backup_source_mappings() {
  printf '%s\t%s\n' etc/grayrouter etc-grayrouter
  printf '%s\t%s\n' etc/NetworkManager/dnsmasq-shared.d dnsmasq-shared.d
}

grayrouter_backup_allowed_member() {
  local member=${1#./} root
  [ "$member" = intent.json ] && return 0
  [ "$member" = . ] && return 0
  while IFS= read -r root; do
    case "$member" in
      "$root"|"$root"/*) return 0 ;;
    esac
  done < <(grayrouter_backup_restore_roots)
  return 1
}

# 三个恢复入口共用。每个目标的原件和新件都先放进同盘私有目录。
gr_targets=() gr_stages=() gr_done=0
gr_stage() {
  local src=$1 dst=$2 mode=$3 d parent
  parent=$(dirname -- "$dst") || return 1
  [ -f "$src" ] && [ ! -L "$src" ] && [ ! -L "$dst" ] || return 1
  [ ! -e "$dst" ] || [ -f "$dst" ] || return 1
  [ "$(realpath -m -- "$parent")" = "$parent" ] || return 1
  mkdir -p -- "$parent" || return 1
  d=$(mktemp -d "$parent/.grayrouter.XXXXXX") || return 1
  gr_targets+=("$dst"); gr_stages+=("$d")
  if [ -e "$dst" ]; then
    cp -a -- "$dst" "$d/old" && cmp -s "$dst" "$d/old" || return 1
  fi
  cp -- "$src" "$d/new" && chmod "$mode" "$d/new" && cmp -s "$src" "$d/new"
}

gr_replace() {
  local i d dst
  for i in "${!gr_targets[@]}"; do
    d=${gr_stages[i]} dst=${gr_targets[i]}
    [ ! -L "$dst" ] || return 1
    if [ -f "$d/old" ]; then cmp -s "$d/old" "$dst" || return 1
    else [ ! -e "$dst" ] || return 1; fi
    gr_done=$((i+1))
    mv -fT -- "$d/new" "$dst" || return 1
    [ -f "$dst" ] && [ ! -e "$d/new" ] || return 1
  done
}

gr_finish() {
  local i d dst
  for ((i=${#gr_stages[@]}-1; i>=0; i--)); do
    d=${gr_stages[i]} dst=${gr_targets[i]}
    if ((i<gr_done)); then
      if [ -f "$d/old" ]; then
        mv -fT -- "$d/old" "$dst" || { echo "回滚失败，原件保留在 $d/old" >&2; continue; }
      else
        rm -f -- "$dst" || { echo "回滚失败，请检查新增文件 $dst" >&2; continue; }
      fi
    fi
    rm -rf -- "$d"
  done
}

# 还原点必须能完整读出，且当前文件均有逐字节相同的副本。
gr_verify_pre() {
  local pkg=$1 base=$2
  shift 2
  gzip -t "$pkg" && python3 - "$pkg" "${base:-/}" "$@" <<'PY'
import sys, tarfile
from pathlib import Path
base = Path(sys.argv[2])
with tarfile.open(sys.argv[1], 'r:gz') as archive:
    members = {}
    for item in archive:
        name = item.name.removeprefix('./').lstrip('/')
        if name in members or not (item.isfile() or item.isdir()):
            raise SystemExit('还原点包含重复或特殊成员')
        members[name] = item
    for mapping in sys.argv[3:]:
        src, dest = mapping.split('=', 1)
        root = base / src
        if root.is_symlink(): raise SystemExit('还原点源路径为链接')
        if not root.exists(): continue
        for path in [root, *root.rglob('*')]:
            name = (Path(dest) / path.relative_to(root)).as_posix()
            item = members.get(name)
            if path.is_symlink() or not item or path.is_dir() != item.isdir():
                raise SystemExit('还原点缺少原文件或目录')
            if path.is_file() and path.read_bytes() != archive.extractfile(item).read():
                raise SystemExit('还原点文件不一致')
PY
}
