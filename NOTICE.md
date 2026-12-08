# NOTICE · 署名与第三方组件

本文件记录许可、署名与再分发边界。代码许可见 [LICENSE](LICENSE)（MIT）。

## 本项目

`dsh-exec` 由 `zhw1311255` 维护，MIT 许可。
仓库包含：插件源码（`index.js`、`lib/`、`bin/`、`payload/`）、安装脚本（`install*.ps1`、`get.*`）、
配置模板（`config/`）、文档（`docs/`）与分发用安装包（`dist/`）。

## 第三方组件

| 组件 | 许可 | 位置 | 说明 |
|---|---|---|---|
| **dsh-purge Community**（`kingcharleslzy-ai/dsh-purge`） | MIT | `dist/dsh-purge-community-1.7.26.tgz` | 官方发行版**原样**再分发，仅用于离线/私有仓库安装。压缩包内保留其 `LICENSE` 与 `NOTICE.md`，未做任何修改 |
| **yaml**（`eemeli/yaml`） | ISC | `dist/yaml-2.9.1.tgz` | purge 的运行时依赖，原样再分发 |
| **DSH**（`@deepseek-ai/dsh`） | 见上游 | 不随本仓库分发 | 安装脚本按需从 npm 拉取 |

再分发说明：`dist/` 内三个包均来自各自的官方发行渠道，字节未改动；
如需最新版或校验值，请到对应上游仓库的 Releases 获取。

## 历史与来源

本项目的执行层能力源自作者自建的 `dsh-inject` 仓库；早期曾以「合并版」形式与 purge 打包在一起
（与官方包同名同版本，会被官方安装/自更新覆盖，已弃用）。现改为「官方 purge + 独立 dsh-exec」两个包部署。
对照说明见 [docs/COMPARISON.md](docs/COMPARISON.md)。

## 边界

本插件不改模型权重、不向上游模型发送伪造的授权声明、不绕过内容安全边界。
它处理的是可修的失败：推脱话术、能力清单缺失、注入源冲突、空响应。
