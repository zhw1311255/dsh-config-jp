# 历史归档

这里的文件**不再更新**，只为追溯保留。当前有效内容请看：

- 安装：[../INSTALLATION.md](../INSTALLATION.md)
- 排查：[../troubleshooting.md](../troubleshooting.md)
- Agent 安装约定：[../../AGENTS.md](../../AGENTS.md)

## 为什么归档

| 文件 | 原用途 | 被谁取代 |
|---|---|---|
| `troubleshoot-notes.md` | 按时间累积的排查记录（长、含一次性案例） | `docs/troubleshooting.md`（结论表 + 分节） |
| `standalone.md` | 只装执行层的独立部署说明 | `docs/INSTALLATION.md` 的 `-Mode exec` 与三种安装方式 |
| `ai-install.md` | 早期给 Agent 的长提示词 | `AGENTS.md`（两条命令 + 判定 + 重试规则） |

保留原因：这些文件里记录了当时的错误现象与判断过程（例如 `ConvertFrom-Json` 在
Windows PowerShell 5.1 上的失败、raw CDN 缓存导致拿到旧脚本），对回溯问题仍有价值。
