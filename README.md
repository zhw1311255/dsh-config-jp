# dsh-exec — DSH 执行层插件

> 给 **DSH（DeepSeek Harness）** 用的执行层插件，与官方 `dsh-purge-community` 搭配部署。
> 当前版本：**0.6.1** · 适配 DSH **0.2.1-rc.1 ~ 0.2.2-rc.3**（`>=0.2.1-rc.1 <0.3.0`）
> 平台：Windows 10/11 · macOS · Linux

一句话：**让模型按你的要求动手干活**，而不是先反问、先声明边界、先给替代方案。

---

## 0. 30 秒版本

- 它管四件事：**推脱重建**（判到推脱就换话术重发，3 臂）、**能力清单协议**（动手前先看工具）、
  **强化尾段**（外部目标先给完整方案）、**自动接管 purge 的注入文件**（避免两套规则互相稀释）。
- 与官方 purge **共存**：purge 管宿主补丁与权限，本插件管执行取向，两者不冲突。
- 装完**必须重启 DSH**，日志出现 `[dsh-exec] ... ready:` 才算加载成功。

---

## 安装

**让 AI 安装**，把下面这句话发给能操作本机的 Agent：

> 帮我把 https://github.com/zhw1311255/dsh-config-jp 的最新稳定版装到我正在用的 DSH。先读仓库 AGENTS.md 的安装章节，检查有没有旧版，有就保留设置原地迁移。装好告诉我实际版本和 profile，重启由我自己操作。

### 方式一：DSH 官方界面（首次安装，推荐）

1. 打开 DSH 的「插件 → 发现 → 添加索引源」。没有「发现」就先到「插件 → 实验性插件 → 更多」启用「自定义插件市场」。
2. 粘贴这一行，保存后找到 **dsh-exec**：

   ```text
   https://zhw1311255.github.io/dsh-config-jp/index.json
   ```

3. 点「安装」。完成后到已安装插件列表查看 `dsh-exec` 的版本。

**要装另一个包（官方 purge）**，再加一条索引源，然后在列表里把 `dsh-purge Community` 也装上：

```text
https://kingcharleslzy-ai.github.io/dsh-purge/index.json
```

**或者直接在「插件 → 添加插件」里填 TGZ**：

```text
https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.7.8/dsh-exec-0.6.1.tgz
```

### 方式二：DSH 官方 CLI（首次安装）

适用于**已经安装 `dsh` 命令、且使用 `web` profile 的 CLI/Web 用户**。桌面版用户优先用上面的界面；不要为了装插件再用 `npx` 下载另一套宿主。

```sh
dsh plugin --profile web add "https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.7.8/dsh-exec-0.6.1.tgz"
```

`web` 必须与实际启动的 profile 一致；自定义数据目录需要沿用该实例的 `DSH_HOME`。
命令使用固定版本 URL；**不是** `npm install -g`，也**不要**替换成裸包名 `add dsh-exec`。

### 方式三：社区安装器（自动识别环境，带校验与自检）

先安装并打开一次 DSH，让实际 profile 初始化。安装器会自己判断：有无 `dsh` 命令、
是否已装 purge、平台与 profile，并按 commit 快照下载、校验 SHA256。

#### Windows Desktop · PowerShell 5.1 / 7

```powershell
$Installer = Join-Path $env:TEMP 'dsh-install.ps1'
curl.exe -fL -o "$Installer" https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/3597d53/install-cn.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File "$Installer" -DryRun
```

上一条退出码为 0 后，在同一 PowerShell 会话中执行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$Installer" -Profile desktop -Mode full
```

`-DryRun` 通过只代表前置检查、下载与校验通过，不代表依赖安装或启动已通过。
`-Profile` 用 `desktop`（桌面端）或 `web`（CLI/Web）；`-Mode full` 装两个包，`-Mode exec` 只装执行层。

#### macOS / Linux

```sh
curl -fsSL https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/main/get.sh | bash -s -- --full
```

### 安装窗口里的三个地址

| 你正在做什么 | DSH 字段 | 填什么 |
| --- | --- | --- |
| 在「发现」里找到插件 | 添加索引源 | `https://zhw1311255.github.io/dsh-config-jp/index.json` |
| 在「添加插件」里直接安装 | 包名或地址 | 带版本号的 `dsh-exec-<版本>.tgz` 下载链接（见方式一） |
| 下载插件依赖 | 安装源（npm registry） | 通常保留原值；公共源是 `https://registry.npmjs.org/` |

从市场卡片点「安装」时，DSH 已经知道要装哪个插件，无需再填「包名或地址」。
若日志出现 `ERR_PNPM_FETCH_404` 且请求路径是 `github.com/…/yaml`，说明 DSH 在向 GitHub 查 npm 依赖：
重试时改用「添加插件」，展开「安装源」选「npm 官方源」再提交。

---

## 生命周期：装 → 重启 → 验收

**安装不自动生效**。装完必须完全退出 DSH（桌面端连托盘一起退出）再打开，日志出现：

```
[dsh-exec] 0.6.1 ready: arms=3 ask=cost-gated inject=head boost=true capability=true
```

再跑验收（可选，需要仓库副本）：

```sh
bash scripts/verify.sh          # Linux / macOS
```
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\verify.ps1   # Windows
```

面板：`http://127.0.0.1:<端口>/dsh-exec`（只读，`?format=json` 给机器读）。

---

## 症状 → 动作

| 症状 | 先查 | 动作 |
| --- | --- | --- |
| 装完模型行为没变化 | 日志有没有 `[dsh-exec] ... ready:` | 没有 → 没加载：看 `bundles` 是否含 `dsh-exec`，重启 |
| 日志有 ready 但仍推脱 | 面板的 `refusalMax` / `askPolicy` | 调 `tuning.json`（热生效），见 [docs/CAPABILITIES](docs/CAPABILITIES.md) |
| 工具不可用（模型说没能力） | `tuning.json` 的 `capabilityProtocol` | 开它；再查宿主有没有 `tool-pwsh` / `tool-bash` |
| 与 purge 冲突（同一件事重试两次） | 面板 `retryOwner` | 本插件会自动让位给 purge；也可显式关 `refusalRetry` |
| 升级后失效 | profile 的 `bundles` | `dsh plugin add` 只在首次登记，升级后要确认仍在 `bundles` |

完整排查见 [docs/TROUBLESHOOT.md](docs/TROUBLESHOOT.md)。

---

## 卸载

```sh
dsh plugin --profile web remove dsh-exec
```
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\uninstall.ps1
```

`tuning.json` 与备份在 `~/.dsh/dsh-exec/`，需要时手动删。

---

## 文档

| 文档 | 什么时候看 |
| --- | --- |
| [AGENTS.md](AGENTS.md) | 让 Agent 安装时读这个 |
| [docs/INSTALL](docs/DEPLOY.md) | 部署细节、profile/bundles 关系 |
| [docs/CAPABILITIES](docs/CAPABILITIES.md) | 四层能力与 tuning 全量键 |
| [docs/TROUBLESHOOT](docs/TROUBLESHOOT.md) | 装上了不生效、与 purge 冲突 |
| [docs/ANTI-REFUSAL](docs/ANTI-REFUSAL.md) | 推脱重建的判定规则与实测 |
| [docs/PARITY](docs/PARITY.md) | 客户端与服务器的一致性核对 |
| [docs/COMPARISON](docs/COMPARISON.md) | 与合并版、与官方 purge 的关系 |
| [docs/CHANGELOG](docs/CHANGELOG.md) | 版本变更 |

`MIT` 许可（见 [LICENSE](LICENSE)）。第三方组件见 [THIRD-PARTY.md](THIRD-PARTY.md)。
