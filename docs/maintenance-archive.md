# 维护档案

按时间倒序记录「症状 → 根因 → 修法 → 提交」。用于回溯：某个改动为什么存在、当时踩的是什么坑。

格式与官方 purge 的维护档案一致：一条一个主题，带日期与提交号。

---

## 2026-12-09 · 文档结构对齐 purge（中英双语）

**症状**：README 有 1185 行，用户反馈"太复杂、看不懂从哪开始"。
**根因**：早期把工程记录写进了 README，安装入口被埋在中间。
**修法**：README 重写为 purge 的骨架（徽章抬头 → 它是什么 → 安装三方式 → 三个地址 → 生命周期 → 症状表），
新增 `docs/README.en.md`（英文逐节对应）、`docs/INSTALLATION.md`、`docs/troubleshooting.md`、
`docs/compatibility.md`、`NOTICE.md`、`CONTRIBUTORS.md`、`README.zh-CN.md`（指针）；
早期笔记移入 `docs/archive/`。自检 58 个内部链接，失效 0。
**提交**：`029e4c9`、`e08b3d5`、`a41ffc4`、`6df6214`

## 2026-12-09 · 市场索引 source 必须是 git

**症状**：界面「发现」里看不到 dsh-exec，而 purge 能一键装。
**根因**：`index.json` 里 `source.type` 写的是 `tarball`。核对 purge 的索引，三个插件全是
`git` + `url` + `commit`，没有 tarball 先例——市场不认 tarball。
**修法**：新建包在根目录的仓库 `zhw1311255/dsh-exec`（commit `4f2f9ee`），索引改 git 源。
**提交**：`640f33b`

## 2026-12-08 · 模型清单同步（含图片模态）

**症状**：服务器对话报 `connect ECONNREFUSED 127.0.0.1:7863`；修好后提示"当前模型不支持图片"。
**根因**：① `7863/7864` 是用户本机 wb2api / qorder 中继的反向隧道，换服务器后隧道没重建；
② 同步模型时只写了 `input: [text]`，丢掉了接口里的 `supports_images`。
**修法**：本机建反向隧道（7863 + 7864，带 30 秒保活与开机自启）；
按 `supports_images` 重写两个 provider 的模型清单（workbuddy 85 个中 80 个带 image，qordercn 16 个）。
**提交**：无（服务器侧配置改动，备份为 `cordis.patch.yml.bak-modelsync-*` / `.bak-modal-*`）

## 2026-12-07 · 客户端与服务器一致性核对

**症状**：同一句话，服务器不推脱，Windows 客户端推脱。
**根因**：`config/cordis.patch.yml` 自带一段 `- insert: id: dsh-exec`，写着
`refusalRetry: false` / `askPolicy: cost-gated` / `refusalMax: 1`。`install.sh` 会用
`merge-config --no-insert` 删掉它，但 `install-cn.ps1` 只是原样复制模板，于是这一层留了下来，
把 `tuning.json` 的执行取向覆盖掉。
**修法**：`install-cn.ps1` 写配置前用正则删除该段；对已装机器做幂等清理（先备份 `.bak-cn`）。
新增 `docs/PARITY.md` 逐层对照。
**提交**：`9d9e3a2`、`d617d7b`

## 2026-12-07 · PowerShell 5.1 的 ConvertFrom-Json 崩溃

**症状**：安装器复制完两个包后退出码 1，报
`ConvertFrom-Json : ArgumentException`，`bundles` 没写入。
**根因**：读取 `dsh-exec/package.json` 的 `version` 时，Windows PowerShell 5.1 的
`ConvertFrom-Json` 抛异常；整步中断。
**修法**：新增 `Get-PkgVersion()`——先 JSON、失败退回正则 `"version"\s*:\s*"…"`、
再失败记 `0.0.0` 并告警；自检的 JSON 解析同样加兜底。
**提交**：`3597d53`

## 2026-12-07 · scriptblock 执行时 `$PSScriptRoot` 为空

**症状**：客户端分支在 `Join-Path $PSScriptRoot 'install.sh'` 处报
`Cannot bind argument to parameter 'Path' because it is an empty string`。
**根因**：用 `[scriptblock]::Create()` 执行脚本时，脚本作用域变量不可用（与 `$MyInvocation` 同类问题）。
**修法**：`install-client.ps1` 引入 `$Root` 三档兜底（`DSH_INSTALL_ROOT` → `$PSScriptRoot` → 当前目录）；
`get.ps1` 在两个分支前统一设置 `$env:DSH_INSTALL_ROOT`。
**提交**：`73e13ed`

## 2026-12-06 · raw / codeload 缓存导致"装成功但装错"

**症状**：装完版本号仍显示 `0.2.0`、`bundles` 缺 `dsh-exec`、`dependencies` 被清空，但不报错。
**根因**：CDN 缓存返回旧脚本；`irm` 失败时还会沿用 `%TEMP%` 里的旧文件。
**修法**：按 commit SHA 下载不可变快照；下载后校验内容标记；`get.ps1` 加 `$ScriptRev` 并在 banner 打印；
文档里的命令改为"先删旧文件 + 带随机参数 + 校验后再执行"。
**提交**：`6c2d7a0`、`666cbdc`

## 2026-12-06 · install.ps1 覆盖式写配置

**症状**：ps1 全量安装后 `bundles` 只剩 purge，`dsh-exec` 不在其中，版本号显示 `0.2.0`。
**根因**：`install.ps1` 仍是老流程——`Copy-Item config\package.json` 直接覆盖 profile 的
`package.json`，把刚写入的 `dependencies` 与 `bundles` 一起清掉；版本号也是硬编码。
**修法**：改为与 `install.sh` 一致的合并式：备份 → `merge-config.mjs`（bundle 模式加 `--no-insert`）
→ `merge-package.mjs` → 写 `tuning.json` → `dump-config` 校验，失败自动回滚；版本号从已装包读取。
**提交**：`cb9fce8`

## 2026-12-06 · `.ps1` 缺 BOM 导致语法错误

**症状**：`The Try statement is missing its Catch or Finally block`，但语法其实没问题。
**根因**：编辑工具写回 `.ps1` 时去掉了 UTF-8 BOM，Windows PowerShell 5.1 按 ANSI 解码中文 → 乱码 → 解析失败。
**修法**：补回 BOM；新增 `scripts/check-ps1-bom.mjs` 扫描所有 `.ps1`，缺失即退出码 1。
**提交**：`7600635`
