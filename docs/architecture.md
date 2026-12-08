# 架构说明（技术说明）

> 本文面向接手本仓库的开发者 / AI，说明「多机器人角色陪聊」装置的组件划分、接话时序、出词降级链、节奏随机参数、运行态文件、部署拓扑与故障排查。
> 文中所有概率、超时、秒数均取自 `scripts/`、`server/` 源码或 `docs/deploy-aliyun.md` 实测记录；群 ID、open_id、应用 ID、服务器 IP 一律使用占位符。

## 1. 总览

整套装置分四层：

- **调度层**：规则在 `RULES.md`（谁接、概率、身份闸、边界）；掷骰由 `roll.sh` / `roll2.sh` / `talk.sh` / `talkplan.sh` / `openroll.sh` 完成。
- **出词层**：`doubao-say.sh` 统一入口，`http → local → ssh` 三后端自动降级；`say-send.sh` 把出词和发送串成一条龙；`server/` 是远端出词服务与单机出词脚本。
- **发送 / 读取层**：`send.sh` 取 token 并发文本消息；`peek.sh` 读群最近消息；`try-card.sh` 试发卡片。
- **角色层**：`personas/` 三张角色卡（大肥鱼、露露、豆包），语气只改角色卡，不硬编码进脚本。

身份与群均为占位符：目标群 `oc_MAIN_GROUP`，露露私聊 `oc_DM_LULU`，授权 open_id `ou_OWNER_1` / `ou_OWNER_2`，机器人应用 `cli_BOT_*`。

## 2. 组件职责表

每个脚本一行。依赖列指运行时必需的外部命令；副作用文件列指持久化或跨调用留下的文件（临时文件单独注明）。

| 文件 | 用途 | 关键参数 | 依赖 | 副作用文件 |
|---|---|---|---|---|
| `scripts/send.sh` | 取 `tenant_access_token` 并向群里发文本消息；`-n` 只验 token 不发送 | `-b new\|hl2\|henglu`（默认 `new`）；`-t` 文本；`-c` 覆盖目标群；`-n` 只验 token | jq、curl | `.tok-<KEY>` token 缓存；`sent.log` 追加一行 |
| `scripts/peek.sh` | 调读消息 API 拉群最近消息，事件漏推时核对上下文 | `$1` 群 ID（默认 `${FEISHU_TARGET_CHAT:-oc_MAIN_GROUP}`）；`$2` 条数（默认 10） | curl、python3 | 无持久写入 |
| `scripts/doubao-say.sh` | 统一出词入口，三后端自动降级；stdout 出台词，stderr 标 `BACKEND=` / `SESSION=` | `-s SESSION`；`-p/--prompt`；`--stdin`；`--backend http\|local\|ssh` | curl（http）、python3（JSON 解析）、doubao CLI（local）、ssh（ssh） | local 分支用 mktemp 临时文件，结束即删 |
| `scripts/say-send.sh` | 出词 → 发送一条龙；可拼人设卡，`--dry` 只出词不发 | `-t` / `-f` 提示词；`-s` 会话；`-b` 机器人；`-i` 人设文件；`-c` 群；`--dry` | bash；反向调 `doubao-say.sh`、`send.sh` | `/tmp/.say-send.err`；经 `send.sh` 写 `sent.log` |
| `scripts/talk.sh` | 自主互聊骰：掷中则两角色自己开场聊 | `$1` 百分比（默认 50）；输出 `talk` / `silent` | bash `$RANDOM` | 无 |
| `scripts/talkseq.sh` | 互聊连发器：按随机间隔把多句台词依次发出 | 位置参数：`speaker\|台词` 多对 | bash、`flock`、`send.sh` | `/tmp/talk.lock`（flock 互斥）；`sent.log`；末尾写 `TALKSEQ_DONE` |
| `scripts/talkplan.sh` | 自主互聊句数骰：随机定 5 / 6 / 7 条 | 无参数；输出 `5` / `6` / `7` | bash `$RANDOM` | 无 |
| `scripts/play.sh` | 后台推演：按段落文件自动演完一场，不等群主回 | `$1` 段落文件（一行 `bot\|台词`，空行换拍） | bash、`flock`、`send.sh` | `/tmp/talk.lock`；`sent.log`；末尾写 `PLAY_DONE` |
| `scripts/roll.sh` | 露露主动插话骰 | `owner`（群主消息，60）/ `other`（其他人，30）；输出 `lulu` / `silent` | python3 `random` | 无 |
| `scripts/roll2.sh` | 大肥鱼接露露话骰 | 无参数；50% 输出 `dfy`，否则 `silent` | python3 `random` | 无 |
| `scripts/openroll.sh` | 开场骰：一场戏谁先开口 | 无参数；输出 `hl2` / `henglu`，各半 | bash `$RANDOM` | 无 |
| `scripts/try-card.sh` | 试发三种「拟系统提示」卡片样式（note / notation / 时间戳） | 无参数；目标群读 `${FEISHU_TARGET_CHAT:-oc_MAIN_GROUP}` | jq、curl | 无持久写入 |
| `server/doubao-say-server.py` | 明文 HTTP 出词服务，收到请求后转子进程调出词脚本 | 环境变量 `SAY_TOKEN`、`SAY_PORT`（默认 18080）、`SAY_SCRIPT`（默认 `/root/doubao-say.sh`） | python3 标准库；子进程调出词脚本 | 无 |
| `server/doubao-say-remote.sh` | 单机出词入口：供 ssh 远程调用，也可本地直跑 | `-s SESSION`；`-p/--prompt`；`--stdin` | bash、doubao CLI、`timeout` | mktemp 临时文件，`trap EXIT` 清理 |

可移植性现状（相对原始绝对路径的改动）：

- `send.sh` 用 `HERE=$(cd "$(dirname "$0")" && pwd)` 定位自身目录；凭证走 `${FEISHU_ENV_FILE:-$HOME/.config/feishu/bots.env}`；token 缓存与 `sent.log` 走 `${FEISHU_RUN_DIR:-$HERE}`。
- `peek.sh`、`try-card.sh` 默认群走 `${FEISHU_TARGET_CHAT:-oc_MAIN_GROUP}`。
- `say-send.sh`、`talkseq.sh`、`play.sh` 之间同目录反向调用，拆散会断链（见 `AGENTS.md` 目录约定）。

## 3. 一次接话的运行时序

### 3.1 文字流程

1. **消息到达**：事件任务把群消息推给值守会话；事件漏推时先用 `peek.sh [chat_id] [条数]` 拉最近消息核对上下文。
2. **身份闸**：按 `RULES.md` §6 判断发送者是否为 `ou_OWNER_1` / `ou_OWNER_2`；非授权 id 只当闲聊，不执行操作类请求。被 @ 或被点名一律 100% 必回，不受概率限制。
3. **调度掷骰**（按 `RULES.md` 现行规则）：
   - 露露插话：`roll.sh owner`（群主消息，60%）/ `roll.sh other`（其他人消息，30%）；
   - 大肥鱼接露露：`roll2.sh`（50%）；
   - 自主互聊：`talk.sh`（默认 50%），中了再由 `talkplan.sh` 定句数（5 / 6 / 7）、`openroll.sh` 定开场角色；
   - 没掷中且未被点名 → 静默。
4. **出词**：`say-send.sh -t "情境" [-i 人设文件] [-s SESSION]` 拼好提示词（末尾强制附加「只输出台词本身」的输出要求），调 `doubao-say.sh` 按降级链取词。
5. **发送**：`send.sh -b hl2|henglu|new -t "台词"` 取 token（命中缓存则复用），POST 到 `im/v1/messages`。
6. **写日志**：成功打印 `SENT_OK message_id=<id>` 并向 `sent.log` 追加一行；失败打印 `SEND_FAIL code=...`，命中 token 类错误码则清缓存重取、重发一轮。

### 3.2 ASCII 时序图

```
群消息 / 事件到达
  │
  ├─（可选）peek.sh 核对最近上下文
  ▼
调度身份闸：ou_OWNER_1 / ou_OWNER_2？
  │
  ├─ 被 @ / 被点名 ──────────────► 100% 必回
  ├─ roll.sh  owner/other ───────► lulu / silent（60% / 30%）
  ├─ roll2.sh ──────────────────► dfy / silent（50%）
  ├─ talk.sh ────────────────────► talk / silent（50%）
  │                                   ├─ talkplan.sh 定 5/6/7 句
  │                                   └─ openroll.sh 定 hl2 / henglu 开场
  ▼
say-send.sh -t 情境 [-i 人设] [-s session] [--dry]
  ▼
doubao-say.sh：http ──► local ──► ssh（按配置顺序降级）
  ▼
send.sh -b hl2|henglu|new -t 台词
  ▼
sent.log：HH:MM:SS ⇥ bot ⇥ 原文（成功）/ SEND_FAIL（失败）
```

## 4. 出词三后端降级链

降级逻辑全部取自 `scripts/doubao-say.sh`。后端优先级由 `DOUBAO_SAY_BACKENDS` 配置，默认 `http local ssh`；`--backend` 参数可强制只跑某一个后端。配置文件路径为 `DOUBAO_SAY_CONF`（默认 `$HOME/.config/doubao-say/relay.env`）。

### 4.1 后端一览

| 顺序 | 后端 | 启用前置条件 | 超时 / 限制 | 跳过条件 |
|---|---|---|---|---|
| 1 | `http` | `DOUBAO_SAY_URL` 非空，且本机有 `curl` | `curl -sf --noproxy '*' -m 250`，POST `${URL%/}/say`，带 `X-Token` 头 | 无 URL / 无 curl / 请求失败 / 响应空 / JSON 里 `ok` 不为真或 `text` 为空 |
| 2 | `local` | 找到 `doubao` 可执行（`DOUBAO_BIN` 或 PATH），且文件可执行 | 预检 `timeout 20 doubao model list`；主调用 `timeout 200 doubao [-s SESSION --resume] -p PROMPT` | 预检失败（未登录的机器直接跳过，不白等）/ 主调用超时或输出文件为空 |
| 3 | `ssh` | `DOUBAO_RELAY_HOST` 非空，私钥文件存在（`DOUBAO_RELAY_KEY`，默认 `$HOME/.ssh/doubao_relay`） | `timeout 230 ssh`；`ConnectTimeout=8`；`BatchMode=yes`、`StrictHostKeyChecking=no`、`UserKnownHostsFile=/dev/null`、`LogLevel=ERROR`；远端跑 `/root/doubao-say.sh --stdin`（带 session 加 `-s`） | 无主机 / 无私钥 / ssh 失败 / 远端输出为空 |

### 4.2 失败跳过逻辑

- 主循环按 `$BACKENDS` 逐个尝试：某后端成功则打印 `BACKEND=<后端>`（必要时 `SESSION=<id>`）到 stderr，stdout 输出台词，`exit 0`。
- 任一后端前置不满足、命令失败、输出为空，都只 `return 1` 跳过到下一个，不中断整体流程。
- 三个后端全部失败后，stderr 输出 `ERR: all backends failed (tried: $BACKENDS)`，`exit 1`。
- 提示词为空直接 `exit 2`：`ERR: empty prompt`；配置了未知后端名则报 `ERR: unknown backend '<名>'`。

### 4.3 HTTP 服务端对照（`server/doubao-say-server.py`）

- `GET /health` 返回 `{"ok": true, "svc": "doubao-say"}`；`POST /say` 接收 `{"prompt": "...", "session": "可选"}`。
- 子进程调出词脚本，`subprocess.run(..., timeout=240)`；超时回 504 `timeout`；stdout 为空回 502 `empty output`（附 stderr 末 3 行）。
- 配了 `SAY_TOKEN` 时校验 `X-Token`，不匹配回 403 `bad token`；JSON 解析失败或 prompt 为空回 400。
- 成功回 `{"ok": true, "text": "...", "session": "..."}`；session id 从子进程 stderr 的 `SESSION=` 行提取。

## 5. 节奏与随机参数表

下列百分比与 sleep 区间逐个核对自源码；`RANDOM % N + M` 对应区间为 `[M, M+N-1]`。

| 脚本 | 首条间隔 | 后续常规间隔 | 长停顿 / 特殊概率 | 出处 |
|---|---|---|---|---|
| `talkseq.sh`（互聊连发） | 5~20 秒（`RANDOM % 16 + 5`） | 5~35 秒（`RANDOM % 31 + 5`） | 12% 概率插一次 40~60 秒（`RANDOM % 21 + 40`） | 脚本头注释与循环体 |
| `play.sh`（后台推演） | 5~17 秒（`RANDOM % 13 + 5`） | 6~31 秒（`RANDOM % 26 + 6`） | 15% 概率 35~55 秒（`RANDOM % 21 + 35`）；空行换拍停 30~60 秒（`RANDOM % 31 + 30`） | 循环体 `read` 分支 |
| `talk.sh`（自主互聊骰） | — | — | 默认 50%：`RANDOM % 100 < pct` 出 `talk`，否则 `silent`；`pct` 可由首个参数覆盖 | `pct="${1:-50}"` |
| `talkplan.sh`（句数骰） | — | — | 5 句 4/10（余数 0~3）、6 句 4/10（余数 4~7）、7 句 2/10（余数 8~9） | `RANDOM % 10` 分支 |
| `roll.sh`（露露插话骰） | — | — | `owner` 60%、`other` 及未识别入参 30%；`random.randint(1,100) <= P` 出 `lulu` | `case "$1"` 赋值 |
| `roll2.sh`（大肥鱼接露露） | — | — | 50%：`randint(1,100) <= 50` 出 `dfy`，否则 `silent` | 单行 python3 |
| `openroll.sh`（开场骰） | — | — | `hl2` / `henglu` 各 50%（`RANDOM % 2`） | `case` 二分 |

补充规则（来自 `RULES.md`，非脚本数值）：两人互聊每边 10 句封顶；成串推进时一个节点 2~5 句（小拍 2~3、大拍 4~5）；后台推演一次最多自推 2 句 + 抛一个问题就停。

## 6. 运行态文件表

以下文件均为运行时生成，已在 `.gitignore` 中排除，不入库。

| 文件 | 写入方 | 格式 / 策略 |
|---|---|---|
| `.tok-<KEY>` | `send.sh` | token 缓存，一行：`<过期时间戳> <token>`；过期时间 = `now + 5400` 秒；读取时仅当 `NOW < CEXP` 才复用；失效码触发重取前 `rm -f` 清缓存；文件权限 `chmod 600`；路径 `${FEISHU_RUN_DIR:-$HERE}/.tok-$KEY`，`<KEY>` 为 `-b` 名称大写 |
| `sent.log` | `send.sh` / `talkseq.sh` / `play.sh` | 三列、Tab 分隔：`HH:MM:SS` ⇥ bot 名 ⇥ 台词原文（`printf "%s\t%s\t%s\n"`）；`talkseq.sh` 末尾追加 `TALKSEQ_DONE <时间>`；`play.sh` 末尾追加 `PLAY_DONE <时间> <段落文件名>` |
| `CURRENT.txt` | 调度（运行态） | 一行：篇目代号 + 起拍时间，标记当前场次；收口转场时更新（见 `RULES.md` §1「收口即转场」） |
| `relay.env` | 部署者（运行态） | 出词中继配置，键：`DOUBAO_SAY_BACKENDS`、`DOUBAO_SAY_URL`、`DOUBAO_SAY_TOKEN`、`DOUBAO_RELAY_HOST`、`DOUBAO_RELAY_KEY`、`DOUBAO_BIN`；路径可被 `DOUBAO_SAY_CONF` 覆盖，默认 `$HOME/.config/doubao-say/relay.env` |
| `bots.env` | 部署者（权限 600） | 凭证文件，键名 `BOT_<NAME>_APP_ID` / `BOT_<NAME>_APP_SECRET`，`<NAME>` 与 `send.sh -b` 取值大写对应；路径 `${FEISHU_ENV_FILE:-$HOME/.config/feishu/bots.env}` |

另有调度侧临时 / 运行态文件：`line-*.txt`、`out*.txt`、`gf-last.txt`、`gf-*.txt` 等，均在 `.gitignore` 排除范围；`talkseq.sh` / `play.sh` 用 `/tmp/talk.lock` 经 `flock` 互斥，避免两套连发节奏撞车。

## 7. 部署拓扑

### 7.1 为什么出词要放到另一台机器

按 `docs/deploy-aliyun.md` 记录：vm 的出站被审计网关封死——TCP 假通、SSH 握手被断、任何端口都收不到响应。因此：

- 出词（调 doubao CLI / 远端服务）不能在 vm 上完成，也不要从 vm `ssh` / `curl` 服务器，任何端口都不通；
- 不要在 vm 上跑 `doubao login`，属于结构性失败（TLS 审计 + CLI 自带根库）；
- 正确做法是切到已登录 doubao CLI 的机器本地出词；发送仍由 `send.sh` 走飞书开放平台 API 完成。

### 7.2 拓扑角色

- **发送侧（本机运行副本）**：`send.sh` / `peek.sh` / 节奏骰脚本，读本地 `bots.env`，直接调 `open.feishu.cn`；token 缓存与日志落在运行目录。
- **出词侧（另一台机器，占位 `YOUR_SERVER_IP`）**：doubao CLI 已登录，本机直接出词；`doubao-say.sh` 后端顺序 `local http`，`http` 指向自己的 18080 明文服务作备用；公网入口没开，外部（含 vm）连不进去，本地 CLI 是唯一可靠路径。
- **HTTP 备用通道**：`server/doubao-say-server.py` 监听 `0.0.0.0:18080`（`SAY_PORT` 可改），无 TLS 明文，避开沙箱出口审计；`server/doubao-say-remote.sh` 是被 ssh 调用或本地直跑的单机出词入口。

### 7.3 实测耗时（`docs/deploy-aliyun.md` 实测值）

| 情况 | 实测耗时 |
|---|---|
| prompt 写得窄（脚本已固化约束） | 5~10 秒 |
| 带人设卡（feiyu 5KB） | 7 秒 |
| prompt 写得开放（如「群里问我服务器在吗，回一句」） | 48 秒，还会带解释 |
| 带 session 续聊 | 同上量级 |

带人设实测样例：`./say-send.sh -i persona-feiyu.md -t "群主说今天累瘫了，你接一句，20字内" -b hl2 --dry` → 7.1 秒出词。结论：提示词必须写窄（如「回一句，不超过15字」），脚本末尾的输出约束不能删。

## 8. 故障排查表

| 现象 / 输出 | 出处 | 含义与自动分支 |
|---|---|---|
| `TOKEN_OK bot=<BOT>` | `send.sh` `-n` | token 取得成功，仅自检，未发消息 |
| `TOKEN_FAIL code=<CODE>` | `send.sh` | 取 token 响应里没有 `tenant_access_token`；直接 `exit 1`，不自动重试 |
| `SEND_FAIL code=<C2> resp=<RESP2>` | `send.sh` | 发送后 `code` 非 0 或无 `message_id`；若 code 命中下方四个错误码，进入重取 token 重试分支，否则 `exit 1` |
| `99991663` / `99991668` / `99991661` / `99991664` | `send.sh` `case` 分支 | 一律视为 token 类失效：删 `.tok-<KEY>` 缓存 → `fetch_token` 重取 → `send_once` 再发一轮；只重试这一次，仍失败按 `SEND_FAIL` 退出 |
| `ERR: all backends failed (tried: <后端列表>)` | `doubao-say.sh` | http / local / ssh 按顺序全部跳过或失败，没有出到词；`exit 1`，需检查各后端前置条件与网络 |
| `READ_FAIL <code> <msg>` | `peek.sh` | 读消息 API 返回 `code != 0`；打印 code 与 msg 后退出，先用它核对上下文再决定接哪句 |
| `ERR: say failed rc=<RC>` | `say-send.sh` | `doubao-say.sh` 非零退出或输出为空；stderr 透传 `/tmp/.say-send.err` 内容 |
| `ERR: empty prompt` | `doubao-say.sh` / `doubao-say-remote.sh` | 提示词为空，`exit 2` |
| `ERR: unknown backend '<名>'` | `doubao-say.sh` | `DOUBAO_SAY_BACKENDS` 或 `--backend` 里写了未识别的后端名 |
| `ERR: persona not found: <文件>` | `say-send.sh` | `-i` 指定的人设文件在当前路径与脚本目录都不存在 |
| `ERR: need -t or -f` | `say-send.sh` | 既没给提示词文本也没给提示词文件 |
| 403 `bad token` | `doubao-say-server.py` | 配了 `SAY_TOKEN` 但请求头 `X-Token` 不匹配 |
| 504 `timeout` | `doubao-say-server.py` | 出词子进程超过 240 秒被杀 |
| 502 `empty output` | `doubao-say-server.py` | 出词脚本 stdout 为空，响应附带 stderr 末 3 行 |

### 排查顺序建议

1. 先 `send.sh -n -b <bot>` 验 token：出 `TOKEN_OK` 说明凭证与网络正常；出 `TOKEN_FAIL` 先查 `bots.env` 键名与 secret。
2. 发送报 `SEND_FAIL`：若 code 属四个 token 类错误码，脚本已自动重试一轮；仍失败则看 `resp=` 原文，核对群 ID 与机器人权限。
3. 出词失败看 `ERR: all backends failed`：依次查 `relay.env` 的 URL / 主机 / 私钥、本机 `doubao` 是否登录（local 预检 `model list`）、ssh 连通性。
4. 读群上下文用 `peek.sh`；事件漏推时以 `peek.sh` 拉到的最近消息为准。

## 9. 关键配置项速查

| 环境变量 | 默认值 | 作用 |
|---|---|---|
| `FEISHU_ENV_FILE` | `$HOME/.config/feishu/bots.env` | 凭证文件路径 |
| `FEISHU_RUN_DIR` | 脚本所在目录（`$HERE`） | token 缓存与 `sent.log` 的存放目录 |
| `FEISHU_TARGET_CHAT` | `oc_MAIN_GROUP` | 默认目标群，`-c` 可覆盖 |
| `DOUBAO_SAY_CONF` | `$HOME/.config/doubao-say/relay.env` | 出词中继配置文件路径 |
| `DOUBAO_SAY_BACKENDS` | `http local ssh` | 后端尝试顺序 |
| `DOUBAO_SAY_URL` | 空 | HTTP 出词服务地址，如 `http://YOUR_SERVER_IP:18080` |
| `DOUBAO_SAY_TOKEN` | 空 | HTTP 服务端 `X-Token` 校验值 |
| `DOUBAO_RELAY_HOST` | 空 | SSH 中继主机（如 `root@YOUR_SERVER_IP`） |
| `DOUBAO_RELAY_KEY` | `$HOME/.ssh/doubao_relay` | SSH 私钥路径 |
| `DOUBAO_BIN` | PATH 查找 | 本机 doubao 可执行路径 |
