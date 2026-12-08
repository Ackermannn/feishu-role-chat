#!/bin/sh
# 露露主动插话骰：owner=群主消息(60%) other=其他人消息(30%)
case "$1" in
  owner) P=60 ;;
  other) P=30 ;;
  *) P=30 ;;
esac
python3 -c "import random,sys;r=random.randint(1,100);print('lulu' if r<=$P else 'silent')"
