#!/usr/bin/env bash
set -u

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
CTL=/usr/local/bin/grayrouter-ctl.sh
GUARD=/usr/local/bin/grayrouter-guard.sh
RESCUE=/usr/local/bin/grayrouter-rescue.sh
PANIC=/usr/local/bin/grayrouter-panic.sh
RESTORE_SCRIPTS=/usr/local/bin/grayrouter-restore-scripts.sh
RUN_DIR=/run/grayrouter
ROLE_CONF=/etc/grayrouter/roles.env
INSTALL=$ROOT_DIR/Ubuntuflie/install.sh
APPLY=0
PASS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0
BLOCK_COUNT=0

usage() {
  printf '用法：sudo bash %s [--apply]\n' "$0"
  printf '默认只读；--apply 会先检查救援通道，再逐项要求输入 YES。\n'
}

for argument in "$@"; do
  case "$argument" in
    --apply) APPLY=1 ;;
    --help|-h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

printf '| ID | 验收项 | 状态 | 证据 |\n'
printf '|---|---|---|---|\n'

report() {
  local id=$1 name=$2 status=$3 evidence=$4
  printf '| %s | %s | %s | %s |\n' "$id" "$name" "$status" "$evidence"
  case "$status" in
    通过) PASS_COUNT=$((PASS_COUNT + 1)) ;;
    失败) FAIL_COUNT=$((FAIL_COUNT + 1)) ;;
    跳过) SKIP_COUNT=$((SKIP_COUNT + 1)) ;;
    阻断) BLOCK_COUNT=$((BLOCK_COUNT + 1)) ;;
  esac
}

confirm_apply() {
  local prompt=$1 answer
  printf '%s\n' "$prompt"
  printf '输入 YES 执行，其他输入取消：'
  read -r answer || return 1
  [ "$answer" = YES ]
}

test_internet_and_dns() {
  local http_status
  command -v curl >/dev/null 2>&1 || return 1
  command -v getent >/dev/null 2>&1 || return 1
  http_status=$(curl -sS --max-time 6 -o /dev/null -w '%{http_code}' https://www.baidu.com 2>/dev/null) || return 1
  [[ "$http_status" =~ ^[23][0-9][0-9]$ ]] || return 1
  getent ahostsv4 www.baidu.com >/dev/null 2>&1
}

# Source: grayrouter-guard.sh accepts the 30-second minimum for guarded changes.
GUARD_DELAY=30

test_ctl_permissions() {
  local configured_user panel_user panel_group dir_meta req_meta writable
  configured_user=$(sed -nE 's/^GR_USER="?([A-Za-z_][A-Za-z0-9_.-]*)"?$/\1/p' /etc/grayrouter/ctl.conf 2>/dev/null | head -n 1)
  panel_user=${configured_user:-root}
  if ! getent passwd "$panel_user" >/dev/null 2>&1; then
    report 1 'ctl 请求权限' '失败' '面板账号未映射到系统用户'
    return
  fi
  panel_group=$(id -gn "$panel_user" 2>/dev/null) || panel_group=
  dir_meta=$(stat -c '%U:%G:%a' "$RUN_DIR" 2>/dev/null) || dir_meta=
  req_meta=$(stat -c '%U:%G:%a' "$RUN_DIR/request" 2>/dev/null) || req_meta=
  writable=0
  if [ "$(id -u)" -eq 0 ] && command -v runuser >/dev/null 2>&1; then
    runuser -u "$panel_user" -- test -w "$RUN_DIR/request" >/dev/null 2>&1 && writable=1
  fi
  if [ "$dir_meta" = "root:$panel_group:750" ] &&
     [ "$req_meta" = "root:$panel_group:660" ] &&
     [ "$writable" -eq 1 ]; then
    report 1 'ctl 请求权限' '通过' '目录 750、请求文件 660，面板账号具备写权限'
  elif [ "$writable" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
    report 1 'ctl 请求权限' '阻断' '需以 root 运行，才能只读核验面板账号的文件访问权限'
  else
    report 1 'ctl 请求权限' '失败' '目录属主/属组/权限或面板账号写权限不符合要求'
  fi
}

test_ctl_validation() {
  local valid_rc=0 attack_rc=0
  if [ ! -r "$CTL" ]; then
    report 2 'ctl 白名单与攻击输入' '失败' '找不到已安装的 ctl 校验入口'
    return
  fi
  GRAYROUTER_CTL_VALIDATE=1 bash "$CTL" --validate t2-safe dev-list >/dev/null 2>&1 || valid_rc=$?
  GRAYROUTER_CTL_VALIDATE=1 bash "$CTL" --validate t2-safe dev-block '00:00:00:00:00:00;id' >/dev/null 2>&1 || attack_rc=$?
  if [ "$valid_rc" -eq 0 ] && [ "$attack_rc" -ne 0 ]; then
    report 2 'ctl 白名单与攻击输入' '通过' '只读命令通过参数校验，含 shell 元字符的 MAC 参数被拒绝'
  else
    report 2 'ctl 白名单与攻击输入' '失败' '只读命令或恶意参数校验结果不符合预期'
  fi
}

test_offline_installer_probe() {
  local temp_dir output verify_rc
  if [ "$(id -u)" -ne 0 ]; then
    report 10 '安装器离线 curl 自检' '跳过' 'install.sh --verify 需要 root；未执行任何安装步骤'
    return
  fi
  if [ ! -r "$INSTALL" ]; then
    report 10 '安装器离线 curl 自检' '失败' '找不到仓库 Ubuntuflie/install.sh'
    return
  fi
  if [ ! -d "$RUN_DIR" ]; then
    report 10 '安装器离线 curl 自检' '跳过' '运行目录不存在；未在系统临时目录写入故障替身'
    return
  fi
  temp_dir=$(mktemp -d "$RUN_DIR/field-test.XXXXXX" 2>/dev/null) || {
    report 10 '安装器离线 curl 自检' '失败' '无法创建短期 curl 故障替身'
    return
  }
  printf '#!/bin/sh\nexit 7\n' > "$temp_dir/curl"
  chmod 700 "$temp_dir/curl"
  output=$(PATH="$temp_dir:$PATH" bash "$INSTALL" --verify 2>&1)
  verify_rc=$?
  rm -rf -- "$temp_dir"
  if printf '%s' "$output" | grep -Fq 'CHECK|出口连通|fail|HTTP 000'; then
    report 10 '安装器离线 curl 自检' '通过' "隔离的 curl 失败被 --verify 识别，退出码 $verify_rc"
  else
    report 10 '安装器离线 curl 自检' '失败' '离线替身未触发安装器预期的出口失败结果'
  fi
}

test_ctl_permissions
test_ctl_validation

if test_internet_and_dns; then
  report 3 '第六道外网与 DNS 验证门' '通过' 'HTTPS 探测和 DNS 解析均成功'
else
  report 3 '第六道外网与 DNS 验证门' '失败' 'HTTPS 探测或 DNS 解析失败'
fi

guard_ready=1
if [ ! -x "$GUARD" ] || ! command -v systemd-run >/dev/null 2>&1; then
  guard_ready=0
fi
if [ -e "$RUN_DIR/guard.state" ]; then
  report 7 '验证门失败后的自动回滚' '阻断' '已有待确认守卫，保留现有状态'
  guard_ready=0
elif [ "$guard_ready" -eq 0 ]; then
  report 7 '验证门失败后的自动回滚' '失败' '守卫脚本或 systemd-run 不可用'
elif [ "$APPLY" -eq 0 ]; then
  report 7 '验证门失败后的自动回滚' '跳过' '守卫可用；不确认后的自动回滚只在 --apply 下验证'
fi

rescue_ready=1
for path in "$RESCUE" "$PANIC" "$RESTORE_SCRIPTS"; do
  [ -x "$path" ] || rescue_ready=0
done
restore_snapshots=0
if compgen -G '/var/lib/grayrouter/snapshots/scripts-*.tar.gz' >/dev/null; then
  restore_snapshots=1
fi

apply_gate=1
if [ "$APPLY" -eq 1 ]; then
  if [ "$(id -u)" -ne 0 ] || [ ! -t 0 ] || [ -n "${SSH_CONNECTION:-}" ] ||
     [ "$rescue_ready" -ne 1 ] || [ "$guard_ready" -ne 1 ] ||
     ! test_internet_and_dns; then
    apply_gate=0
  fi
  if [ "$apply_gate" -eq 1 ]; then
    printf '# --apply 门槛：通过（本地 root 终端、救援工具、外网与 DNS 均可用）\n'
  else
    printf '# --apply 门槛：阻断（需本地 root 终端、可用救援工具、空闲守卫及可用外网/DNS）\n'
  fi
fi

if [ "$APPLY" -eq 0 ]; then
  if [ "$rescue_ready" -eq 1 ]; then
    report 9 'rescue / panic / restore-scripts' '跳过' '三个入口均存在；默认只读，未执行'
  else
    report 9 'rescue / panic / restore-scripts' '失败' '一个或多个救援入口缺失或不可执行'
  fi
elif [ "$apply_gate" -eq 0 ]; then
  if [ "$guard_ready" -eq 1 ]; then
    report 7 '验证门失败后的自动回滚' '阻断' '救援通道门槛未通过，未布防'
    report 8 'rescue / panic / restore-scripts' '阻断' '救援通道门槛未通过，未执行改动项'
  else
    report 8 'rescue / panic / restore-scripts' '阻断' '守卫或救援通道门槛未通过，未执行改动项'
  fi
else
  apply_stop=0
  apply_failed=0
  apply_skipped=0
  if confirm_apply '将用 30 秒守卫窗口验证 roles 配置的超时回滚；窗口内不要修改网络角色。'; then
    old_roles=$(if [ -f "$ROLE_CONF" ]; then cksum "$ROLE_CONF" | awk '{print $1 ":" $2}'; else printf absent; fi)
    bash "$GUARD" arm "$GUARD_DELAY" roles >/dev/null 2>&1
    arm_rc=$?
    guard_id=$(sed -n 's/^id=//p' "$RUN_DIR/guard.state" 2>/dev/null)
    deadline=$(sed -n 's/^deadline=//p' "$RUN_DIR/guard.state" 2>/dev/null)
    if [ "$arm_rc" -ne 0 ] || [ -z "$guard_id" ] || ! [[ "$deadline" =~ ^[0-9]+$ ]]; then
      report 7 '验证门失败后的自动回滚' '失败' '守卫未能建立有效的超时回滚'
      apply_stop=1
      apply_failed=1
    else
      wait_seconds=$((deadline - $(date +%s)))
      [ "$wait_seconds" -gt 0 ] && sleep "$wait_seconds"
# Source: the guard command's documented default window is 120 seconds.
      poll_deadline=$((deadline + 120))
      while [ -e "$RUN_DIR/guard.state" ] && [ "$(date +%s)" -lt "$poll_deadline" ]; do
        sleep 1
      done
      new_roles=$(if [ -f "$ROLE_CONF" ]; then cksum "$ROLE_CONF" | awk '{print $1 ":" $2}'; else printf absent; fi)
      if [ ! -e "$RUN_DIR/guard.state" ] && [ "$old_roles" = "$new_roles" ] && test_internet_and_dns; then
        report 7 '验证门失败后的自动回滚' '通过' '未确认守卫到期并清理状态，roles 快照一致，外网与 DNS 可用'
      else
        [ -n "$guard_id" ] && bash "$GUARD" fire "$guard_id" >/dev/null 2>&1 || true
        report 7 '验证门失败后的自动回滚' '失败' '守卫未按期回滚，或配置/外网/DNS 检查未通过'
        apply_stop=1
        apply_failed=1
      fi
    fi
  else
    report 7 '验证门失败后的自动回滚' '跳过' '操作者取消守卫测试'
    apply_skipped=1
  fi

  action_result() {
    local label=$1 script=$2 result
    shift 2
    if [ "$apply_stop" -eq 1 ]; then
      printf '%s=阻断 ' "$label"
      return
    fi
    if ! confirm_apply "即将执行 $label；执行后会立即检查外网与 DNS。"; then
      printf '%s=跳过 ' "$label"
      apply_skipped=1
      return
    fi
    bash "$script" "$@" >/dev/null 2>&1
    result=$?
    if [ "$result" -eq 0 ] && test_internet_and_dns; then
      printf '%s=通过 ' "$label"
    else
      printf '%s=失败 ' "$label"
      apply_stop=1
      apply_failed=1
    fi
  }

  if [ "$rescue_ready" -ne 1 ]; then
    report 8 'rescue / panic / restore-scripts' '失败' '一个或多个救援入口缺失或不可执行'
  elif [ "$apply_stop" -eq 1 ]; then
    report 8 'rescue / panic / restore-scripts' '阻断' '前一项回滚未通过，已停止后续改动'
  else
    printf '# 改动项：\n'
    action_result rescue "$RESCUE"
    action_result panic "$PANIC" auto
    if [ "$restore_snapshots" -eq 1 ]; then
      action_result restore-scripts "$RESTORE_SCRIPTS" restore latest --yes
    else
      printf 'restore-scripts=跳过 '
      apply_skipped=1
    fi
    printf '\n'
    if [ "$apply_failed" -eq 1 ]; then
      report 8 'rescue / panic / restore-scripts' '失败' '至少一个入口执行失败，或其后的外网/DNS 验证失败'
    elif [ "$apply_skipped" -eq 1 ]; then
      report 8 'rescue / panic / restore-scripts' '跳过' '至少一个入口未执行；逐项结果见上方'
    else
      report 8 'rescue / panic / restore-scripts' '通过' '三个入口均执行；每个入口后均验证外网与 DNS'
    fi
  fi
fi

test_offline_installer_probe

printf '\n通过：%s，失败：%s，跳过：%s，阻断：%s\n' \
  "$PASS_COUNT" "$FAIL_COUNT" "$SKIP_COUNT" "$BLOCK_COUNT"
[ "$FAIL_COUNT" -eq 0 ] && [ "$BLOCK_COUNT" -eq 0 ]
