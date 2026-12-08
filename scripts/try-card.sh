#!/usr/bin/env bash
# 试发“拟系统提示”卡片，三种样式
set -u
. "${FEISHU_ENV_FILE:-$HOME/.config/feishu/bots.env}"
CHAT="${FEISHU_TARGET_CHAT:-oc_MAIN_GROUP}"

TOKEN=$(curl -s -X POST https://open.feishu.cn/open-apis/auth/v3/tenant_access_token/internal \
  -H 'Content-Type: application/json; charset=utf-8' \
  -d "$(jq -n --arg a "$BOT_NEW_APP_ID" --arg s "$BOT_NEW_APP_SECRET" '{app_id:$a,app_secret:$s}')" \
  | jq -r '.tenant_access_token // empty')
[ -z "$TOKEN" ] && { echo "TOKEN_FAIL"; exit 1; }

send_card() {
  local card="$1" label="$2"
  local payload
  payload=$(jq -n --arg cid "$CHAT" --arg card "$card" \
    '{receive_id:$cid, msg_type:"interactive", content:$card}')
  local resp code mid
  resp=$(curl -s -X POST 'https://open.feishu.cn/open-apis/im/v1/messages?receive_id_type=chat_id' \
    -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json; charset=utf-8' -d "$payload")
  code=$(echo "$resp" | jq -r '.code')
  mid=$(echo "$resp" | jq -r '.data.message_id // empty')
  if [ "$code" = "0" ] && [ -n "$mid" ]; then
    echo "OK $label $mid"
  else
    echo "FAIL $label code=$code $(echo "$resp" | jq -r '.msg // empty')"
  fi
}

# 1) note 小字（最接近系统灰字，无头图、字号最小）
CARD1='{"config":{"wide_screen_mode":true},"elements":[{"tag":"note","elements":[{"tag":"plain_text","content":"样式一 · 豆包已上线（note 小灰字）"}]}]}'

# 2) div + notation 小号灰字
CARD2='{"config":{"wide_screen_mode":true},"elements":[{"tag":"div","text":{"tag":"lark_md","content":"<font color='\''grey'\''>样式二 · 规则已更新（小号灰字，无装饰）</font>"},"text_size":"notation"}]}'

# 3) note 带时间戳样式
CARD3='{"config":{"wide_screen_mode":true},"elements":[{"tag":"note","elements":[{"tag":"plain_text","content":"2026-12-08 19:56 · 样式三 · 群设置已确认（模拟时间戳）"}]}]}'

send_card "$CARD1" "note"
send_card "$CARD2" "notation"
send_card "$CARD3" "timestamp"
