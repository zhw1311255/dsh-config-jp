# 三方对比（COMPARISON）

三种形态：**上游 dsh-purge**、**本仓库分离版**、**已弃用的合并版**。

## 定位

| | 上游 `kingcharleslzy-ai/dsh-purge` | 本仓库（分离版） | 合并版（已弃用） |
|---|---|---|---|
| 是什么 | 完整社区发行版 | 官方 purge + 我写的 `dsh-exec` | purge 外壳里塞进 dsh-exec |
| 谁维护 | 上游 + 社区 | 官方 purge 归上游，`dsh-exec` 归本仓库 | 本仓库（已停维护） |
| 规模 | 8.6 MB · 95 个 lib · 124 个测试文件 · 40+ 文档 | 15 脚本 + 9 模块 · 147 个测试 · 9 篇文档 | 从上游 fork 改 4 个文件 |
| 状态 | 活 | 活 | **弃用** |

## 能力对照

| 能力 | 上游 | 分离版 | 合并版 |
|---|---|---|---|
| 宿主补丁（74 条） | ✅ 主体 | ✅ 用上游的 `selfcheck --apply` | ✅ 同上游 |
| 面板 / 红队台 / 技能 | ✅ 原生 | ✅ 直接用上游的（同一个包） | ✅ 同上游 |
| 自更新 | ✅ registry/integrity/mirror/socks | ⚠️ 只做 `update-check`（检查+校验下载，不静默替换） | ❌ |
| 注入内容 | 25 KB 破甲正文 | 自有 payload（dev 1.8 KB / compact 0.95 KB） | 25 KB + 6.7 KB **双份** |
| 注入文件 | 写 `prompt-inject.md` | **不写**，纯内存 section | 退役成 48 B |
| 能力协议 | ✅ `capability-protocol` | ✅ 0.3.0 自实现（300 B） | ❌ |
| 收敛策略 | ✅ settle/apply-gate/steering | ⚠️ 简版两开关（firstTurnOnly / settleAfterTurns） | ❌ |
| 注入位置 A/B | ✅ head/tail/both | ✅ head/tail/both | ❌ 固定 |
| 推脱重建 | ✅ 固定 3 臂 | ✅ 可配 1–3 臂，默认全开 | ⚠️ 默认 0（只 1 臂） |
| 拒绝率度量 | ✅ `refusal-report.mjs` | ✅ 已移植（多帧 zstd + 反误判） | ❌ |
| 预设 / 市场 | ✅ presets / skills / market | ❌ 不做（见下） | ❌ |
| 包身份 | `dsh-purge-community` | `dsh-exec`（**独立包名**） | 与上游**同名同版本** |

## 为什么合并版会「像没装插件」

按证据强度：

1. **身份冲突**（最强）。包名和版本与官方完全相同，`dsh.install.tarball` 还继承了官方
   release URL —— 任何官方安装/自更新都会把它换回官方版。实测：某台机器
   `node_modules/dsh-purge-community` 里 `payload/parts` **0 块**、无 `exec-payload.js`。
2. **双份注入**。官方 25 KB + 本插件 6.7 KB = 31.8 KB 同时在上下文里。
   上游自己的文档记录：模型会**识别并反驳**「unrestricted sandbox」这类框架，
   文字越多越容易被判定为「包装」。
3. **出厂只 1 臂**。`refusalRetries: 0`。
4. **不是代码没接线**（已排除）。合并包 `index.js` 比官方多 60 行，
   `exec-payload.js` / `boost.js` / `refusal-retry.js` 都在包里、payload 6 块齐全。

## 为什么不做原生面板 / 市场

| 不做 | 理由 |
|---|---|
| 原生面板（699 KB `client.js`） | 面板本来就是 dsh-purge 提供的，分离版装的就是它。再写一份等于同一界面两个实现，改一处还要同步另一处——纯负债。 |
| `market/` 插件市场 | 依赖上游的 registry 与签名体系；本插件是单包，没有可上架的东西。 |
| `presets/` agent 预设 | 预设文件绑定 purge 的 agent 结构（15 KB，含宿主专属条目）。分离版在任何预设下都能工作；硬抄一份错误结构会**破坏**建卡。 |
| `skills/` | 技能要走宿主的 skill 服务；`dsh-exec` 刻意不在 `inject` 里声明服务（声明了但缺失 → pending → 启动失败）。 |

## 什么时候用哪个

| 你的情况 | 选 |
|---|---|
| 要一个包发给别人、装完就有全部功能 | 上游 dsh-purge 原版 |
| 要能独立升级 purge、能改注入内容、要量化拒绝率 | **本仓库分离版** |
| 已经装了合并版 | 卸掉，换分离版（理由见上） |
