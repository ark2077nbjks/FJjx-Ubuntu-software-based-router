#!/usr/bin/env bash
# 预检门：交付前先跑，机械问题自己先清掉，不要占复核机器人的时间。
# 用法：bash tools/precheck.sh        全部
#       bash tools/precheck.sh shell  只跑脚本语法
# 只读：不改任何文件，不连软路由。
cd "$(dirname "$0")/.." || exit 2
fail=0
OUT="${TMPDIR:-${TEMP:-/tmp}}/precheck.$$.out"
trap 'rm -f "$OUT"' EXIT
step() { printf '%-28s' "$1"; shift; if "$@" >"$OUT" 2>&1; then echo "OK"; else echo "FAIL"; if grep -qE 'error|错误' "$OUT"; then grep -E 'error|错误' "$OUT" | sort -u | head -8 | cut -c1-200; else sed -n '1,5p' "$OUT" | cut -c1-160; fi; fail=1; fi; }
what="${1:-all}"
if [ "$what" = all ] || [ "$what" = shell ]; then
  for f in Ubuntuflie/bin/*.sh Ubuntuflie/*.sh tools/*.sh; do [ -f "$f" ] && step "bash -n $(basename "$f")" bash -n "$f"; done
  for f in Ubuntuflie/bin/*.py; do [ -f "$f" ] && step "py_compile $(basename "$f")" python3 -m py_compile "$f"; done
fi
if [ "$what" = all ] || [ "$what" = ctl ]; then step "test-ctl-validate" bash tools/test-ctl-validate.sh; fi
if [ "$what" = all ] || [ "$what" = dotnet ]; then
  step "dotnet build (Debug)" dotnet build Windowsfile/src/NetPanel.csproj --no-restore -v q
fi
echo "---"; [ $fail = 0 ] && echo "预检通过：可以交复核" || echo "预检未通过：先修再交（并行中途的 build 失败请等其他线停写后重跑）"
exit $fail
