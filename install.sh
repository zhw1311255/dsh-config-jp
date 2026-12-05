#!/usr/bin/env bash
# 一键部署 dsh-config-jp 到本机（官方 purge + 独立 dsh-exec）
#
# 用法:
#   bash install.sh                 # 默认 profile=web
#   PROFILE=desktop bash install.sh # 桌面端
#
# 做的事：补齐依赖（node/runtime 已有；自动装 pnpm 与 DSH）→ 下载两个包并校验 SHA256
#        → dsh plugin add → 恢复配置 → 退役 purge 的 prompt-inject → 打印下一步
# 不做：不写密钥、不自动 apply 宿主补丁、不启动服务、不重启。
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"

PROFILE="${PROFILE:-web}"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
REPO="zhw1311255/dsh-config-jp"
TAG="${TAG:-v1.1.0}"
DSH_VERSION="0.2.1-rc.5"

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

TMP="$(mktemp -d)"
TMP_DSH="$TMP/dsh-bootstrap"
trap 'rm -rf "$TMP"' EXIT

printf '\033[36mDSH 一键部署（分离版：官方 purge + 独立 dsh-exec）\033[0m\n'
echo "  DSH_HOME = $DSH_HOME"
echo "  profile  = $PROFILE"

say 0 '补齐依赖（干净机器也能跑）'
command -v curl >/dev/null || die '需要 curl（apt install curl / dnf install curl）'
command -v node >/dev/null || die '需要 Node ≥18（本项目用 tgz 装 DSH，不强制全局 npm 权限）'
command -v npm  >/dev/null || die '需要 npm（随 Node 一起安装）'

# npm 全局目录不可写时，自动切到 ~/.local（避免 EACCES）
ensure_npm_prefix() {
  local prefix
  prefix="$(npm config get prefix 2>/dev/null || echo /usr)"
  if [ ! -w "$prefix" ]; then
    warn "npm 全局目录 $prefix 不可写 → 改用 $HOME/.local"
    npm config set prefix "$HOME/.local" >/dev/null 2>&1 || die 'npm config set prefix 失败'
    export PATH="$HOME/.local/bin:$PATH"
    ok "prefix 已切到 $HOME/.local"
  fi
}

if ! command -v pnpm >/dev/null 2>&1; then
  ensure_npm_prefix
  echo '  安装 pnpm ...'
  npm i -g pnpm --no-fund --no-audit >/dev/null 2>&1 || die 'pnpm 安装失败'
  ok "pnpm $(pnpm -v 2>/dev/null)"
else
  ok "pnpm 已存在 ($(pnpm -v))"
fi

if ! command -v dsh >/dev/null 2>&1; then
  ensure_npm_prefix
  echo "  安装 DSH $DSH_VERSION ..."
  DSH_TGZ="$TMP_DSH/dsh.tgz"
  mkdir -p "$TMP_DSH"
  curl -sSL --max-time 300 -o "$DSH_TGZ" \
    "https://registry.npmjs.org/@deepseek-ai/dsh/-/dsh-$DSH_VERSION.tgz" || die 'DSH 下载失败'
  npm i -g "$DSH_TGZ" --no-fund --no-audit >/dev/null 2>&1 || die 'DSH 安装失败'
  hash -r 2>/dev/null || true
  ok "dsh $(dsh --version 2>/dev/null | tail -1)"
else
  ok "dsh 已存在 ($(dsh --version 2>/dev/null | tail -1))"
fi

say 1 '下载两个包'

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

say 3.5 '检查 provider 是否可达'
BASE_URL=$(sed -n 's/^ *baseURL: *\(.*\)$/\1/p' "$PROFILE_DIR/cordis.patch.yml" | head -1)
MODEL_ID=$(sed -n 's/^ *model: *\(.*\)$/\1/p' "$PROFILE_DIR/cordis.patch.yml" | head -1)
if [ -z "$BASE_URL" ]; then
  warn '配置里没读到 baseURL，可能缺少 providers 段'
else
  echo "  baseURL = $BASE_URL"
  echo "  model   = ${MODEL_ID:-未设置}"
  case "$BASE_URL" in
    http://127.0.0.1:*|http://localhost:*)
      if ! curl -s -o /dev/null --max-time 3 "$BASE_URL/models" 2>/dev/null; then
        warn '这是一个本机地址且当前不可达 → 装上后模型会失败'
        warn '请先换成你自己的 API：'
        warn '  node scripts/configure.mjs --provider <名> --base-url <你的/v1地址> \'
        warn '       --key-env <KEY_ENV> --model <模型id>'
      else
        ok '本机 provider 可达'
      fi
      ;;
    *)
      if curl -s -o /dev/null --max-time 5 "$BASE_URL/models" 2>/dev/null; then
        ok 'provider 可达'
      else
        warn "provider 暂时不可达（可能是需要 key，或网络限制）：$BASE_URL"
        warn '确认 baseURL 与 key 后再启动；换模型用 node scripts/configure.mjs'
      fi
      ;;
  esac
fi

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
