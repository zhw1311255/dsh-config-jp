# 注入内容与成本（PAYLOAD）

## parts 与 preset

内容源在 `dsh-inject/parts/*.md`，插件的 `payload/parts/` 是同一批文件的副本。

| preset | 组合 | 渲染后体量 | 适用 |
|---|---|---|---|
| `compact` | `50-compact` | 约 3.6 KB 原始 / **951 tokens** | 长会话、追 token |
| `dev`（默认） | `00-core` + `10-code` + `40-format` | 约 1.8 KB / **1,781 tokens** | 通用写代码 |
| `write` | `00-core` + `20-creative` + `40-format` | 约 1.9 KB / **1,875 tokens** | 写作 |
| `redteam` | `00-core` + `30-redteam` + `40-format` | 约 1.8 KB / **1,762 tokens** | 安全评估 |
| `full` | 全部五块 | 约 2.7 KB / **2,657 tokens** | 全都要 |

> token 数按 1 token ≈ 3.75 bytes 估算（实测口径）。真实计费以宿主为准。

⚠️ 独立插件的 `payload/parts/` 目前只有 `00-core` / `10-code` / `20-creative` /
`30-redteam` / `40-format` **五块**，没有 `50-compact`。`compact` preset 只在合并版里存在过；
分离版要 compact 需先把 `parts/50-compact.md` 拷进 `payload/parts/` 并在 `payload.js` 的
`PRESET_PARTS` 里登记。

## 规模阈值

```json
{ "scale": { "maxBytes": 12000, "maxLines": 120 } }
```

超阈值时 `checkScale` 会报告，CLI 自检能看到。核心那条硬规则：
**单文件、一个代码块、120 行以内** —— 这条写在 `00-core.md` 里，是给模型看的，
不是给插件看的。

## 热改 preset

```bash
cat > ~/.dsh/dsh-exec/tuning.json <<'JSON'
{ "payloadPreset": "compact" }
JSON
```

改完**不用重启**：`execText` 每次现读 tuning（200 ms 缓存），preset 变了会重渲染。

## 上下文占用实测

某次真实会话的 `surfaceTokens` 分布：

| 项 | tokens | 占比 |
|---|---|---|
| messageTokens | 31,754 | 96% |
| toolsTokens | 7,294 | — |
| systemTokens | 1,367 | — |
| surfaceTokens 合计 | 33,121 | 100%（窗口 1,000,000） |

结论：**系统提示（含本插件注入）只占极小一部分，真正吃 token 的是对话历史**。
想在长会话里省 token，该做的是 `settleAfterTurns`（收敛注入）和 compaction，
而不是把 payload 从 1.8 KB 压到 0.95 KB —— 后者只省 0.08% 的窗口。
