#!/usr/bin/env bash
# 统一出词入口（可移植；本机/远端 HTTP/SSH 三种后端自动降级）
#
# 用法:
#   doubao-say.sh [-s SESSION_ID] [-p PROMPT] [--stdin] [--backend http|local|ssh]
# 输出:
#   stdout = 台词正文
#   stderr = "BACKEND=<backend used>" / "SESSION=<session_id>"
#
# 配置（可选，默认 $HOME/.config/doubao-say/relay.env）:
#   DOUBAO_SAY_BACKENDS   后端优先级，默认 "http local ssh"
#   DOUBAO_SAY_URL        HTTP 出词服务地址，如 http://YOUR_SERVER_IP:18080
#   DOUBAO_SAY_TOKEN      服务端 X-Token
#   DOUBAO_RELAY_HOST     SSH 中继主机（root@host），DOUBAO_RELAY_KEY 私钥路径
#   DOUBAO_BIN            本机 doubao 可执行路径（默认从 PATH 找）
set -uo pipefail

CONF="${DOUBAO_SAY_CONF:-$HOME/.config/doubao-say/relay.env}"
if [ -f "$CONF" ]; then set -a; . "$CONF"; set +a; fi

BACKENDS="${DOUBAO_SAY_BACKENDS:-http local ssh}"
SESSION=""
PROMPT=""
ONLY=""

while [ $# -gt 0 ]; do
  case "$1" in
    -s|--session) SESSION="${2:-}"; shift 2 ;;
    -p|--prompt)  PROMPT="${2:-}";  shift 2 ;;
    --stdin)      PROMPT="$(cat)";  shift ;;
    --backend)    ONLY="${2:-}";    shift 2 ;;
    --) shift; PROMPT="$*"; break ;;
    *) PROMPT="$1"; shift ;;
  esac
done

[ -n "$ONLY" ] && BACKENDS="$ONLY"
if [ -z "$PROMPT" ]; then echo "ERR: empty prompt" >&2; exit 2; fi

JSON_BODY=$(python3 -c 'import json,sys;print(json.dumps({"prompt":sys.argv[1],"session":sys.argv[2]},ensure_ascii=False))' "$PROMPT" "$SESSION")

try_http() {
  [ -n "${DOUBAO_SAY_URL:-}" ] || return 1
  command -v curl >/dev/null || return 1
  local r t s
  r=$(curl -sf --noproxy '*' -m 250 \
      -H 'Content-Type: application/json' \
      -H "X-Token: ${DOUBAO_SAY_TOKEN:-}" \
      -d "$JSON_BODY" "${DOUBAO_SAY_URL%/}/say" 2>/dev/null) || return 1
  [ -n "$r" ] || return 1
  t=$(printf '%s' "$r" | python3 -c 'import json,sys;d=json.load(sys.stdin);print(d.get("text","") if d.get("ok") else "")' 2>/dev/null)
  [ -n "$t" ] || return 1
  s=$(printf '%s' "$r" | python3 -c 'import json,sys;print(json.load(sys.stdin).get("session",""))' 2>/dev/null)
  echo "BACKEND=http" >&2
  [ -n "$s" ] && echo "SESSION=$s" >&2
  printf '%s\n' "$t"
  return 0
}

try_local() {
  local BIN="${DOUBAO_BIN:-}"
  if [ -z "$BIN" ]; then BIN=$(command -v doubao 2>/dev/null) || return 1; fi
  [ -x "$BIN" ] || return 1
  # 未登录的机器直接跳过，别白等
  ( cd /tmp && timeout 20 "$BIN" model list </dev/null >/dev/null 2>&1 ) || return 1
  local O E SID
  O=$(mktemp); E=$(mktemp)
  ( cd /tmp && if [ -n "$SESSION" ]; then
      timeout 200 "$BIN" --resume "$SESSION" -p "$PROMPT" </dev/null >"$O" 2>"$E"
    else
      timeout 200 "$BIN" -p "$PROMPT" </dev/null >"$O" 2>"$E"
    fi )
  [ -s "$O" ] || { rm -f "$O" "$E"; return 1; }
  echo "BACKEND=local" >&2
  SID=$(grep -o '"session_id":"[0-9]*"' "$E" 2>/dev/null | head -1 | grep -o '[0-9]*')
  [ -n "$SID" ] && echo "SESSION=$SID" >&2
  cat "$O"
  rm -f "$O" "$E"
  return 0
}

try_ssh() {
  [ -n "${DOUBAO_RELAY_HOST:-}" ] || return 1
  local KEY="${DOUBAO_RELAY_KEY:-$HOME/.ssh/doubao_relay}"
  [ -f "$KEY" ] || return 1
  local r
  r=$(printf '%s' "$PROMPT" | timeout 230 ssh -i "$KEY" -o BatchMode=yes -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8 -o LogLevel=ERROR "$DOUBAO_RELAY_HOST" \
        "if [ -n '$SESSION' ]; then /root/doubao-say.sh -s '$SESSION' --stdin; else /root/doubao-say.sh --stdin; fi" 2>/dev/null) || return 1
  [ -n "$r" ] || return 1
  echo "BACKEND=ssh" >&2
  printf '%s\n' "$r"
  return 0
}

for B in $BACKENDS; do
  case "$B" in
    http)  try_http  && exit 0 ;;
    local) try_local && exit 0 ;;
    ssh)   try_ssh   && exit 0 ;;
    *) echo "ERR: unknown backend '$B'" >&2 ;;
  esac
done

echo "ERR: all backends failed (tried: $BACKENDS)" >&2
exit 1
