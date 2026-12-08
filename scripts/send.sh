#!/usr/bin/env bash
# 用法: send.sh -b hl2|henglu|new [-n] -t "要发的文本"
# -b 机器人：new = 豆包号（默认），hl2 = 大肥鱼(henglu2)，henglu = 女朋友(HengluBot)
# -n 只取 token 不发消息（自检用）
# -c 覆盖目标群（默认一鲸一露群）
# token 策略：缓存 5400 秒；发送若遇 token 失效自动清缓存重取并重试一次
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ENV_FILE="${FEISHU_ENV_FILE:-$HOME/.config/feishu/bots.env}"
BOT="new"  # 默认：豆包号，主控本人发声
DRY=0
CHAT_OVERRIDE=""
TARGET_CHAT="${FEISHU_TARGET_CHAT:-oc_MAIN_GROUP}"
TEXT=""
while getopts "b:t:c:n" opt; do
  case $opt in
    b) BOT="$OPTARG" ;;
    t) TEXT="$OPTARG" ;;
    c) CHAT_OVERRIDE="$OPTARG" ;;
    n) DRY=1 ;;
    *) echo "bad opt" >&2; exit 2 ;;
  esac
done
set -a; . "$ENV_FILE"; set +a
KEY=$(echo "$BOT" | tr 'a-z' 'A-Z')
eval "APP_ID=\$BOT_${KEY}_APP_ID"
eval "APP_SECRET=\$BOT_${KEY}_APP_SECRET"
if [ -z "${APP_ID:-}" ] || [ -z "${APP_SECRET:-}" ]; then echo "unknown bot: $BOT" >&2; exit 2; fi

CACHE="${FEISHU_RUN_DIR:-$HERE}/.tok-$KEY"
mkdir -p "${FEISHU_RUN_DIR:-$HERE}" 2>/dev/null
TOKEN=""
CODE=""

fetch_token() {
  local tj resp
  tj=$(jq -n --arg a "$APP_ID" --arg s "$APP_SECRET" '{app_id:$a,app_secret:$s}')
  resp=$(curl -s -X POST https://open.feishu.cn/open-apis/auth/v3/tenant_access_token/internal \
    -H 'Content-Type: application/json; charset=utf-8' -d "$tj")
  TOKEN=$(echo "$resp" | jq -r '.tenant_access_token // empty')
  CODE=$(echo "$resp" | jq -r '.code')
  if [ -n "$TOKEN" ]; then
    echo "$(( $(date +%s) + 5400 )) $TOKEN" > "$CACHE"
    chmod 600 "$CACHE"
  fi
}

if [ -f "$CACHE" ]; then
  CEXP=$(cut -d' ' -f1 "$CACHE"); CTK=$(cut -d' ' -f2 "$CACHE")
  NOW=$(date +%s)
  if [ -n "$CTK" ] && [ "$NOW" -lt "$CEXP" ]; then TOKEN="$CTK"; fi
fi
[ -z "$TOKEN" ] && fetch_token
if [ -z "$TOKEN" ]; then echo "TOKEN_FAIL code=$CODE" >&2; exit 1; fi
if [ "$DRY" = "1" ]; then echo "TOKEN_OK bot=$BOT"; exit 0; fi
[ -z "$TEXT" ] && { echo "empty text" >&2; exit 2; }

ACTIVE_CHAT="${CHAT_OVERRIDE:-$TARGET_CHAT}"
MSG=$(jq -n --arg t "$TEXT" --arg cid "$ACTIVE_CHAT" '{receive_id:$cid, msg_type:"text", content:({text:$t}|tojson)}')

C2=""
MID=""
RESP2=""
send_once() {
  RESP2=$(curl -s -X POST 'https://open.feishu.cn/open-apis/im/v1/messages?receive_id_type=chat_id' \
    -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json; charset=utf-8' -d "$MSG")
  C2=$(echo "$RESP2" | jq -r '.code')
  MID=$(echo "$RESP2" | jq -r '.data.message_id // empty')
}

send_once
if [ "$C2" != "0" ] || [ -z "$MID" ]; then
  case "$C2" in
    99991663|99991668|99991661|99991664)
      rm -f "$CACHE"; TOKEN=""
      fetch_token
      [ -n "$TOKEN" ] && send_once
      ;;
  esac
fi

if [ "$C2" = "0" ] && [ -n "$MID" ]; then
  echo "SENT_OK message_id=$MID"
  printf "%s\t%s\t%s\n" "$(date +%H:%M:%S)" "$BOT" "$TEXT" >> "${FEISHU_RUN_DIR:-$HERE}/sent.log"
else
  echo "SEND_FAIL code=$C2 resp=$RESP2" >&2
  exit 1
fi
