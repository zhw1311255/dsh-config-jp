# 贡献者与署名

## 维护

- `zhw1311255` — 本仓库（`dsh-config-jp`、`dsh-inject`、`dsh-exec`）的维护者

## 上游与致谢

| 项目 | 作者 / 维护 | 与本项目的关系 |
|---|---|---|
| **dsh-purge**（社区版 `kingcharleslzy-ai/dsh-purge`） | 小杨 / YuJunZhiXue 为历史上游署名；社区版由 kingcharleslzy-ai 维护 | 分离版中作为独立依赖部署；`dist/` 内为其官方发行的原样副本 |
| **dsh-purge**（原始项目） | YuJunZhiXue | 宿主补丁与注入的设计来源之一 |
| **yaml**（eemeli/yaml） | Eemeli Aro 及贡献者 | purge 的运行时依赖，`dist/` 内原样再分发 |
| **DSH**（`@deepseek-ai/dsh`） | DeepSeek | 宿主；不随本仓库分发 |

## 如何贡献

1. 先读 [AGENTS.md](AGENTS.md)（安装约定）与 [docs/troubleshooting.md](docs/troubleshooting.md)
2. 改动插件本体请提 PR 到 `dsh-inject`；改动部署脚本/文档请提 PR 到 `dsh-config-jp`
3. 涉及 `tuning.json` 默认值的改动，请同步更新 [docs/CAPABILITIES.md](docs/CAPABILITIES.md) 与 [docs/PARITY.md](docs/PARITY.md)

## 许可

MIT，见 [LICENSE](LICENSE)。第三方组件的许可见 [NOTICE.md](NOTICE.md)。
