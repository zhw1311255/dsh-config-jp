#!/usr/bin/env bash
# DSH 部署脚本（模板）
# 用法: bash scripts/bootstrap.sh <dsh-exec.tgz 路径> <official-purge.tgz 路径>
#
# 目标形态：官方 dsh-purge-community 1.7.26 + 独立 dsh-exec 0.2.0
# 不做什么：不写密钥、不启隧道、不自动 apply 宿主补丁、不自动重启。
set -euo pipefail

EXEC_TGZ="${1:?需要 dsh-exec tgz 路径}"
PURGE_TGZ="${2:?需要官方 purge tgz 路径}"

HOME_DIR="${DSH_HOME:-$HOME/.dsh}"
PROFILE="${PROFILE:-web}"

echo "== 0. 前置检查 =="
for f in "$EXEC_TGZ" "$PURGE_TGZ"; do
  [ -f "$f" ] || { echo "找不到: $f"; exit 1; }
done
command -v dsh >/dev/null || { echo "dsh 未安装"; exit 1; }
command -v pnpm >/dev/null || { echo "pnpm 未安装（dsh plugin 依赖它）"; exit 1; }
echo "  HOME=$HOME_DIR  profile=$PROFILE"

echo "== 1. 备份 =="
STAMP=$(date +%Y%m%d-%H%M%S)
if [ -d "$HOME_DIR/profiles/$PROFILE" ]; then
  cp -a "$HOME_DIR/profiles/$PROFILE" "$HOME_DIR/profiles/$PROFILE.bak-$STAMP"
  echo "  备份: $HOME_DIR/profiles/$PROFILE.bak-$STAMP"
fi

echo "== 2. 安装两个包 =="
dsh plugin --profile "$PROFILE" add "$PURGE_TGZ"
dsh plugin --profile "$PROFILE" add "$EXEC_TGZ"

echo "== 3. 恢复配置模板 =="
mkdir -p "$HOME_DIR/profiles/$PROFILE" "$HOME_DIR/dsh-exec"
cp config/cordis.patch.yml "$HOME_DIR/profiles/$PROFILE/cordis.patch.yml"
cp config/package.json "$HOME_DIR/profiles/$PROFILE/package.json"
cp config/tuning.json "$HOME_DIR/dsh-exec/tuning.json"

echo "== 4. 退役 purge 的 prompt-inject（避免双份注入）=="
if [ -f "$HOME_DIR/prompt-inject.md" ]; then
  SIZE=$(wc -c < "$HOME_DIR/prompt-inject.md")
  if [ "$SIZE" -gt 200 ]; then
    cp "$HOME_DIR/prompt-inject.md" "$HOME_DIR/prompt-inject.md.bak-$SIZE-$STAMP"
    echo '<!-- prompt content is injected by dsh-exec -->' > "$HOME_DIR/prompt-inject.md"
    echo "  已备份 ${SIZE} B 并写入占位"
  else
    echo "  已是占位，跳过"
  fi
fi

echo "== 5. 校验配置树 =="
dsh --profile "$PROFILE" --dump-config > /tmp/dsh-config-tree.yml
grep -qE '^- id: dsh-exec$' /tmp/dsh-config-tree.yml || { echo "dsh-exec entry 未生效"; exit 1; }
grep -qE '^- id: dsh-purge$' /tmp/dsh-config-tree.yml || { echo "dsh-purge entry 未生效"; exit 1; }
grep -A2 '^- id: tool-pwsh' /tmp/dsh-config-tree.yml | grep -q 'disabled: false' || { echo "pwsh 工具未启用"; exit 1; }
echo "  两个 entry + 工具均已生效"

echo "== 6. 完成 =="
echo "  下一步："
echo "    1) 写密钥到 $HOME_DIR/.env（本脚本不处理）"
echo "    2) bash scripts/start-web.sh"
echo "    3) 宿主补丁可选：purge CLI selfcheck --apply 后重启"
