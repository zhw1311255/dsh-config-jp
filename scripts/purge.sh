#!/usr/bin/env bash
# 单独部署 / 检查 dsh-purge-community 官方 1.7.26
# 用法:
#   bash scripts/purge.sh install [profile]   # 下载校验 + 安装
#   bash scripts/purge.sh status  [profile]   # 状态
#   bash scripts/purge.sh apply   [profile]   # 应用宿主补丁（需重启生效）
#   bash scripts/purge.sh revert  [profile]   # 回滚宿主补丁
set -euo pipefail

ACTION="${1:-status}"
PROFILE="${2:-web}"
HOME_DIR="${DSH_HOME:-$HOME/.dsh}"
VERSION="1.7.26"
URL="https://github.com/kingcharleslzy-ai/dsh-purge/releases/download/v${VERSION}/dsh-purge-community-${VERSION}.tgz"
EXPECT="a72948e4bec4a8428cc64112bbb82e25c7a6007be06f172d55153284ae9f017d"

PURGE_DIR="$HOME_DIR/profiles/$PROFILE/node_modules/dsh-purge-community"
CLI="$PURGE_DIR/bin/dsh-purge.js"
HOST_BASE="$HOME/.local/lib/node_modules/@deepseek-ai/dsh/node_modules/@deepseek-ai"

case "$ACTION" in
  install)
    echo "== 下载 purge $VERSION =="
    TMP=$(mktemp -d)
    curl -sSL --max-time 180 -o "$TMP/dsh-purge.tgz" "$URL"
    ACTUAL=$(sha256sum "$TMP/dsh-purge.tgz" | cut -d' ' -f1)
    echo "  SHA256: $ACTUAL"
    [ "$ACTUAL" = "$EXPECT" ] || { echo "校验失败"; exit 1; }
    echo "  校验通过"
    dsh plugin --profile "$PROFILE" add "$TMP/dsh-purge.tgz"
    echo "  安装完成（重启 DSH 加载；补丁需单独 apply）"
    ;;
  status)
    [ -f "$CLI" ] || { echo "purge 未安装"; exit 1; }
    DSH_BASE="$HOST_BASE" node "$CLI" selfcheck
    ;;
  apply)
    [ -f "$CLI" ] || { echo "purge 未安装"; exit 1; }
    DSH_BASE="$HOST_BASE" node "$CLI" selfcheck --apply
    echo "  补丁已写入宿主文件，重启 DSH 后生效"
    ;;
  revert)
    [ -f "$CLI" ] || { echo "purge 未安装"; exit 1; }
    DSH_BASE="$HOST_BASE" node "$CLI" revert
    echo "  宿主补丁已回滚，重启 DSH 后生效"
    ;;
  *)
    echo "用法: purge.sh <install|status|apply|revert> [profile]"; exit 1
    ;;
esac
