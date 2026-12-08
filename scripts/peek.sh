#!/usr/bin/env bash
# 读群最近消息（豆包号 token 具备 im:message 读权限）
set -uo pipefail
source "${FEISHU_ENV_FILE:-$HOME/.config/feishu/bots.env}"
CHAT="${1:-${FEISHU_TARGET_CHAT:-oc_MAIN_GROUP}}"
N="${2:-10}"
TOK=$(curl -s -X POST https://open.feishu.cn/open-apis/auth/v3/tenant_access_token/internal \
 -H 'Content-Type: application/json' \
 -d "{\"app_id\":\"$BOT_NEW_APP_ID\",\"app_secret\":\"$BOT_NEW_APP_SECRET\"}" \
 | python3 -c 'import sys,json;print(json.load(sys.stdin).get("tenant_access_token",""))')
curl -s "https://open.feishu.cn/open-apis/im/v1/messages?container_id_type=chat&container_id=$CHAT&sort_type=ByCreateTimeDesc&page_size=$N" \
 -H "Authorization: Bearer $TOK" | python3 -c '
import sys,json,datetime
d=json.load(sys.stdin)
if d.get("code")!=0: print("READ_FAIL",d.get("code"),d.get("msg")); raise SystemExit
for it in reversed((d.get("data") or {}).get("items",[])):
    t=datetime.datetime.fromtimestamp(int(it["create_time"])/1000).strftime("%H:%M:%S")
    print(t, it["sender"]["id"][:12], it["body"]["content"][:90])
'
