# INSTALL

三条命令，按平台选一条。**只需要 Node ≥ 18**，其余（pnpm / DSH / PowerShell 7）脚本会补齐。

> 用 `main`：脚本会自己从仓库的 `install.sh` 读当前版本与 SHA256，
> 并自动判断平台、有无 `dsh` 命令、是否已装 purge。**不需要你改版本号。**

## 桌面客户端（只有界面、没有 dsh 命令）

设置 → 插件 → 添加插件，填：

```
https://github.com/zhw1311255/dsh-config-jp/releases/download/v1.9.0/dsh-exec-0.7.0.tgz
```

装完完全退出客户端（含托盘）再打开。**不要为了装插件去装 CLI。**

## Windows（PowerShell）

```powershell
$f="$env:TEMP\g.ps1"; Remove-Item $f -Force -ErrorAction SilentlyContinue;
irm "https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/v1.8.1/get.ps1?r=$(Get-Random)" -OutFile $f -UseBasicParsing;
if (-not (Select-String $f -Pattern "install-client" -Quiet)) { Write-Host "拿到的 get.ps1 是旧缓存，请稍后重试或改用 tarball 直链" -ForegroundColor Red; exit 1 };
$env:DSH_MODE="full"; powershell -NoProfile -ExecutionPolicy Bypass -File $f
```

## macOS / Linux

```bash
curl -fsSL https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/main/get.sh | bash -s -- --full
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
