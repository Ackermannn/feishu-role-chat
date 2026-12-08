#!/usr/bin/env bash
# 自主互聊句数骰：随机 5 / 6 / 7 条（每角色最多 4 句）
# 输出: 5 | 6 | 7
case $(( RANDOM % 10 )) in
  0|1|2|3) echo 5 ;;
  4|5|6|7) echo 6 ;;
  8|9)     echo 7 ;;
esac
