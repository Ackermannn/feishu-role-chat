#!/usr/bin/env bash
# 后台推演：按段落文件自动连续演完一场，不用等人一句
# 用法: play.sh <段落文件>
# 文件格式: 一行 "hl2|台词" 或 "henglu|台词"；空行 = 换拍，停顿更长
cd "$(dirname "$0")" || exit 1
exec 9>/tmp/talk.lock
flock 9
plan="$1"
first=1
while IFS= read -r line || [ -n "$line" ]; do
  if [ -z "$line" ]; then
    d=$(( RANDOM % 31 + 30 ))   # 换拍 30~60 秒
    sleep "$d"; continue
  fi
  speaker="${line%%|*}"; text="${line#*|}"
  if [ "$first" = "1" ]; then d=$(( RANDOM % 13 + 5 )); first=0
  else
    if [ $(( RANDOM % 100 )) -lt 15 ]; then d=$(( RANDOM % 21 + 35 )); else d=$(( RANDOM % 26 + 6 )); fi
  fi
  sleep "$d"
  bash send.sh -b "$speaker" -t "$text" >> sent.log 2>&1
done < "$plan"
echo "PLAY_DONE $(date '+%H:%M:%S') $(basename "$plan")" >> sent.log
