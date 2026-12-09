# 一致性核对：Windows 客户端 vs 香港服务器

> 基线数据来自本会话在香港服务器（Linux，`web` profile）上的实测。
> 客户端一侧为按本仓库安装器安装后的期望状态。
> **最后核对：2026-12-07。当时香港服务器 `8.217.202.123` 的 22/3080/443 全部超时，未做现网复测。**

## 逐项对照

| 层 | 香港服务器 | 客户端（安装后） | 谁保证 |
|---|---|---|---|
| `dsh-exec` | 0.6.0（后将升 0.7.2） | 0.7.2 | 安装器 |
| `dsh-purge-community` | 1.7.26 | 1.7.26 | 安装器 |
| `bundles` | base, web-app, purge, dsh-exec | 同 | 安装器 |
| `dsh-exec` 的 `insert` 段 | **无**（`merge-config --no-insert` 删除） | **无**（`>= 9d9e3a2` 安装器删除） | 安装器 |
| `sandbox-policy` | `mode: danger-full-access` | 同（模板） | 安装器 |
| `approval` | `policy: never` | 同（模板） | 安装器 |
| `tool-bash` / `tool-pwsh` / `tool-jobs` | `disabled: false` | 同（模板） | 安装器 |
| `tuning.askPolicy` | `off` | `off` | 安装器 |
| `tuning.refusalRetry` / `refusalMax` | `true` / `3` | 同 | 安装器 |
| `tuning.refusalSeed` / `refusalDecompose` | `true` / `true` | 同 | 安装器 |
| `tuning.capabilityProtocol` / `emptyResponseGuard` | `true` / `true` | 同 | 安装器 |
| `tuning.injectPosition` | `head` | `head` | 安装器 |
| `tuning.fallbackModel` / `fallbackMax` | `cn:auto` / `1` | **不写** | 人工（模型 id 因机器而异） |
| 宿主补丁 | 56/74 applied，0 pending | **未应用** | 人工：Purge 面板点「应用」 |
| `prompt-inject.md` | 48 B（被 dsh-exec 退役） | 同（首次加载时退役） | 运行时 |
| `pwsh` | 7.7.0 | 自动尝试（winget → choco → MSI） | 安装器（best-effort） |
| `bash` | 有 | 通常没有 | 人工（可选，Git for Windows） |

## 三条最容易漏、且直接影响"会不会推脱"

1. **`dsh-exec` 的 `insert` 段必须删掉**
   模板里自带一段，写着 `refusalRetry: false` / `askPolicy: cost-gated` / `refusalMax: 1`。
   插件已经通过 `bundles` 的 bundle 层加载，再留一个 `insert` 会覆盖 tuning，
   表现就是「同一句话：服务器不推脱，这台推脱」。
   `>= 9d9e3a2` 的安装器会自动删除，并对已装的机器做幂等清理。

2. **宿主补丁必须在 Purge 面板点一次「应用」**
   这是 `56/74` 与 `0/74` 的差别。宿主自己的"要求确认""先声明边界"那些话术
   由补丁拆掉；不应用就没有这层。点完要**退出重开**才加载。

3. **`fallbackModel` 要按本机模型填**
   服务器填的是 `cn:auto`。客户端要填该机器 provider 里真实存在的模型 id，
   否则单模型硬拒时无处可退（3 臂重建也救不回来）。

## 客户端自检（复制即用）

```powershell
$p = "$env:USERPROFILE\.dsh\profiles\desktop"

# 1) 两个包是否在 bundles 里
(Get-Content -Raw "$p\package.json" | ConvertFrom-Json).dsh.profile.bundles

# 2) 运行时开关
Get-Content "$env:USERPROFILE\.dsh\dsh-exec\tuning.json"

# 3) 配置里是否还有多余的 insert / 关键条目是否在
Select-String "$p\cordis.patch.yml" -Pattern 'insert:|refusalRetry|sandbox-policy|approval'

# 4) 工具层
Get-Command pwsh, bash -ErrorAction SilentlyContinue | Select-Object Name, Source
```

期望：

- `bundles` 含 `dsh-purge-community` 与 `dsh-exec`
- `tuning` 与上表一致（`askPolicy: off`、`refusalMax: 3`、`refusalSeed: true`）
- `cordis.patch.yml` 里**没有** `insert:`、**没有** `refusalRetry`，但**有** `sandbox-policy` 与 `approval`
- `pwsh` 有路径（没有就装：`winget install --id Microsoft.PowerShell -e`）

## 生效

改完配置或 tuning 后：**完全退出 DSH（桌面端连托盘一起退出）再打开**。
日志出现下面这行才算加载成功：

```
[dsh-exec] 0.7.2 ready: arms=3 ask=off inject=head boost=true capability=true
```

`tuning.json` 是热读的，改它不需要重启；`cordis.patch.yml` 和宿主补丁必须重启。
