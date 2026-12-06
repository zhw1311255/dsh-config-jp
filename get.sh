#!/usr/bin/env bash
# 一行安装引导（不需要 git，不需要先 clone）
#
# 用法：
#   curl -fsSL https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/main/get.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/main/get.sh | bash -s -- --exec-only
#
# 参数：
#   --exec-only          只装 dsh-exec（适合已经装了 purge 的人）
#   --profile <name>     web（默认）或 desktop
#   --ref <ref>          固定仓库版本，默认 main（可给 tag，如 v1.7.8）
#   --dry-run            只打印将要做什么
#   -h | --help          帮助
#
# 环境变量透传：DSH_HOME / SKIP_PWSH=1 / WITH_OPENCV=1 / WITH_EXAMPLE_PROVIDER=1
#
# 它做什么：
#   1) 下载本仓库快照到临时目录（codeload，不需要 git）
#   2) 从 install.sh 里读出「当前发布的 dsh-exec 版本与 SHA256」（单一事实源，避免两处漂移）
#   3) 完整模式：直接跑仓库里的 install.sh（它会装 purge + dsh-exec 并合并配置）
#      执行层模式：只下 dsh-exec 的 release 包，校验 SHA，dsh plugin add，并确保进 bundles
#   4) 打印下一步（密钥 / 启动 / 验收）
#
# 不做：不写密钥、不改宿主源码、不自动重启 DSH。
set -uo pipefail

REPO_OWNER="zhw1311255"
REPO_NAME="dsh-config-jp"
REF="main"
MODE="${DSH_MODE:-auto}" # auto | full | exec
PROFILE="${PROFILE:-web}"
DSH_HOME="${DSH_HOME:-$HOME/.dsh}"
DRY=0

say()  { printf '\n\033[36m[%s]\033[0m %s\n' "$1" "$2"; }
ok()   { printf '      \033[32mOK\033[0m  %s\n' "$1"; }
warn() { printf '      \033[33mWARN\033[0m  %s\n' "$1"; }
die()  { printf '\n\033[31mERROR\033[0m  %s\n' "$1"; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --exec-only) MODE="exec" ;;
    --full) MODE="full" ;;
    --profile) shift; PROFILE="${1:-web}" ;;
    --ref) shift; REF="${1:-main}" ;;
    --dry-run) DRY=1 ;;
    -h|--help) sed -n '2,26p' "$0"; exit 0 ;;
    *) die "未知参数: $1" ;;
  esac
  shift
done

# macOS 没有 sha256sum，用 shasum 兜底
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | cut -d' ' -f1
  else
    node -e 'const c=require("crypto"),f=require("fs");console.log(c.createHash("sha256").update(f.readFileSync(process.argv[1])).digest("hex"))' "$1"
  fi
}

command -v curl >/dev/null || die "需要 curl"
command -v tar  >/dev/null || die "需要 tar"
# dsh 是否存在按模式区分：exec 只装插件（需要 dsh 已装）；full 会让 install.sh 代装 DSH
if ! command -v dsh >/dev/null 2>&1; then
  if [ "$MODE" = "exec" ]; then
    die "dsh 不在 PATH：执行层模式需要先装好 DSH；或改用 --full 让脚本代装"
  else
    warn "dsh 不在 PATH → 全量模式会通过 npm 安装 DSH CLI"
  fi
fi

# auto：已装 purge 就只加执行层，否则全量（两个包都装）
if [ "$MODE" = "auto" ]; then
  PKG_AUTO="$DSH_HOME/profiles/$PROFILE/package.json"
  if [ -f "$PKG_AUTO" ] && grep -q '"dsh-purge-community"' "$PKG_AUTO" 2>/dev/null; then
    MODE="exec"
  else
    MODE="full"
  fi
fi

printf '\033[36mDSH 插件安装引导\033[0m  repo=%s/%s  ref=%s  mode=%s  profile=%s\n' \
  "$REPO_OWNER" "$REPO_NAME" "$REF" "$MODE" "$PROFILE"

say 0 '下载仓库快照'
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# 先解析 commit SHA 再按 SHA 下载：branch 快照会被 CDN 缓存，实测拿到过旧代码且不报错。
API="https://api.github.com/repos/$REPO_OWNER/$REPO_NAME/commits/$REF"
SHA=$(curl -sS --max-time 20 "$API" 2>/dev/null | grep -oE '"sha":"[0-9a-f]{40}' | head -1 | cut -d'"' -f4)
if [ -n "$SHA" ]; then
  URL="https://codeload.github.com/$REPO_OWNER/$REPO_NAME/tar.gz/$SHA"
  echo "  commit: $SHA（不可变快照）"
else
  URL="https://codeload.github.com/$REPO_OWNER/$REPO_NAME/tar.gz/refs/$([ "$REF" = "main" ] && echo heads || echo tags)/$REF"
  warn "无法解析 commit SHA（可能限流），退回分支快照"
fi
echo "  $URL"
curl -fsSL --max-time 180 "$URL" -o "$TMP/repo.tar.gz" || die "下载失败（检查网络或换个 --ref）"
mkdir -p "$TMP/repo" && tar -xzf "$TMP/repo.tar.gz" -C "$TMP/repo" --strip-components=1 || die "解包失败"
[ -f "$TMP/repo/install.sh" ] || die "仓库快照里没有 install.sh"
# 内容校验：防止 CDN 缓存导致拿到旧代码却静默成功（实测踩过）
grep -q "bundles 已包含两个插件" "$TMP/repo/install.sh" || die "下载到的是旧版 install.sh（缓存？）。稍后重试或指定 --ref <tag>"
grep -q "merge-package.mjs" "$TMP/repo/install.sh" || die "快照与预期不符：install.sh 未引用 merge-package.mjs"
ok "仓库已就绪（$(du -sh "$TMP/repo" | cut -f1)）"

say 1 '读取发布版本（单一事实源：install.sh）'
SRC="$TMP/repo/install.sh"
TAG=$(sed -n 's/^TAG="\${TAG:-\(.*\)}"$/\1/p' "$SRC" | head -1)
EXEC_NAME=$(sed -n 's/^EXEC_NAME="\(.*\)"$/\1/p' "$SRC" | head -1)
EXEC_SHA=$(sed -n 's/^EXEC_SHA="\(.*\)"$/\1/p' "$SRC" | head -1)
[ -n "$TAG" ] && [ -n "$EXEC_NAME" ] && [ -n "$EXEC_SHA" ] || die "无法从 install.sh 解析发布版本"
[ "${#EXEC_SHA}" -eq 64 ] || die "EXEC_SHA 长度异常（${#EXEC_SHA}）"
ok "$TAG / $EXEC_NAME / ${EXEC_SHA:0:12}…"

if [ "$DRY" -eq 1 ]; then
  say 2 'dry-run：将执行'
  if [ "$MODE" = "full" ]; then
    echo "  PROFILE=$PROFILE bash install.sh（临时目录里的仓库）"
  else
    echo "  下载 https://github.com/$REPO_OWNER/$REPO_NAME/releases/download/$TAG/$EXEC_NAME"
    echo "  校验 SHA256 → dsh plugin --profile $PROFILE add → 确保进 bundles"
  fi
  exit 0
fi

if [ "$MODE" = "full" ]; then
  say 2 '完整安装（purge + dsh-exec，含配置合并）'
  # 分流：有 dsh CLI → install.sh；只有客户端 profile → 客户端安装（不装 CLI）
  if ! command -v dsh >/dev/null 2>&1 && [ -f "$DSH_HOME/profiles/$PROFILE/package.json" ] && [ -f "$TMP/repo/install-client.ps1" ]; then
    warn '无 dsh 命令但检测到客户端 profile → 本平台的客户端安装请用 get.ps1（PowerShell）'
  fi
  ( cd "$TMP/repo" && PROFILE="$PROFILE" bash install.sh ) || die "install.sh 失败（见上方输出）"
else
  say 2 '只装执行层 dsh-exec'
  ASSET="$TMP/$EXEC_NAME"
  curl -fsSL --max-time 300 -o "$ASSET" \
    "https://github.com/$REPO_OWNER/$REPO_NAME/releases/download/$TAG/$EXEC_NAME" || die "下载 dsh-exec 失败"
  ACTUAL=$(sha256_of "$ASSET")
  [ "$ACTUAL" = "$EXEC_SHA" ] || die "SHA256 不匹配：期望 $EXEC_SHA 实际 $ACTUAL"
  ok "SHA256 校验通过"
  dsh plugin --profile "$PROFILE" add "$ASSET" || die "dsh plugin add 失败"
  # 依赖里有 ≠ 会加载：确保真的进了 bundles
  PKG="$DSH_HOME/profiles/$PROFILE/package.json"
  if [ -f "$PKG" ] && [ -f "$TMP/repo/scripts/merge-package.mjs" ]; then
    node "$TMP/repo/scripts/merge-package.mjs" --target "$PKG" 2>&1 | sed 's/^/  /' || warn "bundles 校验脚本失败"
  fi
  ok "dsh-exec 已安装"
fi

say 3 '下一步'
cat <<EOF
  1) 密钥：写进 \$HOME/.dsh/.env（变量名 = provider 的 apiKeyEnv），然后 chmod 600
     已有则可跳过；脚本不会替你写，也不会打印你的 key。
  2) 启动：重启 DSH（桌面端点重启应用；web 端可跑仓库里的 scripts/restart.sh）
  3) 确认：日志出现 [dsh-exec] <版本> ready: …
  4) 验收：bash scripts/verify.sh   （末行必须是 0 FAIL）
  5) 面板：http://127.0.0.1:<端口>/dsh-exec
EOF
