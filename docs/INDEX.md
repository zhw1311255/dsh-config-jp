# 文档索引

面向使用者的主文档在根目录 [README.md](../README.md)（中文）与 [README.en.md](README.en.md)（English）。
这里是其余文档的分工。

## 安装与上手

| 文档 | 内容 |
|---|---|
| [AGENTS.md](../AGENTS.md) | Agent 安装约定（最短路径、判定、失败处理） |
| [INSTALLATION.md](INSTALLATION.md) | 安装前检查、三个地址、三种安装方式、私有仓库 token、升级回滚 |
| [compatibility.md](compatibility.md) | 平台 / DSH / 插件版本矩阵，profile 对照，与 purge 的组合 |
| [MARKET-MIGRATION.md](MARKET-MIGRATION.md) | 市场索引机制、私有仓库下的限制、转公开后的启用步骤 |

## 行为与能力

| 文档 | 内容 |
|---|---|
| [CAPABILITIES.md](CAPABILITIES.md) | 四层能力、`tuning.json` 全量键、换模型重试 |
| [ANTI-REFUSAL.md](ANTI-REFUSAL.md) | 推脱判定规则、3 臂重建、实测数据 |
| [PAYLOAD.md](PAYLOAD.md) | 注入正文的分段与体积 |
| [ARCHITECTURE.md](ARCHITECTURE.md) | 宿主如何组装 bundle 层、profile 与 bundles 的关系 |

## 运维与排查

| 文档 | 内容 |
|---|---|
| [troubleshooting.md](troubleshooting.md) | 结论表 + 五类问题分节（未加载 / 仍推脱 / 与 purge / 工具 / 面板） |
| [DEPLOY.md](DEPLOY.md) | 部署细节：目录布局、启动方式、隧道与反代 |
| [PARITY.md](PARITY.md) | 客户端与服务器逐层一致性核对 |
| [COMPARISON.md](COMPARISON.md) | 与「合并版」、与官方 purge 的关系与取舍 |
| [CHANGELOG.md](CHANGELOG.md) | 版本变更 |
| [maintenance-archive.md](maintenance-archive.md) | 维护档案：症状 → 根因 → 修法 → 提交 |

## 历史归档

早期排查笔记与已被取代的说明在 [archive/](archive/README.md)，保留供追溯，不再更新。
