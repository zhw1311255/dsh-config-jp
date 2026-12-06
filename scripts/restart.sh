#!/usr/bin/env bash
# DSH 一键重启：正确顺序 + 自动同步 trustedHosts + 打印可用 URL
# 用法: bash ~/.dsh/restart.sh
set -uo pipefail

# ---- 跨平台端口查询：Linux 用 ss，macOS 用 lsof ----
pid_on_port() {
  if command -v ss >/dev/null 2>&1; then
    ss -tlnp 2>/dev/null | grep ":$1" | grep -oE 'pid=[0-9]+' | cut -d= -f2 | head -1
  elif command -v lsof >/dev/null 2>&1; then
    lsof -nP -iTCP:"$1" -sTCP:LISTEN 2>/dev/null | awk 'NR>1 {print $2; exit}'
  fi
}
port_busy() { [ -n "$(pid_on_port "$1")" ]; }
export PATH="$HOME/.local/bin:$PATH"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
PROFILE="${PROFILE:-web}"
PATCH="$DSH_HOME/profiles/$PROFILE/cordis.patch.yml"
CF="$HOME/.local/bin/cloudflared"

echo "== 1. 停 dsh web（按端口，避免 EADDRINUSE）=="
for _ in 1 2 3; do
  PID=$(pid_on_port 3080)
  [ -z "$PID" ] && break
  kill -9 "$PID" 2>/dev/null; sleep 2
done
port_busy 3080 && { echo "3080 仍被占用，中止"; exit 1; }
echo "  已释放"

echo "== 2. 启动 dsh web =="
[ -f "$DSH_HOME/.env" ] || { echo "缺 $DSH_HOME/.env"; exit 1; }
set -a; source <(tr -d '\r' < "$DSH_HOME/.env"); set +a
nohup dsh web --no-open > "$DSH_HOME/web.log" 2>&1 &
for i in $(seq 1 20); do
  grep -q 'token=' "$DSH_HOME/web.log" 2>/dev/null && break
  sleep 1
done
TOK=$(grep -oE 'token=[A-Za-z0-9_-]+' "$DSH_HOME/web.log" | tail -1 | cut -d= -f2)
[ -n "$TOK" ] || { echo "启动失败，见 $DSH_HOME/web.log"; exit 1; }
echo "  token: $TOK"

echo "== 3. 重启 cloudflared（换新域名）=="
pkill -f 'cloudflared tunnel --url' 2>/dev/null; sleep 2
nohup "$CF" tunnel --url http://127.0.0.1:3080 --no-autoupdate > "$DSH_HOME/tunnel.log" 2>&1 &
for i in $(seq 1 25); do
  grep -qE 'https://[a-z0-9-]+\.trycloudflare\.com' "$DSH_HOME/tunnel.log" 2>/dev/null && break
  sleep 1
done
DOMAIN=$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$DSH_HOME/tunnel.log" | head -1 | sed 's|https://||')
[ -n "$DOMAIN" ] || { echo "隧道启动失败，见 $DSH_HOME/tunnel.log"; exit 1; }
echo "  domain: $DOMAIN"

echo "== 4. 同步 trustedHosts（否则手机选工作区 403）=="
if [ -f "$PATCH" ] && ! grep -q "$DOMAIN" "$PATCH"; then
  python3 - "$DOMAIN" "$PATCH" <<'PY'
import sys, re
from pathlib import Path
host, path = sys.argv[1], sys.argv[2]
p = Path(path); t = p.read_text(encoding='utf-8')
block = f"- id: connection\n  name: '@deepseek-ai/dsh-client-connection'\n  config:\n    trustedHosts:\n      - {host}\n"
if re.search(r'(?m)^- id: connection\s*$', t):
    t = re.sub(r'(?ms)^- id: connection\s*\n(?:  .*\n|\n)*?(?=^- |\Z)', block, t, count=1)
else:
    t = t.rstrip() + "\n\n" + block
p.write_text(t, encoding='utf-8')
print("  patch 已更新")
PY
  echo "== 5. 重启 dsh web 加载新白名单 =="
  for _ in 1 2 3; do
    PID=$(pid_on_port 3080)
    [ -z "$PID" ] && break
    kill -9 "$PID" 2>/dev/null; sleep 2
  done
  nohup dsh web --no-open > "$DSH_HOME/web.log" 2>&1 &
  for i in $(seq 1 20); do
    grep -q 'token=' "$DSH_HOME/web.log" 2>/dev/null && break
    sleep 1
  done
  TOK=$(grep -oE 'token=[A-Za-z0-9_-]+' "$DSH_HOME/web.log" | tail -1 | cut -d= -f2)
fi

echo "== 6. 验证 =="
JAR=$(mktemp)
curl -s -L -c "$JAR" -b "$JAR" -o /dev/null -w "  首页: %{http_code}\n" --max-time 30 "https://$DOMAIN/?token=$TOK"
curl -s -L -c "$JAR" -b "$JAR" -o /dev/null -w "  目录API: %{http_code}\n" --max-time 30 -X POST "https://$DOMAIN/api/directoryPicker/list" -H 'Content-Type: application/json' -d '{}'
rm -f "$JAR"

echo
echo "可用地址："
echo "  https://$DOMAIN/?token=$TOK"