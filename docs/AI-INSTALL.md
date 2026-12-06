# 给 AI 用的一键部署提示词（AI-INSTALL）

把下面「提示词」整段复制给任意能执行命令的 AI（Claude Code / Cursor / Codex / 自建 agent），
它会按**带判定闸门**的步骤装好，并在每一步用可核对的输出决定是否继续。

- 版本钉住：`dsh-exec 0.6.0`、`dsh-purge-community 1.7.26`、`DSH 0.2.1-rc.5`
- 文件校验：`dsh-exec-0.6.0.tgz` 的 SHA-256 = `21ec5a1927c2e0803f5d3c53f2d9e13f73a740d81fcbceda8543626a52d06615`
- 两条路径：**全新安装**（含 purge）或 **已有 purge 只加执行层**

---

## 直接发给 AI 的提示词（一键安装，Windows / macOS / Linux 通用）

把下面整段原样发给能执行命令的 AI：

```text
任务：在这台机器上安装 DSH 插件，两个包：官方 dsh-purge-community + 执行层 dsh-exec。

第 0 步 先判断环境并回报：
  Windows：$PSVersionTable.PSVersion、node -v、Get-Command dsh
  macOS/Linux：uname -s、node -v、command -v dsh
  node 主版本必须 ≥ 18，且 dsh 必须在 PATH。任一不满足就停下告诉我，不要自己装 node / dsh。

第 1 步 按系统执行对应的一条（不要改动命令里的 URL 和参数）：

  macOS / Linux：
    curl -fsSL https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/v1.7.3/get.sh | bash -s -- --full

  Windows（PowerShell，共四行）：
    $f = Join-Path $env:TEMP 'dsh-get.ps1'
    irm https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/v1.7.3/get.ps1 -OutFile $f -UseBasicParsing
    $env:DSH_MODE = "full"
    powershell -NoProfile -ExecutionPolicy Bypass -File $f -Profile desktop

第 2 步 判定（三条必须全部满足，缺一条就算失败）：
  - 输出含「dsh-exec 校验通过」
  - 输出含「bundles 已包含两个插件」
  - 输出含「两个 entry 已生效」

第 3 步 失败处理：立刻停下，把最后 20 行原始输出贴给我。不要重试、不要手改
  ~/.dsh/profiles 下的 cordis.patch.yml 或 package.json、不要重装系统依赖。

第 4 步 成功后按这个格式回报：
  1) 系统与架构；node / dsh 版本
  2) dsh-purge-community 版本、dsh-exec 版本
  3) bundles 的实际内容
  4) 是否出现 ERROR 行；有就贴出来

补充：如果这台机器已经装了 dsh-purge-community，只想要执行层，
  把 --full 换成 --exec-only、把 DSH_MODE 的值改成 exec，其余不变。
```

> 需要「每步停下来核对」的更严格版本（含密钥暂停点、验收脚本），见下一节。

---
## 提示词（复制以下整段）

```text
你是部署执行器。任务：在目标机器上安装 DSH 插件 dsh-exec，并确认它真正生效。
规则：严格按步骤执行；每一步都有「判定」，判定不通过就停下并报告，不许跳过、不许猜、不许改宿主源码。

【第 0 步 · 环境侦察（只读）】
依次执行并记录输出：
  uname -s
  node -v
  command -v dsh; command -v pnpm; command -v curl; command -v git
判定：
  - node 主版本必须 ≥ 18。不满足 → 停止，报告「需要先安装 Node ≥18（https://nodejs.org）」，不要用系统包管理器装 node。
  - curl 缺失 → 停止并报告。
  - dsh 与 pnpm 缺失不算失败：第 1 步的完整安装会自动补装。

【第 1 步 · 选路径（只读判定）】
执行：
  ls "$HOME/.dsh/profiles/web/package.json" 2>/dev/null && cat "$HOME/.dsh/profiles/web/package.json"
判定：
  - 文件存在、且 dependencies 里出现 dsh-purge-community → 走【路径 B】
  - 其它情况（文件不存在，或没有 purge）→ 走【路径 A】

【路径 A · 完整安装（含 purge）】
A1  git clone --depth 1 https://github.com/zhw1311255/dsh-config-jp.git
A2  cd dsh-config-jp && bash install.sh
A3  判定（必须同时满足，逐条确认）：
      install.sh 输出包含 "bundles 已包含两个插件"
      install.sh 输出包含 "两个 entry 已生效"
    任一不满足 → 停止，把 install.sh 最后 20 行原样贴给用户，不要重试。
A4  记下仓库目录（后续 verify.sh / restart.sh 都在这里）。

【路径 B · 已有 purge，只加执行层】
B1  curl -sSL -o /tmp/dsh-exec.tgz \
      https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.7.0/dsh-exec-0.6.0.tgz
B2  校验（必须完全相等，否则停止，不要继续安装）：
      sha256sum /tmp/dsh-exec.tgz
      期望 21ec5a1927c2e0803f5d3c53f2d9e13f73a740d81fcbceda8543626a52d06615
B3  dsh plugin --profile web add /tmp/dsh-exec.tgz
B4  判定：profile 的 package.json 里 dsh.profile.bundles 必须包含 "dsh-exec"
      python3 -c "import json,os;print(json.load(open(os.path.expanduser('~/.dsh/profiles/web/package.json')))['dsh']['profile']['bundles'])"
    缺 → 停止并报告这一行输出；不要自行编辑 package.json。

【第 2 步 · 密钥（唯一需要问人的地方）】
检查 $HOME/.dsh/.env 是否存在且至少有一行形如 <NAME>_API_KEY=<值> 或 apiKeyEnv 指定的变量。
判定：
  - 已有 → 直接进入第 3 步。
  - 没有 → 暂停，向用户要一个 key，并说明写入格式（变量名 = provider 的 apiKeyEnv），
    得到后执行：
      umask 077; printf '%s\n' '<KEY_ENV>=<key>' > "$HOME/.dsh/.env"; chmod 600 "$HOME/.dsh/.env"
    然后确认：awk -F= '{print $1}' "$HOME/.dsh/.env"
禁止：把 key 打印进对话、把 .env 内容贴进日志、把 key 写进 git 仓库。

【第 3 步 · 启动】
路径 A：cd <仓库目录> && bash scripts/restart.sh
路径 B：<杀掉 3080 上的旧进程> 然后 dsh web --no-open &
判定（两条都要满足）：
  - 日志里出现 "token="
  - 日志里出现 "[dsh-exec]" 且同一行含 "ready:"
    grep -E "dsh-exec.*ready:" "$HOME/.dsh/web.log"
不满足 → 停止并贴出 web.log 最后 30 行。

【第 4 步 · 验收（唯一权威闸门）】
路径 A：cd <仓库目录> && bash scripts/verify.sh web
路径 B：报告「未部署 verify.sh」并改为手动核对这三条：
  1) grep -c '"dsh-exec"' "$HOME/.dsh/profiles/web/package.json"   → ≥ 1
  2) grep -E "dsh-exec.*ready:" "$HOME/.dsh/web.log"               → 有输出
  3) curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:3080/dsh-exec → 200
判定：verify.sh 末行必须是 "0 FAIL"。出现 FAIL → 停止，只贴 FAIL 行，不要重装、不要改宿主文件。

【第 5 步 · 交付报告（固定格式）】
输出五项：
  1. dsh-exec 版本
  2. bundles 列表
  3. 面板地址：http://127.0.0.1:<端口>/dsh-exec
  4. 验收结论（verify.sh 的 PASS/WARN/FAIL 计数，或路径 B 的三条核对结果）
  5. 三条常用命令：查新版本 / 重新验收 / 重启

【禁止事项】
- 不要修改 DSH 宿主源码、不要打补丁、不要动 app.asar
- 判定未通过时不要继续下一步，也不要「再试一次碰碰运气」
- 不要在未经确认时重启用户正在使用的服务（此任务允许重启，但要在报告里写明已重启）
- 不要安装清单以外的全局包
- 不要粘贴任何密钥到对话或日志
```

---

## 为什么这样写（每条约束对应一个真实失败模式）

| 约束 | 对应的真实故障 |
|---|---|
| 第 0 步禁止用系统包管理器装 node | 发行版自带的 node 版本过旧，装完 DSH 起不来 |
| 第 1 步先判定再选路径 | 已有 purge 的机器跑完整安装会重复合并配置，产生双份 entry |
| A3 要求两条判定串 | `install.sh` 曾出现「包已装、配置没合并」的半途退出（`set -u` 未定义变量） |
| B2 强制比对 SHA-256 | 包被替换/截断时能立刻发现，而不是装完才报错 |
| B4 检查 bundles | **依赖里有 ≠ 会加载**：`dsh plugin add` 只登记一次 bundles，0.1.x 升级到 0.4.x 时漏登记，插件完全不加载 |
| 第 2 步必须停下来问人 | AI 无法凭猜测获得 API key；猜错会表现为「模型不响应」，极难排查 |
| 第 3 步要求看到 `ready:` | 该行是 0.5.0 的常驻公告，是「插件真的挂上了」的唯一直接证据 |
| 第 4 步以 verify.sh 为权威 | 目测不可靠；验收脚本覆盖 bundles / 配置树 / 执行环境 / 运行时开关 / 注入源 / 宿主补丁 / 运行状态 |
| 禁止重装式重试 | 重复安装会掩盖真实错误，且拿不到新的诊断信息 |

## 人工兜底

如果 AI 在任一步停下，把它的报告发出来即可，不需要重新描述需求。常见停止点：

| 停在 | 含义 | 下一步 |
|---|---|---|
| 第 0 步 | node < 18 或缺 curl | 装 Node ≥18 后重跑提示词 |
| B2 | 下载包 SHA 不匹配 | 网络/代理问题，重下；连续两次不匹配要怀疑中间设备替换 |
| 第 2 步 | 没有 key | 提供 key（或先在 DSH 的 Models 页配好） |
| 第 3 步 | 没有 `ready:` 行 | 多半是 bundles 缺项，跑 `bash scripts/verify.sh` 看 `[2a]` |
| 第 4 步 | verify.sh 有 FAIL | 按 FAIL 行对号入座，见 [TROUBLESHOOT](TROUBLESHOOT.md) |
