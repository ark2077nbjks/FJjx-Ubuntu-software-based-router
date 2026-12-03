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
