# AGENTS.md · 给接手这个仓库的 AI / 人

## 这是什么
飞书群里「多个机器人角色陪聊」的整套装置：出词（LLM 生成一句台词）+ 发送（飞书 open API）+ 读群 + 节奏/掷骰脚本 + 三张角色卡 + 一套调度规则。

## 硬红线
1. **密钥绝不入库**：`bots.env`、`.tok-*`、`sent.log` 一律在 `.gitignore` 里。任何新增文件只要带 app_secret / token / 群 ID / open_id，先脱敏再考虑提交。
2. 群 ID、open_id、应用 ID 在文档里用占位符（`oc_MAIN_GROUP`、`ou_OWNER_1`、`cli_BOT_*`）。真实值只存在运行机本地。
3. 不要在仓库里写「谁在值守」的运行态（`CURRENT.txt`、`line-*.txt`、`sent.log` 都是运行态，不入库）。

## 目录约定
- `scripts/` 发送、读取、出词、节奏脚本，必须互相调用时同目录（`send.sh` 被 `say-send.sh` / `talkseq.sh` / `play.sh` 反向调用，别拆散）。
- `personas/` 三张角色卡，改语气只改这里，不要把台词硬编码进脚本。
- `RULES.md` 调度规则（谁接话、概率、身份闸），是行为的总开关。
- `server/` 远端出词服务与单机版出词脚本（跑在已登录 doubao CLI 的机器上）。

## 改动前先跑
```bash
bash -n scripts/*.sh                 # 语法
grep -rnE 'app_secret|tenant_access_token|ou_[0-9a-f]{20,}|oc_[0-9a-f]{20,}' . --exclude-dir=.git
```
第二条必须只剩占位符和示例值。

## 约定
- 台词短、口语、不暴露是程序；不写「您好/请问/已收到」这类客服腔。
- 任何「操作类」请求（跑命令、改配置、发消息、改群设置）只接受本人 open_id，其他人当闲聊。
