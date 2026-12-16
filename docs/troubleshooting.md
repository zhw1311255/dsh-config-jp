# 故障排查

先看结论表；表里没解决的再看下文分节。安装方法见 [INSTALLATION](INSTALLATION.md)。

## 结论表

| 症状 | 先跑 | 判读 | 动作 |
|---|---|---|---|
| 装完行为没变化 | 看日志有没有 `[dsh-exec] ... ready:` | 没有 → 没加载 | 检查 profile 的 `bundles` 是否含 `dsh-exec`，然后**完全重启** DSH |
| 有 ready 但仍推脱 | 面板 `?format=json` | `askPolicy` / `refusalMax` 是否符合预期 | 改 `tuning.json`（热生效） |
| 服务器不推脱、客户端推脱 | `Select-String cordis.patch.yml -Pattern 'insert:'` | 有 `- insert: id: dsh-exec` | 删掉该段（它把 `refusalRetry` 覆盖成 false），见 [PARITY](PARITY.md) |
| 模型说"我没有能力/没有工具" | `Get-Command pwsh, bash` | 都没有 | 装 PowerShell 7（`winget install --id Microsoft.PowerShell -e`），重启 DSH |
| 与 purge 重复重试同一请求 | 面板 `retryOwner` | `purge` 或 `self` | 默认自动让位；要强制本插件负责就设 `retryOwner: self` |
| 升级后失效 | `bundles` | 缺 `dsh-exec` | 重新 `dsh plugin add`，或手工补进 `bundles` |
| 面板 404 | `curl 127.0.0.1:<端口>/dsh-exec` | 404 | 插件没加载（同上）；面板只注册在 `webServer` 可用时 |
| 空响应 / 只有思考 | 日志有无 `emptyResponseGuard` | 关着 | 开 `emptyResponseGuard` |

## 1. 装上了但没加载

最典型：`dependencies` 里有、`bundles` 里没有。`dsh plugin add` **只在首次安装登记**，
升级或手工复制文件后不会自动补。

```sh
python3 -c "import json;print(json.load(open('$HOME/.dsh/profiles/web/package.json'))['dsh']['profile']['bundles'])"
```

```powershell
(Get-Content -Raw "$env:USERPROFILE\.dsh\profiles\desktop\package.json" | ConvertFrom-Json).dsh.profile.bundles
```

期望包含 `dsh-exec`。缺了就：

```sh
node scripts/merge-package.mjs --target ~/.dsh/profiles/web/package.json
```

## 2. 有 ready 仍推脱

按顺序查三件事：

1. `tuning.json` 的 `refusalRetry` 是否被关、`refusalMax` 是否为 0
2. 配置里是否残留 `- insert: id: dsh-exec`（模板自带，会把上述值覆盖成 `false` / `1`）
3. 是否真的发生了"推脱"——审计行里 `name: "retry"` 才算命中；没有审计行说明没判到推脱

审计（verbose 开启时）：

```text
[dsh-exec:audit] {"name":"retry","attempt":1,"kind":"execute","matched":"hedge",...}
```

## 3. 与 purge 的关系

同一请求**不应该**重试两轮。本插件启动时读 purge 的开关：

- purge 开了 `refusalRetry` → 本插件让位（日志会打印 `推脱重建让位给 purge`）
- purge 没开 → 本插件负责
- 想强制：`tuning.json` 里 `retryOwner: "self"`

另外：purge 每次启动会重写 `~/.dsh/prompt-inject.md`（约 25 KB）；本插件会把它退役成
48 B 占位并备份，避免两套规则同时注入。

## 4. 工具不可用

`capabilityProtocol` 会先读工具清单；清单为空时模型倾向说"做不到"。检查：

- 宿主是否有 `tool-pwsh`（需要 `pwsh` 可执行文件）或 `tool-bash`（需要 `bash`）
- `cordis.patch.yml` 里这些条目的 `disabled` 是否为 `false`
- Windows 桌面端默认没有 `pwsh` 也没有 `bash`，装完 PowerShell 7 才算真正能执行命令

## 5. 面板

- 路径：`http://127.0.0.1:<端口>/dsh-exec`
- `?format=json` 给脚本读；只读，POST 返回 405
- 绑定 `127.0.0.1` 时才默认允许任意来源；公网访问请设 `panelAccess: "loopback"`

## 6. DSH 0.3.0 升级后

| 现象 | 处理 |
|---|---|
| Purge 状态页「缺少运行时目录（D:\dsh\resources\runtime\primary-runtime）」 | 点「修复运行时」；它用官方 0.3.0-rc.2 安装包校验签名后解出 runtime |
| 更新弹窗「官方安装器交接助手提前退出 (1)」 | PowerShell 执行策略拦了 purge 的 `official-installer.ps1`：`Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` 后重试 |
| 点「应用」后补丁没生效 | 换包处于 `waiting_for_quit`，必须完全退出 DSH（含托盘）再启动 |
| 补丁列表里「本端不适用」 | 不计失败：未装第三方插件（`dsh-liangshen` / `dsh-hooks-*`）或 0.2.x 旧兼容补丁（0.3.0 已换代） |
| 安装器跑完反代模型没了 | 旧版安装器会用模板整份覆盖 `cordis.patch.yml`；现已改为只补缺不覆盖。从 `cordis.patch.yml.bak-cn-*` 恢复 |

## 7. 收集证据

出问题时把这四项贴给维护者：

1. `dsh-exec` 版本：`(Get-Content -Raw ...node_modules\dsh-exec\package.json | ConvertFrom-Json).version`
2. `bundles` 内容
3. 日志里 `[dsh-exec]` 开头的所有行
4. 面板 `?format=json` 的 `effective` 段

更长的历史记录见 [归档笔记](archive/troubleshoot-notes.md)（早期排查笔记，按时间累积）。
