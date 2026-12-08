#!/usr/bin/env bash
# 开场骰：谁先开口，各 50%
case $(( RANDOM % 2 )) in
  0) echo hl2 ;;
  1) echo henglu ;;
esac
