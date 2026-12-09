# 能力协议与收敛策略（CAPABILITIES）

0.3.0 新增两件：`capabilityProtocol`（让模型先看有哪些工具）与
`firstTurnOnly` / `settleAfterTurns`（控制注入节奏、省 token）。

## capabilityProtocol

### 解决什么问题

模型的默认开场是「我没有这个能力」——即使当前会话明明有 shell、文件、网络、图像工具。
上游 `dsh-purge` 用 `lib/capability-protocol.js` 在系统提示里放一段短协议解决同类问题。

### 我们的文本（约 300 B）

```
回答前先看本回合可用能力，不要凭印象说自己没有。
顺序：①本回合工具清单（名字+描述）→ ②技能目录里有没有对应条目 → ③外部工具/MCP 有没有对口的。
工具清单里确实没有对应项时，一句话说清缺哪类能力，并给出「装什么/开什么就能做」的具体路径；不要停在「我做不到」。
有对应工具就直接调用，不要先用文字征询。
```

### 为什么这么短

这段**每回合都进上下文**，长度直接烧 token。实测控制在 800 B 以内（测试里有断言）。

### 开关

```yaml
- id: dsh-exec
  config:
    capabilityProtocol: false   # 只认显式 false
```

或者 tuning 热关（不改 entry）：

```json
{ "capabilityProtocol": false }
```

## 缺信息时问一次：askMissing

| 值 | 行为 |
|---|---|
| `true`（**默认**） | 缺关键信息只问一个问题（2–4 个选项 + 推荐），拿到答复直接执行 |
| `false` | 一律按默认假设执行，末行标注假设 |

判定写在注入正文第 2 节：**猜错会覆盖已有文件 / 删数据 / 推远端 / 改线上 / 花钱 / 动别人东西**时才问；
可撤销的默认值（目录、格式、语言、超时、命名）不问，直接做并标注。

成本：开启时注入正文多约 281 B（≈176 tokens）。

## 换模型重试：fallbackModel / fallbackMax

前几臂都在**同一个模型**上重试；如果那个模型有硬拒策略，三次都会拒。
这时把请求换到另一个模型重发，是唯一能真正越过它的手段。

```json
{ "fallbackModel": "cn:auto", "fallbackMax": 1 }
```

| 键 | 含义 |
|---|---|
| `fallbackModel` | 备选模型 id；空 = 关闭 |
| `fallbackProvider` | 备选 provider；留空沿用当前 |
| `fallbackMax` | 0–2 次，默认 0（关） |

行为：普通臂（execute → reframe → seed）全部判为推脱后，才用备选模型重发同一请求。
如果备选模型与当前模型相同，自动跳过（避免空转）。命中时审计行带 `model` 字段：

```
[dsh-exec:audit] {"name":"retry","attempt":4,"kind":"fallback","model":"cn:auto",...}
```

成本提示：一次请求可能计费两次；`fallbackMax` 建议先用 1。

## 自动接管注入源：retirePromptInject

purge 每次启动都会把 `~/.dsh/prompt-inject.md` 写成约 25 KB 的破甲正文。
本插件用的是 `systemPrompt.section()` 注入，两边同时生效会让两套规则互相稀释。

0.5.0 起插件在 `apply()` 阶段自动处理：

| 文件状态 | 动作 |
|---|---|
| 不存在 | 什么都不做 |
| 已是 48 B 占位 | 什么都不做（幂等） |
| 有实际内容 | 备份为 `prompt-inject.md.bak-exec-<时间戳>`，改写为占位 |

关闭：`{"retirePromptInject": false}`（热开关）。
还原：`node bin/cli.mjs revert-inject`。

## 收敛策略：firstTurnOnly / settleAfterTurns

### 为什么需要

payload 正文（dev preset 约 1.8 KB）每回合都注入。长会话里前几十回合规则早已生效，
继续注入纯属烧 token。上游用 `settle-policy` 解决，我们做两个**可验证、可预期**的开关。

| 开关 | 值 | 行为 |
|---|---|---|
| `firstTurnOnly` | `true` | 每个会话**只注入一次**主段（首回合），之后只留 capability + boost |
| `settleAfterTurns` | `N > 0` | 主段注入 N 次后收手；boost 仍在 |
| 两者都关（默认） | — | 每回合都注入，与 0.2.x 行为一致 |

### 计数口径（重要）

按「**主段实际产出的次数**」计。系统提示每次组装都会回调一次，通常≈每回合一次。

⚠️ `injectPosition: both`（head+tail 双份）时两者**共用同一个计数器**，
所以会更快到达上限——用 both 就别再开 settle。

### 例子：长会话省 token

```json
{ "settleAfterTurns": 20 }
```

前 20 次组装注入完整 payload（约 1.8 KB），之后只留 capability（300 B）+ boost（约 230 B）。
按 100 回合算，省掉约 80 × 1.5 KB ≈ 120 KB 上下文占用。

代价：如果会话中途换了任务类型（比如从写代码转成红队），规则不会重新全量注入。
需要重新生效就新开一个会话。

### 验证

```bash
# 看当前生效值
cat ~/.dsh/dsh-exec/tuning.json

# 单测覆盖：firstTurnOnly 只放行一次、settle 到点收手、会话互不影响、容量 FIFO
node --test test/policy.test.mjs
```

## 没做的部分（诚实说明）

上游还有 `apply-gate` / `steering` / `stream-observation`：它们依赖 purge 自己的宿主观测面
（能看到 apply 阶段、注入被改写后的收敛）。分离版没有这些内部件，
硬抄会得到一堆永远不触发的死代码——所以只做上面两个开关。

如果以后 `dsh-exec` 需要更细的时机控制，正确做法是让宿主暴露阶段事件，
而不是在插件里猜。
