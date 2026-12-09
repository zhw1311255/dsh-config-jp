# 兼容性

## 平台

| 平台 | 状态 | 说明 |
|---|---|---|
| Windows 10/11（PowerShell 5.1 / 7） | 支持 | 社区安装器只需 PowerShell + 系统 `tar`；`pwsh` 缺失时尝试自动安装 |
| macOS（Intel / Apple Silicon） | 支持 | 只依赖系统自带 curl / tar / shasum；`lsof` 用于端口检测 |
| Linux（x86_64 / arm64） | 支持 | 全功能；`install.sh` 自动补 pnpm / DSH / PowerShell / Pillow |

## DSH 与插件版本

| dsh-exec | DSH 范围 | 说明 |
|---|---|---|
| `0.7.0` | `>=0.2.1-rc.1 <0.3.0` | 当前版本；补 `dsh.install`，支持界面安装 |
| `0.6.0` | 同上 | 与 0.6.1 代码相同，仅缺 `dsh.install` 元数据 |
| `0.5.x` | 同上 | 引入自动接管 purge 注入文件 |
| `0.4.x` | 同上 | 引入 capability 协议、面板、换模型重试前置版本 |

## profile

| profile | 典型场景 | 默认值 |
|---|---|---|
| `desktop` | DSH 桌面端（Electron） | Windows 默认 |
| `web` | CLI / Web 部署 | Linux、macOS 默认 |
| `headless` | 无界面批处理 | 需显式指定 |

自定义数据目录必须沿用该实例的 `DSH_HOME`；安装器不会自动切换实例。

## 与官方 purge

| 组合 | 状态 | 说明 |
|---|---|---|
| `dsh-purge-community` + `dsh-exec` | **推荐** | 分离版：purge 管宿主补丁与权限，dsh-exec 管执行取向 |
| 仅 `dsh-exec` | 支持 | 执行层可用；宿主补丁与权限层缺失 |
| 仅 `dsh-purge-community` | 支持 | 与本插件无关，互不依赖 |
| 旧的「合并版」 | **已弃用** | 与官方包同名同版本，会被官方安装/自更新覆盖 |

## 已知边界

- 模型层的硬拒（内容策略）不由本插件处理；`fallbackModel` 只能换一个模型再试。
- 桌面端默认没有 `bash`；`tool-bash` 需要 Git for Windows。
- 私有仓库下 GitHub Pages 不可用，因此「发现 → 添加索引源」路径失效。
