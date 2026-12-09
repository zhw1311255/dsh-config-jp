# 发版流程

一条命令完成：改版本 → 跑测试 → 打包 → 更新安装器常量与 `index.json` → 提交（含 commit 回填）→ 可选推送与建 Release。

## 命令

```sh
node scripts/release.mjs --bump patch            # 0.7.2 → 0.7.3，只提交不推送
node scripts/release.mjs --version 0.8.0 --publish  # 指定版本并推送 + 建 Release
node scripts/release.mjs --version 0.8.0 --dry-run   # 只看会做什么
```

npm 脚本别名：`npm run release -- --bump patch`。

## 它改了哪些地方（缺一处就会「装上了但装错」）

| 位置 | 改什么 |
|---|---|
| `package.json` | `version`、`dsh.install.tarball` |
| `install.sh` | `TAG` / `EXEC_NAME` / `EXEC_SHA` |
| `install.ps1` | `$Tag` / `$ExecName` / `$ExecSha` |
| `install-client.ps1` | `$execName` / `$execShaExpected` / `$tag` |
| `install-cn.ps1` | `dist/dsh-exec-<ver>.tgz` 与 release 直链 |
| `SHA256SUMS.txt` | 新包的 SHA256 |
| `index.json` | `version`、`publishTimestamp`、`source.commit` |
| `dist/` | 放入新包，保留最近两个 |

## 为什么 `index.json` 的 commit 要回填

市场按 `source.commit` 取包，它必须指向「包含新版本 `package.json` 的那次提交」。
脚本的顺序是：提交 → 拿到 SHA → 写进 `index.json` → `--amend`，保证两者在同一个提交里。

## 发完之后

1. 等 60 秒，确认索引更新：

   ```sh
   curl -s https://zhw1311255.github.io/dsh-config-jp/index.json | grep -o '"version": "[^"]*"'
   ```

2. 镜像由 Actions 自动同步（`Sync mirrors`，会先跑测试）。
3. 装一遍验收：`bash scripts/verify.sh`（Linux/macOS）或 `scripts\verify.ps1`（Windows）。

## 回滚

```sh
git revert <release commit>        # 版本与常量一起回退
gh release delete <tag> --yes      # 删掉发错的 Release
```

镜像与主仓库的旧布局底片：tag `separated-2026-12-09`。
