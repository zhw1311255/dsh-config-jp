# AGENTS.md

本文件是给 AI 代理看的安装约定。拿到本仓库地址后，按下面照做即可。

## 目标

在目标机器上安装两个包：官方 `dsh-purge-community` + 执行层 `dsh-exec`。

## 前置检查（只有一条硬要求）

- Node.js 主版本 ≥ 18（`node -v`）
- 其余（pnpm / dsh / PowerShell 7）由安装脚本自动补齐

不满足 Node ≥ 18 → 停下告知用户，不要自行安装 Node。

## 桌面客户端（没有 dsh 命令）优先用界面

如果这台机器只有 DSH 桌面端（`DeepSeek.exe`）、没有 `dsh` 命令行，**不要为装插件去装 CLI**。
在客户端里操作：

**推荐：直接跑下面那条 Windows 命令即可**——脚本会自动判断：
有 `dsh` 命令就走 CLI 安装；只有桌面客户端，就走文件级安装（`install-client.ps1`），
**不会**在你机器上多装一套 CLI。

也可以手动在界面里装：

1. 打开 DSH → 设置 → **插件 → 添加插件**
2. 填入下面任一：
   - 仓库地址：`https://github.com/zhw1311255/dsh-config-jp`
   - 或 tarball 直链：`https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.7.9/dsh-exec-0.6.1.tgz`
3. 安装完成后，在已安装插件列表确认 `dsh-exec` 的版本
4. 完全退出客户端（含托盘）后重新打开

> 包内已声明 `dsh.install`（`preferred: tarball`），客户端据此拉取安装包，与官方 purge 的方式一致。

## 安装命令（按平台选一条，原样执行，不要改 URL 与参数）

固定版本用 `v1.7.9`（不可变）；跟随最新用 `main`。

Windows（PowerShell，一行）：

```powershell
$f="$env:TEMP\g.ps1"; irm https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/v1.7.9/get.ps1 -OutFile $f -UseBasicParsing; $env:DSH_MODE="full"; powershell -NoProfile -ExecutionPolicy Bypass -File $f
```

macOS / Linux：

```bash
curl -fsSL https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/v1.7.9/get.sh | bash -s -- --full
```

已经装过 `dsh-purge-community`、只需要执行层：把 `full` 换成 `exec`（Windows 改 `DSH_MODE`），
Git 侧把 `--full` 换成 `--exec-only`。

## 成功判定（三条必须全部出现）

1. `OK  pwsh`（工具层；缺失则模型无法执行命令）
2. `bundles 已包含两个插件`
3. `两个 entry 已生效`

## 失败处理

停下，把最后 20 行原始输出贴给用户。**禁止**：

- 重试同一命令
- 手工编辑 `~/.dsh/profiles/*/cordis.patch.yml` 或 `package.json`
- 自行安装 Node / 修改系统 PATH / 关闭杀毒软件

## 装完回报（用命令取实际值）

Windows：

```powershell
$p="$env:USERPROFILE\.dsh\profiles\desktop"
(Get-Content -Raw "$p\package.json" | ConvertFrom-Json).dsh.profile.bundles
(Get-Content -Raw "$p\node_modules\dsh-exec\package.json" | ConvertFrom-Json).version
(Get-Content -Raw "$p\node_modules\dsh-purge-community\package.json" | ConvertFrom-Json).version
```

macOS / Linux：把路径换成 `~/.dsh/profiles/web`，profile 名按实际（`desktop` / `web`）。

回报四项：系统与架构、两个包版本、bundles 实际内容、是否出现 ERROR 行。

## 生效条件

必须**重启 DSH**。重启后日志出现以下行才算真正加载：

```
[dsh-exec] <版本> ready: arms=3 ask=... inject=head boost=true capability=true
```

重启前不要判定为失败。

## 更多

- 部署与故障排查：`README.md`、`docs/DEPLOY.md`、`docs/TROUBLESHOOT.md`
- 面向 AI 的详细闸门版提示词：`docs/AI-INSTALL.md`
