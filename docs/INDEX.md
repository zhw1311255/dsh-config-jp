# 文档导航（INDEX）

| 文档 | 什么时候看 |
|---|---|
| [README](../README.md) | 第一次部署、要命令、要验收步骤 |
| 一行安装（`get.sh` / `get.ps1`） | 分享给别人时只需一条命令，见 README「一行安装」 |
| [ARCHITECTURE](ARCHITECTURE.md) | 想知道「为什么改了不生效」「段落在哪一层」 |
| [CAPABILITIES](CAPABILITIES.md) | 模型说「我没有能力」、想在长会话省 token |
| [ANTI-REFUSAL](ANTI-REFUSAL.md) | 模型推脱、想知道三臂原理与度量方法 |
| [PAYLOAD](PAYLOAD.md) | 想换 preset、关心 token 成本 |
| [DEPLOY](DEPLOY.md) | Linux/Windows/隧道/trustedHosts 的完整步骤 |
| [STANDALONE](STANDALONE.md) | 只装 dsh-exec，或已有 purge 加装执行层 |
| [AI-INSTALL](AI-INSTALL.md) | 要把部署交给 AI（复制提示词即可） |
| [TROUBLESHOOT](TROUBLESHOOT.md) | 起不来、401、403、entry 消失、SHA 不匹配 |
| [COMPARISON](COMPARISON.md) | 纠结用上游原版、分离版还是合并版 |
| [CHANGELOG](CHANGELOG.md) | 升级前看改了什么 |

## 快速定位

- **「装了但没效果」** → [COMPARISON](COMPARISON.md) 的「为什么合并版会像没装插件」＋
  [TROUBLESHOOT](TROUBLESHOOT.md) 的「bundle 层 / 双插入」
- **「模型还推脱」** → [ANTI-REFUSAL](ANTI-REFUSAL.md)，先跑 `refusal-report.mjs` 拿数字
- **「手机打不开 / 403」** → [TROUBLESHOOT](TROUBLESHOOT.md) 的「访问与 token」
- **「想省 token」** → [CAPABILITIES](CAPABILITIES.md) 的收敛策略 + [PAYLOAD](PAYLOAD.md) 的成本表
