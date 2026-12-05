# 部署（DEPLOY）

三种路径，按场景选一种。**目标形态都一样**：官方 `dsh-purge-community` + 独立 `dsh-exec`。

## 路径 A：Linux 干净机器（推荐）

只要求 Node ≥18（含 npm）。其余缺什么装什么。

```bash
git clone https://github.com/zhw1311255/dsh-config-jp.git
cd dsh-config-jp
bash install.sh                    # 默认 profile=web
```

`install.sh` 会：

| 步骤 | 内容 |
|---|---|
| 0 | 检查 node/npm/curl；缺 pnpm 与 DSH 自动装（全局目录不可写→切 `~/.local`）；Ubuntu+免密 sudo 自动装 PowerShell 7 |
| 1 | 下载官方 purge tgz + 本仓库 Release 的 dsh-exec tgz，**双 SHA256 校验**（常量长度也自检） |
| 2 | `dsh plugin --profile web add` 两个包 |
| 3 | **保留式合并** `cordis.patch.yml`（用户条目原样留）+ 合并 `package.json`（只补 bundles）+ 写 `tuning.json` |
| 3.1 | 立刻跑 `dsh --dump-config` 校验，失败自动从备份回滚 |
| 3.5 | 检测 provider 是否可达；指向本机不可达地址时打印醒目提示 |
| 4 | 退役 purge 的 `prompt-inject.md`（备份 + 48 B 占位） |
| 5 | 校验两个 entry 生效 |

**不做**：写密钥、apply 宿主补丁、启动服务、重启。

末尾会打印下一步。之后：

```bash
# 密钥（变量名与 provider 的 apiKeyEnv 一致）
cat > ~/.dsh/.env <<'EOF'
DEEPSEEK_API_KEY=sk-...
EOF
chmod 600 ~/.dsh/.env

bash scripts/start-web.sh          # 起 dsh web + cloudflared 临时隧道
bash scripts/verify.sh             # 七组验收
bash scripts/purge.sh apply web    # 可选：应用 74 条宿主补丁，然后重启
```

## 路径 B：Windows

```powershell
git clone https://github.com/zhw1311255/dsh-config-jp.git
cd dsh-config-jp
.\install.ps1                      # 默认 profile=desktop
.\install.ps1 -Profile web         # CLI/Web
```

Windows 差异：

- profile 是 `desktop`（被 Electron 独占），CLI/Web 才用 `web`
- 不会自动装 PowerShell 7：需要 `winget install Microsoft.PowerShell`（`tool-pwsh` 依赖名为 `pwsh` 的可执行文件）
- 所有 `.ps1` 必须是 **UTF-8 带 BOM**，否则 PowerShell 5.1 按 ANSI 解读中文会语法报错

## 路径 C：已有 DSH 的老机器

```bash
cd dsh-config-jp
bash install.sh        # 幂等：已有条目一律不覆盖
```

合并逻辑保证：

| 场景 | 行为 |
|---|---|
| 你已经配好模型 | `agent-default-model` / `llm-pi-ai` 原样保留 |
| 重复安装 | 新增条目 0，模型配置不动 |
| `dsh-exec` 已在 bundles | 自动跳过 `- insert:`（避免两个实例） |

想连示例 provider：`WITH_EXAMPLE_PROVIDER=1 bash install.sh`。

## 公网访问（手机）

临时隧道域名每次重启都会变，**变了必须同步白名单**，否则手机端目录选择器 403：

```yaml
- id: connection
  name: '@deepseek-ai/dsh-client-connection'
  config:
    trustedHosts:
      - <当前 trycloudflare 域名>
```

一条命令做完全部（杀旧进程 → 起 dsh → 起隧道 → 同步白名单 → 重启 → 验证 → 打印 URL）：

```bash
bash ~/.dsh/restart.sh        # 或仓库里的 scripts/restart.sh
```

## 验收清单

```bash
bash scripts/verify.sh
```

七组：基础 / 配置树（含工具是否还 disabled）/ 执行环境（pwsh、Pillow、OpenCV）/
运行时开关（tuning 实际值）/ 注入源（prompt-inject 是否已退役）/
宿主补丁（N/74）/ 运行状态（3080、token、隧道域名在白名单）。

有 FAIL 时退出码 1，可直接进 CI。

## 这个部署形态的三个诚实边界

1. **不保证 100% 执行**：采样随机、模型档位、上游过滤、上下文压缩都会影响。
2. **模型层硬拒仍在**：三臂都在同一模型上重试，硬拒时三次都拒；这时换模型比加重试有效。
3. **拒绝率判定是正则近似**：软化开场与能力边界已排除，边界模糊样本仍可能误判。

## 卸载

```bash
bash scripts/uninstall.sh              # 含会话记录，交互确认
bash scripts/uninstall.sh --keep-data   # 只删程序
bash scripts/uninstall.sh --with-pwsh   # 连带卸 PowerShell
```
