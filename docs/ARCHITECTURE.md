# 架构（ARCHITECTURE）

## 包与层的关系

```
profile/package.json
  dsh.profile.bundles = [
    "@deepseek-ai/dsh-base",      ← 宿主基础 layer
    "@deepseek-ai/dsh-web-app",   ← web 面 layer
    "dsh-purge-community",        ← 官方 purge（自带 dsh.bundle.patch）
    "dsh-exec",                   ← 本插件（0.3.0 起自带 dsh.bundle.patch）
  ]
```

每个 bundle 可以在包内带一份 `cordis.patch.yml`，宿主动 apply 时按 **bundles 顺序**叠加。
所以「装了什么」＝「bundles 里有什么」，不是「node_modules 里有什么」。

**这意味着**：包被装进 node_modules 但没进 bundles，就等于没装。0.2.x 之前
`dsh-exec` 没有 `dsh.bundle`，必须靠 profile patch 里的 `- insert:` 才能挂上——
这就是早期安装要动配置的原因。

## 三层职责

| 层 | 实现 | 触发点 | 失败会怎样 |
|---|---|---|---|
| 注入层 | `lib/sections.js` + `lib/payload.js` | 宿主组装 system prompt | 该段为空，其余照常 |
| 空响应层 | `index.js` 的 `llm/stream` 钩子 → `EMPTY_RESPONSE` | 只有 reasoning 的 `stop` | 放行，交给宿主重试 |
| 推脱层 | `lib/nudge.js` + `lib/stream-retry.js` | 正文命中拒绝/推脱 | 放行原文 |

三层各自独立 try/catch：任一层抛错不影响另外两层，更不影响启动。

## 段落与 order

宿主按 order 从小到大渲染。已知带的边界：

| order | 段 |
|---|---|
| -100000 | `GLOBAL_PROMPT_ORDER`（persona 之前） |
| 0 | persona-prefix |
| 1000–3000 | tools |
| 9000 | DELIVERABLE |
| 9900 | STRUCTURED_OUTPUT |
| 10000 | HARNESS_SOURCE |
| 10100 | WEB_SURFACE |
| 10150 | `TAIL_ORDER`（主段尾部位） |
| **10151** | `dsh-exec-capability`（0.3.0） |
| **10152** | `dsh-exec-boost` |
| 10200 | persona-suffix |

**为什么 boost 不在 -50000**：head 带（负 order）在长上下文里会被截断，
注入体量再大也白费。0.3.0 移到尾带（`WEB_SURFACE` 之后、persona-suffix 之前）。

## 与 purge 的分工

| | purge | dsh-exec |
|---|---|---|
| 管什么 | 能不能动（宿主补丁、沙箱、审批、面板） | 动不动手（注入内容、话术、重试） |
| 注入文件 | 写 `~/.dsh/prompt-inject.md` | **不写任何文件**（纯内存 `systemPrompt.section`） |
| 配置面 | `~/.dsh/dsh-purge/tuning.json` | `~/.dsh/dsh-exec/tuning.json` |
| 冲突处理 | — | 启动即把 `prompt-inject.md` 退役成 48 B 占位（`lib/retire.js`），避免双份注入 |

## 数据流（一次请求）

```
用户消息
  → 宿主组装 system prompt
      → dsh-exec-capability（10151）→ 工具清单协议
      → dsh-exec-boost（10152）→ 尾部三条硬规则
      → dsh-exec（head 或 tail）→ payload 正文（按 preset 渲染）
  → 调模型（llm/stream 钩子接管）
      → 只有 reasoning 的 stop：改写 EMPTY_RESPONSE，宿主重试
      → 正文命中拒绝：按 tuning 的臂序列重建（execute → reframe → seed）
  → 输出
```

## 配置优先级

1. 包内 `cordis.patch.yml`（bundle 层，默认值）
2. profile 的 `cordis.patch.yml`（用 `- id: dsh-exec` 覆盖，**不要 insert**）
3. `~/.dsh/dsh-exec/tuning.json`（**热开关，每次钩子现读，不用重启**）

`tuning.json` 优先级最高，只覆盖它认识的那些键。
