#!/usr/bin/env bash
# 一条龙：出词 → 发群
#
# 用法:
#   say-send.sh -t '提示词' [-s SESSION] [-b new|hl2|henglu] [-i 人设文件] [--dry] [-c CHAT_ID]
#   say-send.sh -f prompt.txt ...        提示词从文件读
# 例:
#   ./say-send.sh -i persona-feiyu.md -t '群主喊你吃饭，回一句' -b hl2
#
# --dry 只出词不发送（联调用）
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)

BOT="new"
TEXT=""
SESSION=""
PERSONA=""
PROMPT_FILE=""
CHAT=""
DRY=0

while [ $# -gt 0 ]; do
  case "$1" in
    -t) TEXT="${2:-}"; shift 2 ;;
    -s) SESSION="${2:-}"; shift 2 ;;
    -b) BOT="${2:-}"; shift 2 ;;
    -i) PERSONA="${2:-}"; shift 2 ;;
    -f) PROMPT_FILE="${2:-}"; shift 2 ;;
    -c) CHAT="${2:-}"; shift 2 ;;
    --dry) DRY=1; shift ;;
    *) echo "ERR: bad arg $1" >&2; exit 2 ;;
  esac
done

[ -n "$PROMPT_FILE" ] && TEXT="$(cat "$PROMPT_FILE")"
if [ -z "$TEXT" ]; then echo "ERR: need -t or -f" >&2; exit 2; fi

PROMPT="$TEXT"
if [ -n "$PERSONA" ]; then
  [ -f "$PERSONA" ] || [ -f "$HERE/$PERSONA" ] || { echo "ERR: persona not found: $PERSONA" >&2; exit 2; }
  P=$( [ -f "$PERSONA" ] && echo "$PERSONA" || echo "$HERE/$PERSONA" )
  PROMPT="$(cat "$P")"$'\n\n---\n'"$TEXT"
fi

# 出词铁律：不加这行，模型会跑偏成"帮你分析任务"，又慢又带解释
PROMPT="$PROMPT"$'\n\n【输出要求】只输出你要说的那句话本身：不要解释、不要加引号、不要补充说明、不要反问发到哪个群。'

OUT=$(printf '%s' "$PROMPT" | "$HERE/doubao-say.sh" ${SESSION:+-s "$SESSION"} --stdin 2>/tmp/.say-send.err)
RC=$?
if [ $RC -ne 0 ] || [ -z "$OUT" ]; then
  echo "ERR: say failed rc=$RC" >&2
  cat /tmp/.say-send.err >&2
  exit 1
fi

echo "[say] $(grep -E 'BACKEND=' /tmp/.say-send.err | tail -1)" >&2
if [ "$DRY" = "1" ]; then
  echo "$OUT"
  exit 0
fi

if [ -n "$CHAT" ]; then
  "$HERE/send.sh" -b "$BOT" -c "$CHAT" -t "$OUT"
else
  "$HERE/send.sh" -b "$BOT" -t "$OUT"
fi
