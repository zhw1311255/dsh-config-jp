#!/usr/bin/env bash
# 文档闸门自检（维护者工具，不是给用户跑的）。
#
# 用途：docs/AI-INSTALL.md 与 docs/STANDALONE.md 里写了「期望输出」；
# 本脚本把那些期望逐条对着真实运行结果核一遍，防止文档与实现漂移。
#
# 用法：
#   bash scripts/check-doc-gates.sh
#   TAG=v1.7.0 ASSET=dsh-exec-0.6.0.tgz SHA256=... bash scripts/check-doc-gates.sh
#
# 需要：dsh、curl、node ≥18、可访问 GitHub；会在 /tmp 下建临时 DSH_HOME，不动你的 ~/.dsh。
set -uo pipefail

# ---- 跨平台：sha256（macOS 没有 sha256sum，用 shasum 兜底）----
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1
  elif command -v openssl >/dev/null 2>&1; then openssl dgst -sha256 "$1" | sed 's/.*= *//'
  else echo ""
  fi
}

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

REPO="$(cd "$(dirname "$0")/.." && pwd)"
TAG="${TAG:-v1.7.0}"
ASSET="${ASSET:-dsh-exec-0.6.0.tgz}"
SHA_EXPECT="${SHA256:-21ec5a1927c2e0803f5d3c53f2d9e13f73a740d81fcbceda8543626a52d06615}"
PURGE_URL="${PURGE_URL:-https://github.com/kingcharleslzy-ai/dsh-purge/releases/download/v1.7.26/dsh-purge-community-1.7.26.tgz}"
ASSET_URL="https://github.com/zhw1311255/dsh-config-jp/releases/download/${TAG}/${ASSET}"

pass=0; fail=0
ok() { printf '  \033[32mPASS\033[0m  %s\n' "$1"; pass=$((pass+1)); }
no() { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; fail=$((fail+1)); }
need_dsh() { command -v dsh >/dev/null || { echo "缺少 dsh，无法自检"; exit 2; }; }

need_dsh

echo "=== 0. 文档引用的字符串确实存在于实现里 ==="
for s in 'bundles 已包含两个插件' '两个 entry 已生效'; do
  grep -q "$s" "$REPO/install.sh" && ok "install.sh 含「$s」" || no "install.sh 缺「$s」"
done
grep -q 'ready: arms=' "$REPO/../dsh-inject/plugin/index.js" 2>/dev/null \
  && ok "插件源码含 ready 公告" \
  || echo "  （跳过：未找到 ../dsh-inject/plugin，属正常）"

echo
echo "=== 1. 仅执行层：装 dsh-exec，不装 purge ==="
H1="$(mktemp -d)"
curl -sSL --max-time 180 -o /tmp/.dsh-exec-check.tgz "$ASSET_URL" >/dev/null 2>&1
[ -s /tmp/.dsh-exec-check.tgz ] && ok "下载成功" || no "下载失败"
A="$(sha256_of /tmp/.dsh-exec-check.tgz)"
[ "$A" = "$SHA_EXPECT" ] && ok "SHA-256 与文档一致" || no "SHA 不一致：$A"
DSH_HOME="$H1" dsh plugin --profile web add /tmp/.dsh-exec-check.tgz >/dev/null 2>&1
DSH_HOME="$H1" nohup dsh web --no-open --port 13230 > "$H1/web.log" 2>&1 &
sleep 16
grep -qE 'dsh-exec.*ready:' "$H1/web.log" && ok "日志含 ready 行" || no "日志缺 ready 行"
C="$(curl -s -o /dev/null -w '%{http_code}' --max-time 12 http://127.0.0.1:13230/dsh-exec)"
[ "$C" = "200" ] && ok "面板 200" || no "面板 $C"
V="$(SKIP_PWSH=1 DSH_HOME="$H1" PROFILE=web bash "$REPO/scripts/verify.sh" web 2>&1 | sed -e 's/\x1b\[[0-9;]*m//g' | tail -1)"
printf '%s' "$V" | grep -q '0 FAIL' && ok "仅执行层模式 verify 0 FAIL" || no "verify 结果异常：$V"
kill -9 "$(pid_on_port 13230)" 2>/dev/null
rm -rf "$H1"

echo
echo "=== 2. 已有 purge + 只加执行层 ==="
H2="$(mktemp -d)"
curl -sSL --max-time 180 -o /tmp/.purge-check.tgz "$PURGE_URL" >/dev/null 2>&1
DSH_HOME="$H2" dsh plugin --profile web add /tmp/.purge-check.tgz >/dev/null 2>&1
DSH_HOME="$H2" nohup dsh web --no-open --port 13231 > "$H2/w1.log" 2>&1 &
sleep 15
kill -9 "$(pid_on_port 13231)" 2>/dev/null; sleep 2
DSH_HOME="$H2" dsh plugin --profile web add /tmp/.dsh-exec-check.tgz >/dev/null 2>&1
B="$(python3 -c "import json;print(json.load(open('$H2/profiles/web/package.json'))['dsh']['profile']['bundles'])" 2>/dev/null)"
case "$B" in *dsh-exec*) ok "bundles 自动含 dsh-exec" ;; *) no "bundles 缺 dsh-exec：$B" ;; esac
DSH_HOME="$H2" nohup dsh web --no-open --port 13231 > "$H2/w2.log" 2>&1 &
sleep 16
grep -qE 'retired prompt-inject' "$H2/w2.log" && ok "自动退役 purge 注入文件" || no "未见自动退役"
S="$(wc -c < "$H2/prompt-inject.md" 2>/dev/null || echo 0)"
[ "$S" -le 200 ] && ok "注入文件降为占位（${S} B）" || no "注入文件仍有 ${S} B"
kill -9 "$(pid_on_port 13231)" 2>/dev/null

echo
echo "=== 3. 完整安装（install.sh 两条判定 + verify 0 FAIL）==="
H3="$(mktemp -d)"
OUT="$(cd "$REPO" && SKIP_PWSH=1 DSH_HOME="$H3" PROFILE=web bash install.sh 2>&1 | sed -e 's/\x1b\[[0-9;]*m//g')"
printf '%s' "$OUT" | grep -q 'bundles 已包含两个插件' && ok "A3 判定1 命中" || no "A3 判定1 未命中"
printf '%s' "$OUT" | grep -q '两个 entry 已生效' && ok "A3 判定2 命中" || no "A3 判定2 未命中"
V3="$(SKIP_PWSH=1 DSH_HOME="$H3" PROFILE=web bash "$REPO/scripts/verify.sh" web 2>&1 | sed -e 's/\x1b\[[0-9;]*m//g' | tail -1)"
printf '%s' "$V3" | grep -q '0 FAIL' && ok "完整安装 verify 0 FAIL" || no "verify 结果异常：$V3"

rm -rf "$H2" "$H3" /tmp/.dsh-exec-check.tgz /tmp/.purge-check.tgz
echo
printf '结果：\033[32m%d PASS\033[0m  \033[31m%d FAIL\033[0m\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
