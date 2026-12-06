#!/usr/bin/env bash
# 部署验收：一条命令看清哪些层就绪、哪些没就绪
# 用法: bash scripts/verify.sh [profile]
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

# 用户目录安装的 node/dsh/pnpm 不在非登录 SSH 的默认 PATH 里，必须显式加
export PATH="$HOME/.local/bin:$PATH"

PROFILE="${1:-${PROFILE:-web}}"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
PURGE_DIR="$DSH_HOME/profiles/$PROFILE/node_modules/dsh-purge-community"
HOST_BASE="$HOME/.local/lib/node_modules/@deepseek-ai/dsh/node_modules/@deepseek-ai"

pass=0; fail=0; warn=0
ok()   { printf '  \033[32mPASS\033[0m  %s\n' "$1"; pass=$((pass+1)); }
no()   { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; fail=$((fail+1)); }
wr()   { printf '  \033[33mWARN\033[0m  %s\n' "$1"; warn=$((warn+1)); }

echo "DSH 分离版部署验收  (profile=$PROFILE, DSH_HOME=$DSH_HOME)"
echo

echo "[1] 基础"
if command -v dsh >/dev/null; then ok "dsh 在 PATH ($(dsh --version 2>/dev/null | tail -1))"; else no "dsh 不在 PATH"; fi
if [ -d "$DSH_HOME/profiles/$PROFILE" ]; then ok "profile 目录存在"; else no "profile 目录缺失"; fi
PURGE_DIR="$DSH_HOME/profiles/$PROFILE/node_modules/dsh-purge-community"
EXEC_DIR="$DSH_HOME/profiles/$PROFILE/node_modules/dsh-exec"
HAS_EXEC=0;  [ -d "$EXEC_DIR" ] && HAS_EXEC=1
HAS_PURGE=0; [ -d "$PURGE_DIR" ] && HAS_PURGE=1

ver() { node -e 'try{console.log(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).version)}catch(e){}' "$1" 2>/dev/null; }
if [ "$HAS_PURGE" -eq 1 ]; then
  ok "purge 已安装 ($(ver "$PURGE_DIR/package.json"))"
elif [ "$HAS_EXEC" -eq 1 ]; then
  wr "purge 未安装（仅执行层模式：宿主补丁/面板不可用）"
else
  no "purge 未安装，dsh-exec 也没有：什么都没装"
fi
if [ -d "$EXEC_DIR" ]; then ok "dsh-exec 已安装 ($(ver "$EXEC_DIR/package.json"))"; else no "dsh-exec 未安装"; fi

echo "[2a] bundles（依赖里有 ≠ 会加载）"
PKG="$DSH_HOME/profiles/$PROFILE/package.json"
if [ -f "$PKG" ]; then
  for b in dsh-purge-community dsh-exec; do
    case "$b" in
      dsh-purge-community) [ "$HAS_PURGE" -eq 1 ] || continue ;;
      dsh-exec)            [ "$HAS_EXEC"  -eq 1 ] || continue ;;
    esac
    if grep -q "\"$b\"" "$PKG"; then
      ok "bundles 含 $b"
    else
      no "bundles 缺 $b → $b 这一层不会加载（依赖里有 ≠ 会加载）"
    fi
  done
else
  wr "找不到 profile package.json"
fi

echo "[2] 配置树"
TREE=$(mktemp)
if dsh --profile "$PROFILE" --dump-config > "$TREE" 2>/dev/null; then
  if [ "$HAS_PURGE" -eq 1 ]; then
    grep -qE '^- id: dsh-purge$' "$TREE" && ok "entry: dsh-purge" || no "entry: dsh-purge 缺失（已装 purge 却没生效）"
  fi
  if [ "$HAS_EXEC" -eq 1 ]; then
    grep -qE '^- id: dsh-exec$' "$TREE" && ok "entry: dsh-exec" || no "entry: dsh-exec 缺失（已装 dsh-exec 却没生效）"
  fi
  for t in tool-bash tool-pwsh tool-jobs; do
    if grep -A3 "^- id: $t$" "$TREE" | grep -q 'disabled: true'; then
      wr "$t 仍是 disabled（模型无法调用 shell）"
    elif grep -qE "^- id: $t$" "$TREE"; then
      ok "$t 已启用"
    else
      wr "$t 不在配置树里"
    fi
  done
  MODEL=$(grep -A4 '^- id: agent-default-model$' "$TREE" | grep -oE 'model: .*' | head -1)
  [ -n "$MODEL" ] && ok "默认模型 $MODEL" || wr "未读到默认模型"
else
  no "dump-config 失败"
fi

echo "[3] 执行环境"
if command -v pwsh >/dev/null; then ok "pwsh 可用 ($(pwsh -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' 2>/dev/null))"; else wr "pwsh 未安装 → tool-pwsh 会失败（安装：见 README「工具与 PowerShell」）"; fi
if command -v python3 >/dev/null; then
  ok "python3 可用"
  python3 -c 'import PIL' 2>/dev/null && ok "Pillow 可用" || wr "Pillow 缺失（图像处理需要）"
  python3 -c 'import cv2' 2>/dev/null && ok "OpenCV 可用" || wr "OpenCV 缺失（可选）"
else
  wr "python3 未安装"
fi

echo "[4] 运行时开关"
T="$DSH_HOME/dsh-exec/tuning.json"
if [ -f "$T" ]; then
  ok "tuning.json 存在"
  node -e '
    const fs=require("fs");
    const t=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));
    const pick=(k,d)=>t[k]??d;
    console.log("        askPolicy="+pick("askPolicy","cost-gated")+
                " refusalRetry="+pick("refusalRetry",false)+
                " refusalMax="+pick("refusalMax",1)+
                " emptyGuard="+pick("emptyResponseGuard",true));
  ' "$T" 2>/dev/null || wr "tuning.json 解析失败"
else
  # 没有 tuning.json 时实际生效的是包内 bundle 层（cordis.patch.yml）默认值；
  # 不能断言 refusalRetry=false —— 那是 0.1.x 的默认，0.4+ 的 bundle 层默认是 3 臂。
  EFF=$(grep -A24 '^- id: dsh-exec$' "$TREE" 2>/dev/null | grep -E '^ +(askPolicy|refusalRetry|refusalMax|refusalSeed|emptyResponseGuard):' | tr -d ' ' | tr '\n' ' ')
  if [ -n "$EFF" ]; then
    wr "tuning.json 不存在 → 用包内 bundle 层默认值：$EFF"
  else
    wr "tuning.json 不存在，且未读到 bundle 层默认值"
  fi
fi

echo "[5] 注入源"
INJ="$DSH_HOME/prompt-inject.md"
if [ -f "$INJ" ]; then
  SIZE=$(wc -c < "$INJ")
  if [ "$SIZE" -le 200 ]; then ok "prompt-inject.md 已被 dsh-exec 接管（${SIZE} B 占位）"; else wr "prompt-inject.md 仍有 ${SIZE} B → 与 dsh-exec 双份注入"; fi
else
  ok "prompt-inject.md 不存在（无冲突）"
fi

echo "[6] 宿主补丁"
if [ -f "$PURGE_DIR/bin/dsh-purge.js" ]; then
  OUT=$(DSH_BASE="$HOST_BASE" node "$PURGE_DIR/bin/dsh-purge.js" selfcheck 2>&1 | grep -oE '补丁 [0-9]+/[0-9]+ 已清洗' | head -1)
  if [ -n "$OUT" ]; then
    N=$(echo "$OUT" | grep -oE '^补丁 [0-9]+' | grep -oE '[0-9]+')
    if [ "$N" -gt 0 ]; then ok "宿主补丁 $OUT"; else wr "宿主补丁 $OUT（未应用，需 selfcheck --apply 后重启）"; fi
  else
    wr "未能读取补丁状态（DSH_BASE 可能不对）"
  fi
fi

if [ "$DSH_HOME" != "$HOME/.dsh" ]; then
  echo "[7] 运行状态（注意：这一组查的是本机 3080/cloudflared，不是 DSH_HOME 实例）"
else
  if [ "$DSH_HOME" != "$HOME/.dsh" ]; then
  echo "[7] 运行状态（注意：这一组查的是本机 3080/cloudflared，不是 DSH_HOME 实例）"
else
  if [ "$DSH_HOME" != "$HOME/.dsh" ]; then
  echo "[7] 运行状态（注意：这一组查的是本机 3080/cloudflared，不是 DSH_HOME 实例）"
else
  echo "[7] 运行状态"
fi
fi
fi
if port_busy 3080; then
  ok "3080 正在监听"
  TOK=$(grep -oE 'token=[A-Za-z0-9_-]+' "$DSH_HOME/web.log" 2>/dev/null | tail -1 | cut -d= -f2)
  [ -n "$TOK" ] && ok "当前 token: ${TOK:0:12}…" || wr "web.log 里没找到 token"
else
  wr "3080 未监听（dsh web 没在跑）"
fi
if pgrep -f 'cloudflared tunnel' >/dev/null; then
  DOMAIN=$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$DSH_HOME/tunnel.log" 2>/dev/null | head -1)
  ok "cloudflared 在跑 ${DOMAIN:-(域名未读到)}"
  if [ -n "$DOMAIN" ]; then
    H=$(echo "$DOMAIN" | sed 's|https://||')
    if grep -q "$H" "$DSH_HOME/profiles/$PROFILE/cordis.patch.yml" 2>/dev/null; then
      ok "域名已在 trustedHosts 白名单（手机可选工作区）"
    else
      wr "域名不在 trustedHosts → 手机端目录选择器会 403"
    fi
  fi
else
  echo "        cloudflared 未运行（仅本机访问时正常）"
fi

echo
rm -f "$TREE" 2>/dev/null

printf '结果：\033[32m%d PASS\033[0m  \033[33m%d WARN\033[0m  \033[31m%d FAIL\033[0m\n' "$pass" "$warn" "$fail"
[ "$fail" -eq 0 ] || exit 1
