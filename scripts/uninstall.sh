#!/usr/bin/env bash
# 彻底卸载 DSH 与本仓库部署的插件（含会话记录）
# 用法:
#   bash scripts/uninstall.sh                # 交互确认
#   bash scripts/uninstall.sh --yes          # 跳过确认
#   bash scripts/uninstall.sh --keep-data    # 只删程序，保留 ~/.dsh（会话/配置）
#   bash scripts/uninstall.sh --with-pwsh    # 连带卸载 PowerShell（需要 sudo）
set -uo pipefail

# ---- 平台判定 ----
OS_KIND=$(uname -s 2>/dev/null | tr '[:upper:]' '[:lower:]')

# ---- 跨平台端口查询：Linux 用 ss，macOS 用 lsof ----
pid_on_port() {
  if command -v ss >/dev/null 2>&1; then
    ss -tlnp 2>/dev/null | grep ":$1" | grep -oE 'pid=[0-9]+' | cut -d= -f2 | head -1
  elif command -v lsof >/dev/null 2>&1; then
    lsof -nP -iTCP:"$1" -sTCP:LISTEN 2>/dev/null | awk 'NR>1 {print $2; exit}'
  fi
}
port_busy() { [ -n "$(pid_on_port "$1")" ]; }

PROFILE="${PROFILE:-web}"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
YES=0; KEEP=0; WITH_PWSH=0
for a in "$@"; do
  case "$a" in
    --yes|-y) YES=1 ;;
    --keep-data) KEEP=1 ;;
    --with-pwsh) WITH_PWSH=1 ;;
    *) echo "未知参数: $a"; exit 1 ;;
  esac
done

echo "将要删除："
echo "  1) dsh web / cloudflared 进程"
echo "  2) DSH 程序包 ~/.local/lib/node_modules/@deepseek-ai/dsh 与 ~/.local/bin/dsh"
if [ "$KEEP" -eq 0 ]; then
  echo "  3) 数据目录 $DSH_HOME（含全部会话记录、配置、日志）"
else
  echo "  3) 保留 $DSH_HOME（--keep-data）"
fi
[ "$WITH_PWSH" -eq 1 ] && echo "  4) PowerShell（apt purge）"

if [ "$YES" -eq 0 ]; then
  printf '\n确认执行？(yes/no) '
  read -r ans
  [ "$ans" = "yes" ] || { echo "已取消"; exit 1; }
fi

echo
echo "== 1. 停进程 =="
pkill -f 'cloudflared tunnel' 2>/dev/null && echo "  cloudflared 已停" || true
for p in $(pgrep -f 'dsh.*web' 2>/dev/null); do kill -9 "$p" 2>/dev/null && echo "  killed $p"; done
for _ in 1 2 3; do
  PID=$(pid_on_port 3080)
  [ -z "$PID" ] && break
  kill -9 "$PID" 2>/dev/null; sleep 1
done

echo "== 2. 删程序 =="
rm -rf "$HOME/.local/lib/node_modules/@deepseek-ai/dsh" && echo "  已删 dsh 包"
rm -f  "$HOME/.local/bin/dsh" && echo "  已删 dsh 软链"
rmdir  "$HOME/.local/lib/node_modules/@deepseek-ai" 2>/dev/null && echo "  已删空的 @deepseek-ai" || true

if [ "$KEEP" -eq 0 ]; then
  echo "== 3. 删数据（含会话）=="
  SESS=$(find "$DSH_HOME" -type d -name 'session-*' 2>/dev/null | wc -l)
  SIZE=$(du -sh "$DSH_HOME" 2>/dev/null | cut -f1)
  echo "  会话目录 $SESS 个，体积 ${SIZE:-?}"
  rm -rf "$DSH_HOME" && echo "  已删除 $DSH_HOME"
else
  echo "== 3. 保留数据 =="
  echo "  跳过 $DSH_HOME"
fi

echo "== 4. 清安装残留 =="
rm -f /tmp/dsh-install-*.tgz /tmp/dsh.tgz 2>/dev/null || true
for f in "$HOME"/official-purge.tgz "$HOME"/dsh-exec-*.tgz "$HOME"/dsh-purge-community-*.tgz "$HOME"/SHA256SUMS.txt; do
  [ -f "$f" ] && rm -f "$f" && echo "  removed $f"
done
rm -rf /tmp/dsh-install /tmp/dsh-install-* 2>/dev/null || true

if [ "$WITH_PWSH" -eq 1 ]; then
  echo "== 5. 卸 PowerShell =="
  if command -v pwsh >/dev/null; then
    if [ "$OS_KIND" = "darwin" ]; then echo "  macOS：如需卸载 PowerShell 执行 brew uninstall --cask powershell"; else sudo apt-get remove -y powershell >/dev/null 2>&1 && echo "  已卸载 powershell"; fi
    sudo rm -f /etc/apt/sources.list.d/microsoft-prod.list 2>/dev/null
    sudo rm -f /usr/share/keyrings/microsoft-prod.gpg 2>/dev/null
    echo "  已移除微软 apt 源"
  else
    echo "  pwsh 未安装，跳过"
  fi
fi

echo
echo "== 验证 =="
for p in "$DSH_HOME" "$HOME/.local/lib/node_modules/@deepseek-ai/dsh" "$HOME/.local/bin/dsh"; do
  [ -e "$p" ] && echo "  仍存在: $p" || echo "  已移除: $p"
done
echo "  dsh 命令: $(command -v dsh 2>/dev/null || echo 已移除)"
echo "  3080 监听: $(port_busy 3080 && echo 1 || echo 0)"
echo "  剩余进程: $(pgrep -fc 'dsh.*web|cloudflared tunnel' 2>/dev/null || echo 0)"
echo
echo "完成。重新部署：git clone <本仓库> && bash install.sh"
