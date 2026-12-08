#!/usr/bin/env bash
# 自主互聊连发器：按随机间隔把台词依次发出去，让节奏像真人你来我往
# 用法: talkseq.sh "hl2|台词一" "henglu|台词二" ...
# 间隔规则：首条等 5~20 秒；之后每条等 5~35 秒；有 12% 概率插一次 40~60 秒长停顿
cd "$(dirname "$0")" || exit 1
exec 9>/tmp/talk.lock
flock 9
first=1
for pair in "$@"; do
  speaker="${pair%%|*}"; text="${pair#*|}"
  if [ "$first" = "1" ]; then
    d=$(( RANDOM % 16 + 5 )); first=0
  else
    if [ $(( RANDOM % 100 )) -lt 12 ]; then
      d=$(( RANDOM % 21 + 40 ))
    else
      d=$(( RANDOM % 31 + 5 ))
    fi
  fi
  sleep "$d"
  bash send.sh -b "$speaker" -t "$text" >> sent.log 2>&1
done
echo "TALKSEQ_DONE $(date '+%H:%M:%S')" >> sent.log
