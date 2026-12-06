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

# ---- 平台判定（Linux / macOS）----
OS_KIND=$(uname -s 2>/dev/null | tr '[:upper:]' '[:lower:]')

# ---- 跨平台：sha256（macOS 没有 sha256sum，用 shasum 兜底）----
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1
  elif command -v openssl >/dev/null 2>&1; then openssl dgst -sha256 "$1" | sed 's/.*= *//'
  else echo ""
  fi
}

export PATH="$HOME/.local/bin:$PATH"

PROFILE="${PROFILE:-web}"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
REPO="zhw1311255/dsh-config-jp"
TAG="${TAG:-v1.7.8}"
DSH_VERSION="0.2.1-rc.5"

PURGE_URL="https://github.com/kingcharleslzy-ai/dsh-purge/releases/download/v1.7.26/dsh-purge-community-1.7.26.tgz"
PURGE_SHA="a72948e4bec4a8428cc64112bbb82e25c7a6007be06f172d55153284ae9f017d"
EXEC_NAME="dsh-exec-0.6.1.tgz"
EXEC_SHA="4840f1878b5f3017c2699fdad39715778d9db48c3a5195a53b9fc1c40c7782c2"
# 常量自检：SHA256 必须是 64 个十六进制字符。写短了会表现为「SHA256 不匹配」，
# 很难第一眼看出是常量本身错了（本轮踩过：少写一位 → 63 字符）。
[ "${#EXEC_SHA}" -eq 64 ]  || die "EXEC_SHA 常量长度 ${#EXEC_SHA}，应为 64"
[ "${#PURGE_SHA}" -eq 64 ] || die "PURGE_SHA 常量长度 ${#PURGE_SHA}，应为 64"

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

# PowerShell 7（tool-pwsh 需要名为 pwsh 的可执行文件）
if command -v pwsh >/dev/null 2>&1; then
  ok "pwsh 已存在 ($(pwsh -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' 2>/dev/null))"
elif [ "${SKIP_PWSH:-0}" = "1" ]; then
  warn 'SKIP_PWSH=1：跳过 PowerShell 安装（tool-pwsh 将不可用）'
elif [ "$OS_KIND" != "darwin" ] && command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
  echo '  安装 PowerShell 7（约 100 MB，首次较慢）...'
  if curl -sSL --max-time 120 -o "$TMP/ms.deb" \
       https://packages.microsoft.com/config/ubuntu/24.04/packages-microsoft-prod.deb 2>/dev/null \
     && sudo dpkg -i "$TMP/ms.deb" >/dev/null 2>&1 \
     && sudo apt-get update -qq >/dev/null 2>&1 \
     && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq powershell >/dev/null 2>&1; then
    hash -r 2>/dev/null || true
    ok "pwsh $(pwsh -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' 2>/dev/null)"
  else
    warn 'PowerShell 安装失败（非 Ubuntu 24.04 或网络受限）→ tool-pwsh 暂不可用，见 README「工具与 PowerShell」'
  fi
elif [ "$OS_KIND" = "darwin" ]; then
  warn 'macOS 不自动装 PowerShell：需要 tool-pwsh 时执行 brew install --cask powershell'
else
  warn '没有免密 sudo → 跳过 PowerShell 安装（tool-pwsh 暂不可用；手动装见 README）'
fi

# 图像处理底座（Pillow 基本都有；OpenCV 可选）
if command -v python3 >/dev/null 2>&1; then
  python3 -c 'import PIL' 2>/dev/null && ok 'Pillow 可用' || warn "Pillow 缺失（图像处理需要：$([ "$OS_KIND" = "darwin" ] && echo 'pip3 install pillow' || echo 'sudo apt install python3-pil')）"
  if python3 -c 'import cv2' 2>/dev/null; then
    ok 'OpenCV 可用'
  elif [ "$OS_KIND" != "darwin" ] && [ "${WITH_OPENCV:-0}" = "1" ] && command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    echo '  安装 python3-opencv ...'
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3-opencv >/dev/null 2>&1 \
      && ok 'OpenCV 已装' || warn 'OpenCV 安装失败（可选，不影响核心功能）'
  elif [ "$OS_KIND" = "darwin" ] && [ "${WITH_OPENCV:-0}" = "1" ]; then
    warn 'macOS 不自动装 OpenCV：需要时执行 brew install opencv（Python 绑定用 pip install opencv-python）'
  else
    echo '      跳过 OpenCV（可选；需要时 WITH_OPENCV=1 重跑）'
  fi
fi

say 1 '下载两个包'

echo "  purge: 官方 GitHub Release"
curl -sSL --max-time 300 -o "$TMP/purge.tgz" "$PURGE_URL" || die 'purge 下载失败'
ACTUAL=$(sha256_of "$TMP/purge.tgz")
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
ACTUAL=$(sha256_of "$TMP/$EXEC_NAME")
[ "$ACTUAL" = "$EXEC_SHA" ] || die "dsh-exec SHA256 不匹配: $ACTUAL"
ok "dsh-exec 校验通过"

say 2 '安装两个包'
dsh plugin --profile "$PROFILE" add "$TMP/purge.tgz" || die 'purge 安装失败'
ok 'purge 1.7.26'
dsh plugin --profile "$PROFILE" add "$TMP/$EXEC_NAME" || die 'dsh-exec 安装失败'
EXEC_PKG="$DSH_HOME/profiles/$PROFILE/node_modules/dsh-exec/package.json"
EXEC_VER=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$EXEC_PKG" 2>/dev/null | head -1)
[ -n "$EXEC_VER" ] || EXEC_VER="?"
ok "dsh-exec $EXEC_VER"

say 3 '合并配置（保留你已有的模型设置）'
PROFILE_DIR="$DSH_HOME/profiles/$PROFILE"
mkdir -p "$PROFILE_DIR" "$DSH_HOME/dsh-exec"

# 已有配置先整体备份
if [ -f "$PROFILE_DIR/cordis.patch.yml" ]; then
  cp "$PROFILE_DIR/cordis.patch.yml" "$PROFILE_DIR/cordis.patch.yml.bak-preinstall-$(date +%Y%m%d-%H%M%S)"
fi

MERGE_ARGS=(--template "$ROOT/config/cordis.patch.yml" --target "$PROFILE_DIR/cordis.patch.yml")
# dsh-exec 0.2.0 起自带 dsh.bundle.patch：它本身就是 profile 的一层。
# 此时不能再往 profile patch 写 - insert:，否则会插入第二个实例。
if grep -q "\"dsh-exec\"" "$PROFILE_DIR/package.json" 2>/dev/null; then
  MERGE_ARGS+=(--no-insert)
  ok "dsh-exec 已作为 bundle 层注册（跳过 insert 写入）"
fi
[ "${WITH_EXAMPLE_PROVIDER:-0}" = "1" ] && MERGE_ARGS+=(--with-providers)
node "$ROOT/scripts/merge-config.mjs" "${MERGE_ARGS[@]}" || die '配置合并失败'
node "$ROOT/scripts/merge-package.mjs" --target "$PROFILE_DIR/package.json" || die 'package.json 合并失败'
cp "$ROOT/config/tuning.json" "$DSH_HOME/dsh-exec/tuning.json"
ok 'cordis.patch.yml（合并）/ package.json（合并）/ tuning.json 已写入'

# 合并后必须能被宿主解析，否则回滚
if ! dsh --profile "$PROFILE" --dump-config >/dev/null 2>&1; then
  BAK=$(ls -1t "$PROFILE_DIR"/cordis.patch.yml.bak-preinstall-* 2>/dev/null | head -1)
  [ -n "$BAK" ] && cp "$BAK" "$PROFILE_DIR/cordis.patch.yml" && warn "dump-config 失败，已从 $BAK 回滚"
  die '合并后的配置无法被 DSH 解析'
fi
ok '配置树可解析'

say 3.5 '检查 provider 是否可达'
BASE_URL=$(sed -n 's/^ *baseURL: *\(.*\)$/\1/p' "$PROFILE_DIR/cordis.patch.yml" | head -1)
MODEL_ID=$(sed -n 's/^ *model: *\(.*\)$/\1/p' "$PROFILE_DIR/cordis.patch.yml" | head -1)
if [ -z "$BASE_URL" ]; then
  echo '  配置里没有 provider 段（正常）'
  ok '模型留给你在 DSH 自己的 Models 页配（原有 provider 未被改动）'
  echo '     想直接用示例 provider：WITH_EXAMPLE_PROVIDER=1 重跑，或'
  echo '     node scripts/configure.mjs --provider <名> --base-url <你的/v1地址> --key-env <KEY_ENV> --model <模型>'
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

# bundle 层校验：dependencies 里有 ≠ bundles 里有。
# 缺 bundles 时插件不加载，表现为「装上了但模型照旧」——必须显式挡住。
for b in dsh-purge-community dsh-exec; do
  grep -q "\"$b\"" "$PROFILE_DIR/package.json" || die "bundles 里缺少 $b（插件不会加载）"
done
ok 'bundles 已包含两个插件'

printf '\n\033[32m部署完成\033[0m\n\n下一步：\n'
if [ -n "${BASE_URL:-}" ]; then
  echo "  1) 你原有的模型配置已保留：$BASE_URL（$MODEL_ID）"
  echo "     要换用：node scripts/configure.mjs --list  然后按提示带参数跑一次"
else
  echo '  1) 模型：插件没有改动它，用 DSH 自己的 Models 页配你的 API 即可'
  echo "     想写进配置：node scripts/configure.mjs --provider <名> \\"
  echo "         --base-url <你的/v1地址> --key-env <KEY_ENV> --model <模型id>"
fi
echo "  2) 写密钥到 $DSH_HOME/.env（本脚本不处理）"
echo "       变量名与 provider 的 apiKeyEnv 一致，例如 DEEPSEEK_API_KEY=sk-..."
echo "     chmod 600 $DSH_HOME/.env"
echo "  3) 启动：bash scripts/start-web.sh    （或 dsh $PROFILE --no-open）"
echo "  4) 验收：bash scripts/verify.sh"
echo "  5) 宿主补丁（可选）：bash scripts/purge.sh apply $PROFILE   然后重启 DSH"
echo "  6) 用公网域名访问时，把域名加进 cordis.patch.yml 的 trustedHosts（见 README 第五章）"
