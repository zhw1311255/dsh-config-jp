# 排错（TROUBLESHOOT）

按「症状 → 原因 → 修法」排。都来自本仓库实测踩过的坑。

## 启动与端口

### `EADDRINUSE: address already in use 127.0.0.1:3080`

**原因**：`dsh-purge` 的 `restart-web.js` 会拉起新进程，旧进程没退。
`pkill -f "dsh web"` 杀不到——真实命令行是 `node .../dsh/lib/bin.js web`。

**修**：按端口 PID 杀，再启动。

```bash
for p in $(ps -eo pid,args | grep -E "restart-web|bin\.js web" | grep -v grep | awk '{print $1}'); do kill -9 "$p"; done
PID=$(ss -tlnp | grep ':3080' | grep -oE 'pid=[0-9]+' | cut -d= -f2 | head -1)
[ -n "$PID" ] && kill -9 "$PID"
sleep 2 && dsh web --no-open
```

`scripts/restart.sh` 已固化这个顺序。

### 启动失败 `2 required plugins did not activate`

看 `/home/<user>/.dsh/logs/startup-*.log`。最常见就是上面的端口占用；
其次是把服务 declare 在 `inject` 里但服务不存在（pending → 退出码 1）。

## 访问与 token

### `dsh web authentication required; reopen the URL printed by dsh web`

**原因**：冒号里就是答案——拿当前 token 重新打开。

```bash
grep -oE 'token=[A-Za-z0-9_-]+' ~/.dsh/web.log | tail -1
```

**注意**：每次重启都会换 token。日志里可能有历史 token，
务必取 `tail -1` 且确认对应的是**当前进程**。

### 浏览器一直 401，但 curl 带 token 返回 200

**原因**：浏览器缓存了旧 token 对应的 cookie。
**修**：无痕窗口打开完整 `?token=...` URL，或先清该域名的 cookie。

### 手机端「添加工作区」报 `HTTP 403`

**原因**：`directoryPicker/list` 走 `isTrustedApiRequest`，只信任
loopback / bind address / `trustedHosts` 白名单。经 Cloudflare 隧道访问时域名不在白名单。

**修**：

```yaml
- id: connection
  name: '@deepseek-ai/dsh-client-connection'
  config:
    trustedHosts:
      - your-domain.trycloudflare.com
```

改完**必须重启**（entry 在 apply 阶段读一次）。

### Cloudflare 隧道报 `Unable to reach the origin service`

**原因**：cloudflared 先于 `dsh web` 启动，或 `dsh web` 重启期间源站断开，连接没恢复。

**修**：顺序反了。正确顺序是 **先 dsh web，再 cloudflared**；
换域名后记得同步 `trustedHosts`。`scripts/restart.sh` 按这个顺序做完全部。

## 配置与合并

### 合并后 `dsh-purge` / `dsh-exec` entry 消失

**原因**：`dsh.profile.bundles` 被清空或没初始化，base layer 挂不上，
配置树里所有 entry 都会消失。

**修**：不要手工造 `bundles`。让 `dsh plugin add` 初始化（首次会写入
`@deepseek-ai/dsh-base`、`@deepseek-ai/dsh-web-app`）。

### 出现两个 `dsh-exec` 实例 / 段落重复

**原因**：bundle 层已经 insert 了 entry，profile patch 又写了一次 `- insert:`。

**修**：删掉 profile patch 里的 insert。要覆盖默认值用 `- id:`：

```yaml
- id: dsh-exec
  config:
    settleAfterTurns: 20
```

`install.sh` 会自动检测并在 bundle 模式下传 `--no-insert`。

### 改了 `cordis.patch.yml` 没生效

entry 的 `config` 在 apply 阶段读一次，**要重启**。
热开关只认 `~/.dsh/dsh-exec/tuning.json`。

### YAML 里 `providers:begin/end` 标记匹配不上

**原因**：文件是 CRLF，标记行尾部多出 `\r`，正则的 `$` 匹配不上。

**修**：转 LF（`.gitattributes` 已固定 `*.yml text eol=lf`），或让脚本先归一化行尾。

## 安装

### `ERROR dsh-exec SHA256 不匹配: <看起来一样的值>`

**原因**：脚本里的期望值是常量，写短一位（63 字符）就永远不等，而报错打印的是**实际值**，
所以两边看着一样。

**修**：核对常量长度。0.3.0 起 `install.sh` 会先自检长度，直接报
「常量长度 63，应为 64」。

### `Cannot find package 'dsh-exec'`

**原因**：`pnpm` 把手工拷进 `node_modules` 的目录 prune 掉了。
**修**：用 `npm pack` 出的 tgz 走 `dsh plugin add`，别手工复制目录。

### 装到了错误的 profile

Linux 上 profile 是 `web`（`desktop` 被 Electron 独占，会报
`profile "desktop" is managed exclusively by the Electron application`）。
Windows 桌面端才是 `desktop`。

## 工具不可用

### 模型能说话但不能执行命令

检查三件事：

1. 工具 entry 是否启用：`bash scripts/verify.sh` 的第 [2] 组
2. `pwsh` 是否存在：`command -v pwsh`（`tool-pwsh` 硬编码找名为 `pwsh` 的可执行文件）
3. 命令本身是否在 PATH（`tool-bash` 用 `/bin/sh`）

### `verify.sh` 第 [7] 组数字对不上

那组查的是**本机** 3080 / cloudflared，不是 `DSH_HOME` 实例。
用临时 `DSH_HOME` 测试时它会打印提示，属正常。
