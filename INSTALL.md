# INSTALL

三条命令，按平台选一条。**只需要 Node ≥ 18**，其余（pnpm / DSH / PowerShell 7）脚本会补齐。

## Windows（PowerShell）

```powershell
$f="$env:TEMP\g.ps1"; irm https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/v1.7.7/get.ps1 -OutFile $f -UseBasicParsing; $env:DSH_MODE="full"; powershell -NoProfile -ExecutionPolicy Bypass -File $f
```

## macOS / Linux

```bash
curl -fsSL https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/v1.7.7/get.sh | bash -s -- --full
```

## 已有 purge，只加执行层

- Windows：把 `full` 改成 `exec`
- macOS / Linux：把 `--full` 改成 `--exec-only`

## 装完看到这三行就是成功

```
OK  pwsh ...
OK  两个 entry 已生效
OK  bundles 已包含两个插件
```

然后**重启 DSH**。日志出现 `[dsh-exec] ... ready: arms=3 ...` 才真正生效。

## 让 AI 帮你装

把仓库地址发给能执行命令的 AI，说一句：

> 按 https://github.com/zhw1311255/dsh-config-jp 的 AGENTS.md 安装，装完把判定结果贴给我。

## 验收

```powershell
# Windows
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\verify.ps1
```

```bash
# macOS / Linux
bash scripts/verify.sh
```

需要仓库副本；没有的话看上面的判定三行即可。
