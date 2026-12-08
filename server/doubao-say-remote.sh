#!/usr/bin/env bash
# 单机出词入口：跑在已登录 doubao CLI 的机器上（本仓库里就是阿里云那台），
# 供别的机器 ssh 调用，也可本地直接跑。
# 用法: doubao-say-remote.sh [-s SESSION_ID] "提示词"
# 输出: stdout 为台词正文；stderr 末行为 SESSION=<id>
set -uo pipefail

SESSION=""
PROMPT=""
while [ $# -gt 0 ]; do
  case "$1" in
    -s|--session) SESSION="${2:-}"; shift 2 ;;
    -p|--prompt)  PROMPT="${2:-}";  shift 2 ;;
    --stdin) PROMPT="$(cat)"; shift ;;
    --) shift; PROMPT="$*"; break ;;
    *)  PROMPT="$1"; shift ;;
  esac
done

if [ -z "$PROMPT" ]; then
  echo "ERR: empty prompt" >&2
  exit 2
fi

ERRLOG=$(mktemp)
OUTLOG=$(mktemp)
trap 'rm -f "$ERRLOG" "$OUTLOG"' EXIT

cd /tmp || exit 1
if [ -n "$SESSION" ]; then
  timeout 200 doubao --resume "$SESSION" -p "$PROMPT" </dev/null >"$OUTLOG" 2>"$ERRLOG"
else
  timeout 200 doubao -p "$PROMPT" </dev/null >"$OUTLOG" 2>"$ERRLOG"
fi
RC=$?

cat "$OUTLOG"

SID=$(grep -o '"session_id":"[0-9]*"' "$ERRLOG" 2>/dev/null | head -1 | grep -o '[0-9]*')
[ -n "$SID" ] && echo "SESSION=$SID" >&2

if [ $RC -ne 0 ] && [ ! -s "$OUTLOG" ]; then
  tail -3 "$ERRLOG" >&2
  exit $RC
fi
exit 0
