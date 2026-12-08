#!/usr/bin/env bash
# 自主互聊骰：群主每条消息额外掷一次，10% 触发两角色自己聊起来
# 用法：talk.sh [pct]   默认 50
# 输出：talk | silent
pct="${1:-50}"
r=$((RANDOM % 100))
if [ "$r" -lt "$pct" ]; then echo talk; else echo silent; fi
