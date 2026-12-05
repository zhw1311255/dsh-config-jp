#!/usr/bin/env bash
# 一键部署 dsh-config-jp 到本机（官方 purge + 独立 dsh-exec）
#
# 用法:
#   bash install.sh                 # 默认 profile=web
#   PROFILE=desktop bash install.sh # 桌面端
#
# 做的事：检查依赖 → 下载两个包并校验 SHA256 → dsh plugin add → 恢复配置
#        → 退役 purge 的 prompt-inject → 打印下一步
# 不做：不写密钥、不自动 apply 宿主补丁、不启动服务、不重启。
set -euo pipefail

PROFILE="${PROFILE:-web}"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
REPO="zhw1311255/dsh-config-jp"
TAG="${TAG:-v1.0.0}"

PURGE_URL="https://github.com/kingcharleslzy-ai/dsh-purge/releases/download/v1.7.26/dsh-purge-community-1.7.26.tgz"
PURGE_SHA="a72948e4bec4a8428cc64112bbb82e25c7a6007be06f172d55153284ae9f017d"
EXEC_NAME="dsh-exec-0.1.2.tgz"
EXEC_SHA="2cf2ba40e8c64be758009d1b4fd93e0624d9b9982f140f99cf89b74233c9c9d9"

say()  { printf '\n\033[36m[%s]\033[0m %s\n' "$1" "$2"; }
ok()   { printf '      \033[32mOK\033[0m  %s\n' "$1"; }
warn() { printf '      \033[33mWARN\033[0m  %s\n' "$1"; }
die()  { printf '\n\033[31mERROR\033[0m  %s\n' "$1"; exit 1; }

cd "$(dirname "$0")"
ROOT="$(pwd)"

printf '\033[36mDSH 一键部署（分离版：官方 purge + 独立 dsh-exec）\033[0m\n'
echo "  DSH_HOME = $DSH_HOME"
echo "  profile  = $PROFILE"

say 0 '前置检查'
command -v dsh  >/dev/null || die 'dsh 不在 PATH（先装 DSH Desktop 或 npm i -g @deepseek-ai/dsh）'
command -v pnpm >/dev/null || die 'pnpm 不在 PATH（dsh plugin 依赖它，装法：npm i -g pnpm）'
command -v curl >/dev/null || die '需要 curl'
ok "dsh=$(dsh --version 2>/dev/null | tail -1)  pnpm=$(pnpm -v)"

say 1 '下载两个包'
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "  purge: 官方 GitHub Release"
curl -sSL --max-time 300 -o "$TMP/purge.tgz" "$PURGE_URL" || die 'purge 下载失败'
ACTUAL=$(sha256sum "$TMP/purge.tgz" | cut -d' ' -f1)
[ "$ACTUAL" = "$PURGE_SHA" ] || die "purge SHA256 不匹配: $ACTUAL"
ok "purge 校验通过"

echo "  dsh-exec: 本仓库 Release（私有仓库需要 gh 已登录或 GITHUB_TOKEN）"
if command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
  gh release download "$TAG" --repo "$REPO" --pattern "$EXEC_NAME" --dir "$TMP" --clobber >/dev/null 2>&1 \
    || die "gh release download 失败（确认 $REPO 的 $TAG 有 $EXEC_NAME）"
else
  EXEC_URL="https://github.com/$REPO/releases/download/$TAG/$EXEC_NAME"
  if [ -n "${GITHUB_TOKEN:-}" ]; then
    curl -sSL --max-time 300 -H "Authorization: Bearer $GITHUB_TOKEN" -o "$TMP/$EXEC_NAME" "$EXEC_URL" \
      || die 'dsh-exec 下载失败（token 无效或资产不存在）'
  else
    curl -sSL --max-time 300 -o "$TMP/$EXEC_NAME" "$EXEC_URL" || die 'dsh-exec 下载失败（私有仓库需 gh auth 或 GITHUB_TOKEN）'
  fi
fi
[ -f "$TMP/$EXEC_NAME" ] || die "下载后找不到 $EXEC_NAME"
ACTUAL=$(sha256sum "$TMP/$EXEC_NAME" | cut -d' ' -f1)
[ "$ACTUAL" = "$EXEC_SHA" ] || die "dsh-exec SHA256 不匹配: $ACTUAL"
ok "dsh-exec 校验通过"

say 2 '安装两个包'
dsh plugin --profile "$PROFILE" add "$TMP/purge.tgz" || die 'purge 安装失败'
ok 'purge 1.7.26'
dsh plugin --profile "$PROFILE" add "$TMP/$EXEC_NAME" || die 'dsh-exec 安装失败'
ok 'dsh-exec 0.1.2'

say 3 '恢复配置'
PROFILE_DIR="$DSH_HOME/profiles/$PROFILE"
mkdir -p "$PROFILE_DIR" "$DSH_HOME/dsh-exec"
cp "$ROOT/config/cordis.patch.yml" "$PROFILE_DIR/cordis.patch.yml"
cp "$ROOT/config/package.json"     "$PROFILE_DIR/package.json"
cp "$ROOT/config/tuning.json"      "$DSH_HOME/dsh-exec/tuning.json"
ok 'cordis.patch.yml / package.json / tuning.json 已写入'

say 4 '退役 purge 的 prompt-inject（避免双份注入）'
INJ="$DSH_HOME/prompt-inject.md"
if [ -f "$INJ" ]; then
  SIZE=$(wc -c < "$INJ")
  if [ "$SIZE" -gt 200 ]; then
    cp "$INJ" "$INJ.bak-$SIZE-$(date +%Y%m%d-%H%M%S)"
    printf '%s\n' '<!-- prompt content is injected by dsh-exec -->' > "$INJ"
    ok "已备份 ${SIZE} B 并写入占位"
  else
    echo '      已是占位，跳过'
  fi
else
  echo '      文件不存在，跳过'
fi

say 5 '校验配置树'
dsh --profile "$PROFILE" --dump-config > "$TMP/tree.yml" 2>/dev/null || die 'dump-config 失败'
grep -qE '^- id: dsh-exec$'  "$TMP/tree.yml" || die 'dsh-exec entry 未生效'
grep -qE '^- id: dsh-purge$' "$TMP/tree.yml" || die 'dsh-purge entry 未生效'
ok '两个 entry 已生效'

printf '\n\033[32m部署完成\033[0m\n\n下一步：\n'
echo "  1) 换模型/换 API（配置里默认是我方示例 provider，装到别人机器必须改）"
echo "       node scripts/configure.mjs --list"
echo "       node scripts/configure.mjs --provider openai --base-url https://api.openai.com/v1 \\"
echo "            --key-env OPENAI_API_KEY --model gpt-4o-mini"
echo "  2) 写密钥到 $DSH_HOME/.env（本脚本不处理）"
echo "       变量名要和 --key-env 一致，例如 OPENAI_API_KEY=sk-..."
echo "     chmod 600 $DSH_HOME/.env"
echo "  3) 启动：bash scripts/start-web.sh    （或 dsh $PROFILE --no-open）"
echo "  4) 验收：bash scripts/verify.sh"
echo "  5) 宿主补丁（可选）：bash scripts/purge.sh apply $PROFILE   然后重启 DSH"
echo "  6) 用公网域名访问时，把域名加进 cordis.patch.yml 的 trustedHosts（见 README 第五章）"
