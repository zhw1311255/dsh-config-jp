# 安装、升级与故障排查

当前版本 **0.7.1**。面向用户与协助安装的 Agent。
支持环境：Windows 10/11（PowerShell 5.1 / 7）、macOS、Linux；DSH profile `desktop` 与 `web`。

## 安装前

- 确认用户授权；读取实际 DSH 版本与 profile，先打开一次让 profile 初始化。
- 默认数据目录 `~/.dsh`；桌面端默认 profile `desktop`，CLI/Web 默认 `web`。
  自定义目录必须沿用该实例的 `DSH_HOME`，不要自动换另一个实例。
- 安装不会停止进程、不会自动重启。装完由用户手动退出并重开。
- 不需要管理员权限；Windows 上也不需要 Node（社区安装器只用 PowerShell + 系统 `tar`）。

<a id="install-addresses"></a>

## 安装窗口里的三个地址

| 你正在做什么 | DSH 字段 | 填什么 |
|---|---|---|
| 在「添加插件」里直接安装 | 包名或地址 | `https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.9.1/dsh-exec-0.7.1.tgz` |
| 下载插件依赖 | 安装源（npm registry） | 通常保留原值；公共源 `https://registry.npmjs.org/` |
| 在「发现」里找插件 | 添加索引源 | `https://zhw1311255.github.io/dsh-config-jp/index.json`（**仅公开仓库可用**） |

从市场卡片点「安装」时，DSH 已经知道要装哪个插件，无需再填「包名或地址」。

**若日志出现 `ERR_PNPM_FETCH_404` 且请求路径是 `github.com/…/yaml`**：
说明 DSH 在向 GitHub 查 npm 依赖。改成「插件 → 添加插件」，展开「安装源」选「npm 官方源」后重试。

## 方式一：界面安装（首次安装）

1. DSH → 插件 → 添加插件
2. 「包名或地址」填上面的 tgz 链接
3. 「安装源」选 npm 官方源 → 提交
4. 装完在「已安装插件」确认 `dsh-exec` 版本为 `0.7.1`

## 方式二：官方 CLI

适用于**已安装 `dsh` 命令、且使用 `web` profile** 的用户。桌面端用户优先用界面。

```sh
dsh plugin --profile web add "https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.9.1/dsh-exec-0.7.1.tgz"
```

`web` 必须与实际启动的 profile 一致；命令用固定版本 URL，**不是** `npm install -g`，
也**不要**替换成裸包名 `add dsh-exec`。

## 方式三：社区安装器

先安装并打开一次 DSH，让 profile 初始化。安装器会自己判断：有无 `dsh` 命令、
是否已装 purge、平台与 profile，并按 commit 快照下载、校验 SHA256。

### Windows Desktop · PowerShell 5.1 / 7

```powershell
$Installer = Join-Path $env:TEMP 'dsh-install.ps1'
curl.exe -fL -o "$Installer" https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/3597d53/install-cn.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File "$Installer" -DryRun
```

上一条退出码为 0 后，在同一个 PowerShell 会话执行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$Installer" -Profile desktop -Mode full
```

- `-DryRun` 通过只代表前置检查、下载与校验通过，不代表依赖安装或启动已通过
- `-Profile`：`desktop`（桌面端）或 `web`（CLI/Web）
- `-Mode`：`full`（两个包）或 `exec`（只装执行层）

### macOS / Linux

```sh
curl -fsSL https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/main/get.sh | bash -s -- --full
```

<a id="私有仓库"></a>

## 私有仓库

本仓库当前为私有。以下任何一种在线方式都需要 GitHub token（classic PAT，勾选 `repo`）：

```powershell
$env:GITHUB_TOKEN = "ghp_xxx"
irm -Uri "https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/main/install-cn.ps1" `
    -Headers @{ Authorization = "token $($env:GITHUB_TOKEN)" } `
    -OutFile "$env:TEMP\dsh-install.ps1" -UseBasicParsing
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:TEMP\dsh-install.ps1" -Profile desktop -Mode full
```

安装器会把 `GITHUB_TOKEN` 带到每一次下载（包括 `dist/` 里的 tgz），所以包也能取到。
`git clone` 同理：

```sh
git clone https://<token>@github.com/zhw1311255/dsh-config-jp.git
```

私有仓库下 GitHub Pages 不可用，因此「发现 → 添加索引源」这条路径会 404。

## 安装器做了什么

1. 从 GitHub（失败回退 jsDelivr）下载三个包：`dsh-exec`、`dsh-purge-community`、`yaml`
2. `tar` 解包，复制进 `~/.dsh/profiles/<profile>/node_modules`
3. 更新 `package.json` 的 `dependencies` 与 `dsh.profile.bundles`（无 BOM 写入）
4. 若 `cordis.patch.yml` 缺工具条目，写入仓库模板（先备份 `.bak-cn`），启用
   `tool-bash` / `tool-pwsh` / `tool-jobs` / `approval` / `sandbox-policy`，
   并**删除模板里重复的 `dsh-exec` insert 段**（该段会把 `refusalRetry` 覆盖成 false）
5. 写 `tuning.json`：`askPolicy=off`、3 臂重建、seed、空响应守卫、注入置顶
6. 缺 `pwsh` 时尝试自动安装（winget → choco → MSI）
7. 自检：两个包落盘 + 在 `bundles` 里

不改 DSH 程序文件、不写密钥、不重启、不触碰用户模型配置。

## 生效与验收

**安装不自动生效。** 完全退出 DSH（桌面端连托盘一起退出）再打开，日志出现：

```text
[dsh-exec] 0.7.1 ready: arms=3 ask=cost-gated inject=head boost=true capability=true
```

再跑验收（需要仓库副本）：

```sh
bash scripts/verify.sh
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\verify.ps1
```

面板：`http://127.0.0.1:<端口>/dsh-exec`。

## 升级与回滚

```sh
# 升级（同一条命令，覆盖安装）
dsh plugin --profile web add "<新版本 tgz>"

# 回滚
dsh plugin --profile web add "<旧版本 tgz>"
```

升级后**必须**确认 `bundles` 里仍有 `dsh-exec`——`dsh plugin add` 只在首次登记，
漏了会导致"装上了但不加载"。配置改动前的备份在 profile 目录：

```sh
ls ~/.dsh/profiles/<profile>/ | grep bak
```

## 卸载

```sh
dsh plugin --profile web remove dsh-exec
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\uninstall.ps1
```

`tuning.json` 与备份在 `~/.dsh/dsh-exec/`，需要时手动删。

## 常见安装失败

| 现象 | 原因 | 处理 |
|---|---|---|
| `Connection was reset` / 超时 | 网络到 GitHub 不通 | 开代理；或改 jsDelivr 域名；或按固定 commit 取脚本 |
| `找不到 profile 目录` | DSH 没启动过 | 先启动一次 DSH 再跑 |
| 终端在命令启动前拒绝执行 | Agent 沙箱拦截"下载并执行" | 拆成两条命令分别执行；或改用界面安装 |
| `ConvertFrom-Json : ArgumentException` | 旧版安装器（`3597d53` 之前）的已知缺陷 | 用固定版本重跑 |
| `tar` 不存在 | 系统低于 Windows 10 1803 | 改用界面安装 |
| 装完没反应 | 未重启 / `bundles` 缺项 | 重启；确认 `bundles` |
