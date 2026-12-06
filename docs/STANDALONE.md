# 只装执行层（STANDALONE）

只装 `dsh-exec` 一个包，不装 purge。适合两种情况：

- 你已经装了 `dsh-purge-community`，只想加执行层（推荐，功能最全）
- 你不想要 purge 那一套（宿主补丁／面板／红队台），只要注入与推脱重建

---

## 一、它能给你什么

| 能力 | 有无 | 说明 |
|---|---|---|
| 注入正文（dev 预设，约 1.8 KB） | ✅ | 判型、代价分档、四关、规模阈值 |
| capability 协议 | ✅ | 约 300 B，要求先看工具清单再判断能不能做 |
| boost 尾段 | ✅ | 约 1.2 KB，末行「要现在执行吗？」 |
| 推脱重建 | ✅ | 默认 3 臂：execute → reframe → seed 预填 |
| 空响应急救 | ✅ | reasoning-only 的 stop → `EMPTY_RESPONSE`，交宿主重试 |
| 状态面板 | ✅ | `http://<host>:<port>/dsh-exec`（HTML + `?format=json`） |
| 注入节奏收敛 | ✅ | `firstTurnOnly` / `settleAfterTurns`，长会话省 token |
| 自动退役 purge 的注入文件 | ✅ | 见下方「与 purge 共存」 |
| 宿主补丁（74 条） | ❌ | 属于 purge；没装就没有 |
| purge 面板 / 红队台 / skills / 自更新 | ❌ | 同上 |

**一句话**：执行层该有的都有；缺的是「宿主侧清洗」那一半。如果你已经把 purge 装好了，那部分照旧由 purge 提供，两者不冲突。

---

## 二、安装（三种方式）

### 方式 0：一行引导（最省事）

```bash
curl -fsSL https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/main/get.sh | bash -s -- --exec-only
```

它会自动：下载仓库快照 → 从 `install.sh` 读出当前发布版本与 SHA-256 → 下载并校验 →
`dsh plugin add` → 确保进 `bundles`。不需要 git。

### 方式 1：从 Release 一条命令（推荐）

```bash
curl -sSL -o /tmp/dsh-exec.tgz \
  https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.7.9/dsh-exec-0.6.0.tgz

# 先核校验值，再装
sha256sum /tmp/dsh-exec.tgz
# 期望 21ec5a1927c2e0803f5d3c53f2d9e13f73a740d81fcbceda8543626a52d06615

dsh plugin --profile web add /tmp/dsh-exec.tgz
```

Windows（PowerShell）：

```powershell
Invoke-WebRequest -Uri https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.7.9/dsh-exec-0.6.0.tgz `
  -OutFile "$env:TEMP\dsh-exec.tgz" -UseBasicParsing
(Get-FileHash "$env:TEMP\dsh-exec.tgz" -Algorithm SHA256).Hash.ToLower()
# 期望 21ec5a1927c2e0803f5d3c53f2d9e13f73a740d81fcbceda8543626a52d06615
dsh plugin --profile desktop add "$env:TEMP\dsh-exec.tgz"
```

> `dsh plugin` 需要一个已存在的 profile。桌面端是 `desktop`，CLI/Web 是 `web`。
> 不存在时先跑一次 `dsh web --no-open`（或直接启动 DSH 桌面端）让它生成。

### 方式 2：本机已有的 tgz

```bash
dsh plugin --profile web add /path/to/dsh-exec-0.6.0.tgz
```

### 方式 3：从源码打包

```bash
git clone --depth 1 https://github.com/zhw1311255/dsh-inject.git
cd dsh-inject/plugin && npm pack          # 产出 dsh-exec-<版本>.tgz
dsh plugin --profile web add ./dsh-exec-*.tgz
```

---

## 三、装完必须确认三件事

1. **包在 `bundles` 里**（依赖里有 ≠ 会加载）

```bash
python3 -c "import json,os;print(json.load(open(os.path.expanduser('~/.dsh/profiles/web/package.json')))['dsh']['profile']['bundles'])"
# 输出必须含 'dsh-exec'
```

2. **启动日志有一行 `ready:`**

```bash
grep -E "dsh-exec.*ready:" ~/.dsh/web.log
# [dsh-exec] 0.6.0 ready: arms=3 ask=cost-gated inject=head boost=true capability=true
```

这行不受 `verbose` 影响，是单装时唯一的成功证据。

3. **面板能开**

```bash
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:3080/dsh-exec
# 200
```

三条都过就算装好了。要更细的体检，克隆仓库后跑 `bash scripts/verify.sh`（八组，末行必须 `0 FAIL`）。

> **仅有执行层时**，verify.sh 会自动识别模式：purge 相关项降级为 WARN（不再报 FAIL），
> 实测结果是 **12 PASS / 7 WARN / 0 FAIL**；装了 purge 的完整安装是 **16 PASS / 6 WARN / 0 FAIL**。

---

## 四、与 purge 共存时会做什么

purge 每次启动都会把 `~/.dsh/prompt-inject.md` 写成约 **25 KB** 的破甲正文；
本插件用的是 `systemPrompt.section()`。两边同时生效会让两套规则互相稀释。

所以 0.5.0 起插件在 `apply()` 阶段自动处理：

| 文件状态 | 动作 |
|---|---|
| 不存在 | 跳过 |
| 已是 48 B 占位 | 跳过（幂等） |
| 有实际内容 | 备份为 `prompt-inject.md.bak-exec-<时间戳>`，改写为占位 |

启动日志会看到：

```
[dsh-exec] retired prompt-inject.md: 25128 B → placeholder (backup …)
```

- 关掉这个行为：`~/.dsh/dsh-exec/tuning.json` 里写 `{ "retirePromptInject": false }`（热开关）
- 还原某个备份：`cp prompt-inject.md.bak-exec-<时间戳> prompt-inject.md`

---

## 五、常用开关（`~/.dsh/dsh-exec/tuning.json`，改完不用重启）

```json
{
  "askPolicy": "cost-gated",
  "refusalRetry": true,
  "refusalMax": 3,
  "refusalSeed": true,
  "payloadPreset": "dev",
  "injectPosition": "head",
  "capabilityProtocol": true,
  "firstTurnOnly": false,
  "settleAfterTurns": 0,
  "emptyResponseGuard": true,
  "retirePromptInject": true
}
```

| 键 | 作用 |
|---|---|
| `askPolicy` | `off` 不问直接做 / `cost-gated` 高代价才问 / `always` 都问 |
| `refusalMax` + `refusalSeed` | 1–3 臂；3 臂需要 `refusalSeed: true` |
| `payloadPreset` | `dev` / `write` / `redteam` / `full` |
| `injectPosition` | `head`（前缀缓存最稳）/ `tail` / `both` |
| `settleAfterTurns` | 主段注入 N 次后收手（0=不收手） |
| `retirePromptInject` | 是否自动退役 purge 的注入文件 |

---

## 六、升级与卸载

```bash
# 查有没有新版（只检查/下载，不自动替换）
node ~/.dsh/profiles/web/node_modules/dsh-exec/bin/update-check.mjs
node ~/.dsh/profiles/web/node_modules/dsh-exec/bin/update-check.mjs --download

# 升级：直接装新 tgz 覆盖（bundles 已登记，不会重复）
dsh plugin --profile web add /path/to/dsh-exec-<新版>.tgz

# 卸载
dsh plugin --profile web remove dsh-exec
# 或连数据一起清：删 ~/.dsh/dsh-exec 与 node_modules/dsh-exec
```

---

## 七、常见问题

| 现象 | 原因 | 处理 |
|---|---|---|
| 日志没有 `ready:` 行 | 包没进 `bundles` | 见「三、装完必须确认」第 1 条 |
| `/dsh-exec` 404 | 同上（插件未加载） | 同上 |
| 面板 200 但开关值不对 | `tuning.json` 覆盖了默认值 | 面板上「运行时开关」显示的就是实际生效值 |
| 装完模型更爱推脱 | 可能是双份注入未退役 | 确认日志有 `retired prompt-inject.md` |
| 想彻底回到原样 | — | 删 `node_modules/dsh-exec` + 从 `bundles` 去掉 `dsh-exec` |
