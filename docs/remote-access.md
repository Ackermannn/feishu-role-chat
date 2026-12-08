# 从外部访问出词服务（反向隧道）

> 场景：出词服务跑在服务器本机（`127.0.0.1:SAY_PORT`），但这台机器**没有入站能力**，本地/其他机器连不进去。本文记录判定与可行配方。

## 1. 先判定这台机有没有入站

```bash
ip -4 addr show | grep inet     # 是否为 169.254.x/30 点对点地址
ip route                        # 默认网关是否也为 169.254.x
curl -s http://myip.ipip.net    # 公网出口 IP，多跑几次看是否漂移
iptables -S | head              # 本机放行不等于外部可达
```

命中"169.254 点对点网卡 + 网关 169.254.x + 出口 IP 漂移"即判定为**只能出网、不能入网**：没有端口映射，换端口/改防火墙/查安全组都不会有用。

## 2. 可行路线：cloudflared quick tunnel

无需账号、域名、信用卡，一条命令把 `127.0.0.1:SAY_PORT` 映射到公网 HTTPS。

```bash
# 端点可达性（任一不通即放弃）
for U in https://github.com https://objects.githubusercontent.com \
         https://api.cloudflare.com https://trycloudflare.com; do
  echo -n "$U -> "; curl -s -o /dev/null -w "%{http_code}\n" -m 6 "$U"
done

ARCH=$(uname -m); case "$ARCH" in x86_64) F=amd64;; aarch64|arm64) F=arm64;; *) F=amd64;; esac
curl -L --fail -o /tmp/cloudflared \
  "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-$F"
chmod +x /tmp/cloudflared

nohup /tmp/cloudflared tunnel --url "http://127.0.0.1:${SAY_PORT:-18080}" --no-autoupdate \
  > /tmp/cf.log 2>&1 &
sleep 12
grep -Eo 'https://[a-z0-9-]+\.trycloudflare\.com' /tmp/cf.log | head -1
```

验证（从公网侧绕一圈回来）：

```bash
curl -s https://<域名>/health
curl -s -X POST https://<域名>/say \
  -H "X-Token: $SAY_TOKEN" -H 'Content-Type: application/json' \
  -d '{"text":"说一句","persona":"doubao"}'
```

## 3. 必须知道的限制

| 限制 | 说明 |
|---|---|
| 域名随机、进程级临时 | 停进程或重启即失效，下次是另一个域名，不能写死进配置 |
| 公开可访问 | quick tunnel 的 URL 任何人都能打开，`/say` 必须校验 `X-Token`，否则等于把豆包额度挂在公网 |
| 不可长期依赖 | 要常驻需 `systemd` 或 `crontab @reboot`，并轮转 `/tmp/cf.log` |
| 沙箱跑不通 | 出口被审计网关按白名单拦截时 cloudflared 报 503（同命令在真出网机器上正常） |

## 4. 用完即收

```bash
ps -eo pid,cmd | grep -E 'cloudflared|doubao-say-server' | grep -v grep
kill <PID...>
ss -ltn | grep -E ":${SAY_PORT:-18080} " || echo "端口已释放"
rm -f /tmp/cloudflared /tmp/cf.log
```

注意不要用 `pkill -f 'cloudflared tunnel'`：当前 shell 命令行里也含这串字，会把自己一起杀掉（表现为退出码 143、命令执行中断）。用 `ps` 取 PID 再 `kill`。

## 5. 安全提醒

隧道把服务暴露到公网后，`/say` 等于一条"用你的豆包额度生成文本"的接口。最低要求：随机长 token + 只允许 POST + 记录调用日志；不需要时立刻停隧道。
