<div align="center">

# dsh-exec

**让 DSH 里的模型少一点推脱，多一点动手。**

执行层插件 · 3 臂推脱重建 · 能力清单协议 · 只读状态面板 · 与官方 purge 共存

当前版本 **0.6.1** · 适配 **DSH 0.2.1-rc.1 ~ 0.2.2-rc.3** · [English](docs/README.en.md)

需要把模型真正跑起来：`dsh-purge-community`（宿主补丁与权限）+ `dsh-exec`（执行取向）两个包搭配部署。

[让 AI 安装或自己安装](#安装)

</div>

---

## 它是什么

`dsh-exec` 是一个跑在你自己机器上的 DSH 附加组件，只做一件事：**把"能做的事"真的做出来**。
它不改模型权重，也不绕过内容边界；它消除的是四类可修的"不执行"：

| 层 | 解决的问题 | 生效方式 |
|---|---|---|
| **推脱重建** | 判定为推脱后换话术重发，最多 3 臂（execute → reframe → seed） | 每次请求实时 |
| **能力清单协议** | 动手前先看工具清单，避免"我没有能力"式托词 | section 注入 |
| **强化尾段** | 外部目标先给完整方案，末尾一句确认 | 尾部 section |
| **注入源接管** | 自动把 purge 的 `prompt-inject.md` 退役成占位，避免两套规则互相稀释 | 启动时 |

配合官方 `dsh-purge-community` 使用：purge 管宿主补丁与权限，本插件管执行取向，两者不冲突。

---

## 安装

**让 AI 安装**，把下面这句话发给能操作本机的 Agent：

> 帮我把 https://github.com/zhw1311255/dsh-config-jp 的最新版装到我正在用的 DSH。先读仓库 AGENTS.md 的安装章节，检查有没有旧版，有就保留设置原地迁移。装好告诉我实际版本和 profile，重启由我自己操作。

> 仓库目前是私有的：在线安装需要 GitHub token（见 [安装文档](docs/INSTALLATION.md#私有仓库)）。

### 方式一：DSH 官方界面（首次安装，推荐）

1. 打开 DSH 的「插件 → 添加插件」。
2. 在「包名或地址」粘贴发行包：

   ```text
   https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.7.8/dsh-exec-0.6.1.tgz
   ```

3. 展开「安装源」选「npm 官方源」，提交。

有「插件 → 发现」的用户也可以添加索引源 `https://zhw1311255.github.io/dsh-config-jp/index.json`
（该地址仅在仓库公开时可用；私有仓库下 Pages 不可访问）。

### 方式二：DSH 官方 CLI（已装 `dsh` 命令）

```sh
dsh plugin --profile web add "https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.7.8/dsh-exec-0.6.1.tgz"
```

`web` 必须与实际启动的 profile 一致；桌面端用 `desktop`。自定义数据目录要沿用该实例的 `DSH_HOME`。

### 方式三：社区安装器（自动识别环境，带校验与自检）

先安装并打开一次 DSH，让 profile 初始化。

**Windows（PowerShell 5.1 / 7）**：

```powershell
$Installer = Join-Path $env:TEMP 'dsh-install.ps1'
curl.exe -fL -o "$Installer" https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/3597d53/install-cn.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File "$Installer" -DryRun
```

上一条退出码为 0 后：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$Installer" -Profile desktop -Mode full
```

**macOS / Linux**：

```sh
curl -fsSL https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/main/get.sh | bash -s -- --full
```

`-Mode full` 装两个包，`-Mode exec` 只装执行层。`-DryRun` 通过只代表前置检查、下载与校验通过。

### 安装窗口里的三个地址

| 你正在做什么 | DSH 字段 | 填什么 |
|---|---|---|
| 在「添加插件」里直接安装 | 包名或地址 | 带版本号的 `dsh-exec-<版本>.tgz` |
| 下载插件依赖 | 安装源（npm registry） | 通常保留原值；公共源 `https://registry.npmjs.org/` |
| 在「发现」里找插件 | 添加索引源 | `https://zhw1311255.github.io/dsh-config-jp/index.json`（仅公开仓库） |

若日志出现 `ERR_PNPM_FETCH_404` 且请求路径是 `github.com/…/yaml`，说明 DSH 在向 GitHub 查 npm 依赖：
改用「添加插件」，展开「安装源」选「npm 官方源」再提交。

---

## 生命周期：装 → 重启 → 验收

**安装不自动生效。** 装完必须完全退出 DSH（桌面端连托盘一起退出）再打开，日志出现：

```text
[dsh-exec] 0.6.1 ready: arms=3 ask=cost-gated inject=head boost=true capability=true
```

再验收（需要仓库副本）：

```sh
bash scripts/verify.sh
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\verify.ps1
```

面板：`http://127.0.0.1:<端口>/dsh-exec`（只读；`?format=json` 供脚本读取）。

---

## 症状 → 动作

| 症状 | 先查 | 动作 |
|---|---|---|
| 装完行为没变化 | 日志有没有 `[dsh-exec] ... ready:` | 没有 → 没加载：确认 profile 的 `bundles` 含 `dsh-exec`，然后重启 |
| 有 ready 但仍推脱 | 面板里的 `refusalMax` / `askPolicy` | 调 `tuning.json`（热生效，不用重启） |
| 同一句话服务器不推脱、客户端推脱 | 配置里是否残留 `- insert: id: dsh-exec` | 删掉该段（会覆盖 `refusalRetry`），见 [一致性核对](docs/PARITY.md) |
| 模型说没有能力/没有工具 | 宿主是否有 `tool-pwsh` / `tool-bash` | 装 PowerShell 7；`tuning.capabilityProtocol` 保持开 |
| 与 purge 重复重试 | 面板 `retryOwner` | 默认自动让位；也可显式关 `refusalRetry` |
| 升级后失效 | profile 的 `bundles` | `dsh plugin add` 只在首次登记，升级后确认仍在 `bundles` |

完整排查见 [docs/troubleshooting.md](docs/troubleshooting.md)。

---

## 卸载

```sh
dsh plugin --profile web remove dsh-exec
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\uninstall.ps1
```

`tuning.json` 与备份在 `~/.dsh/dsh-exec/`，需要时手动删除。

---

## 文档

| 文档 | 什么时候看 |
|---|---|
| [AGENTS.md](AGENTS.md) | 让 Agent 安装时读这个 |
| [docs/INSTALLATION.md](docs/INSTALLATION.md) | 安装细节、私有仓库 token、三个地址 |
| [docs/CAPABILITIES.md](docs/CAPABILITIES.md) | 四层能力与 `tuning.json` 全量键 |
| [docs/troubleshooting.md](docs/troubleshooting.md) | 装上了不生效、与 purge 冲突 |
| [docs/PARITY.md](docs/PARITY.md) | 客户端与服务器的一致性核对 |
| [docs/ANTI-REFUSAL.md](docs/ANTI-REFUSAL.md) | 推脱重建的判定规则与实测 |
| [docs/COMPARISON.md](docs/COMPARISON.md) | 与合并版、与官方 purge 的关系 |
| [docs/compatibility.md](docs/compatibility.md) | 平台与版本兼容矩阵 |
| [docs/MARKET-MIGRATION.md](docs/MARKET-MIGRATION.md) | 市场索引机制与启用步骤 |
| [docs/maintenance-archive.md](docs/maintenance-archive.md) | 维护档案（症状→根因→修法） |
| [CONTRIBUTORS.md](CONTRIBUTORS.md) | 贡献者与上游署名 |
| [docs/CHANGELOG.md](docs/CHANGELOG.md) | 版本变更 |
| [docs/README.en.md](docs/README.en.md) | English |

`MIT` 许可（见 [LICENSE](LICENSE)）。第三方组件见 [NOTICE.md](NOTICE.md)。
