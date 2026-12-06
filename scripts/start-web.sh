#!/usr/bin/env bash
# 启动 DSH Web + Cloudflare 临时隧道（含 trustedHosts 提示）
# 用法: bash scripts/start-web.sh [cloudflared 路径]
set -euo pipefail

# ---- 跨平台端口查询：Linux 用 ss，macOS 用 lsof ----
pid_on_port() {
  if command -v ss >/dev/null 2>&1; then
    ss -tlnp 2>/dev/null | grep ":$1" | grep -oE 'pid=[0-9]+' | cut -d= -f2 | head -1
  elif command -v lsof >/dev/null 2>&1; then
    lsof -nP -iTCP:"$1" -sTCP:LISTEN 2>/dev/null | awk 'NR>1 {print $2; exit}'
  fi
}
port_busy() { [ -n "$(pid_on_port "$1")" ]; }

HOME_DIR="${DSH_HOME:-$HOME/.dsh}"
CF="${1:-$HOME/.local/bin/cloudflared}"
PROFILE="${PROFILE:-web}"
LOG_DIR="$HOME_DIR"

echo "== 1. 加载 key 并启动 dsh web =="
if [ ! -f "$HOME_DIR/.env" ]; then
  echo "缺少 $HOME_DIR/.env（API key 不随本仓库分发）"; exit 1
fi
set -a
# shellcheck disable=SC1090
source <(tr -d '\r' < "$HOME_DIR/.env")
set +a

PID=$(pid_on_port 3080 || true)
[ -n "$PID" ] && kill -9 "$PID"

nohup dsh web --no-open > "$LOG_DIR/web.log" 2>&1 &
sleep 12
TOK=$(grep -oE 'token=[A-Za-z0-9_-]+' "$LOG_DIR/web.log" | tail -1 | cut -d= -f2)
[ -n "$TOK" ] || { echo "启动失败，见 $LOG_DIR/web.log"; exit 1; }
echo "  token: $TOK"

echo "== 2. 启动 cloudflared 临时隧道 =="
pkill -f 'cloudflared tunnel --url' 2>/dev/null || true
sleep 1
nohup "$CF" tunnel --url http://127.0.0.1:3080 --no-autoupdate > "$LOG_DIR/tunnel.log" 2>&1 &
sleep 15
DOMAIN=$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$LOG_DIR/tunnel.log" | head -1)
echo "  公网域名: $DOMAIN"

echo "== 3. 重要提示 =="
echo "  临时域名每次启动会变。若变了，必须同步更新 cordis.patch.yml 里"
echo "  connection entry 的 trustedHosts，否则手机端目录选择器会 403。"
echo "  当前 token URL: $DOMAIN/?token=$TOK"
