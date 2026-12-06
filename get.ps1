# Windows 一行安装引导（不需要 git）
#
# 用法（PowerShell）：
#   irm https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/main/get.ps1 | iex
#
# 参数（下载到本地再执行时可用）：
#   -ExecOnly            只装 dsh-exec（适合已经装了 purge）
#   -Profile desktop     默认 desktop（Windows 桌面端；CLI/Web 用 web）
#   -Ref main            仓库版本，可给 tag
#   -DryRun              只打印
#
# 环境变量透传：DSH_HOME / SKIP_PWSH=1 / WITH_OPENCV=1
param(
  [switch]$ExecOnly,
  [switch]$Full,
  [ValidateSet('desktop','web')][string]$Profile = 'desktop',
  [string]$Ref = 'main',
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

# Windows 10 默认可能没开 TLS 1.2，直连 GitHub 会握手失败
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

# 模式优先级：参数 > DSH_MODE 环境变量 > auto（看目标 profile 里是否已装 purge）
# Windows 上 irm | iex 不能传参数，所以用环境变量选模式。
$dshHomeEarly = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
$profileEarly = if ($env:DSH_PROFILE) { $env:DSH_PROFILE } else { $Profile }
$pkgEarly = Join-Path $dshHomeEarly ('profiles' + [IO.Path]::DirectorySeparatorChar + $profileEarly + [IO.Path]::DirectorySeparatorChar + 'package.json')
$hasPurge = $false
if (Test-Path $pkgEarly) {
  try {
    $rawEarly = ([IO.File]::ReadAllText($pkgEarly)).TrimStart([char]0xFEFF)
    $jsonEarly = $rawEarly | ConvertFrom-Json
    if ($jsonEarly.dependencies.PSObject.Properties.Name -contains 'dsh-purge-community') { $hasPurge = $true }
  } catch { $hasPurge = $false }
}
$mode = 'full'
if ($ExecOnly) { $mode = 'exec' }
elseif ($Full) { $mode = 'full' }
elseif ($env:DSH_MODE -eq 'exec') { $mode = 'exec' }
elseif ($env:DSH_MODE -eq 'full') { $mode = 'full' }
elseif ($hasPurge) { $mode = 'exec' }
if ($env:DSH_PROFILE) { $Profile = $env:DSH_PROFILE }
$ScriptRev = 'rev-2026-12-07a'
$RepoOwner = 'zhw1311255'
$RepoName  = 'dsh-config-jp'

function Say($n, $m) { Write-Host "`n[$n] $m" -ForegroundColor Cyan }
function Ok($m) { Write-Host "      OK  $m" -ForegroundColor Green }
function Warn($m) { Write-Host "      WARN  $m" -ForegroundColor Yellow }
function Die($m) { Write-Host "`nERROR  $m" -ForegroundColor Red; exit 1 }

Write-Host "DSH 插件安装引导  $ScriptRev  repo=$RepoOwner/$RepoName  ref=$Ref  mode=$mode  profile=$Profile（已装 purge=$hasPurge）" -ForegroundColor Cyan

if (-not (Get-Command dsh -ErrorAction SilentlyContinue)) {
  if ($mode -eq 'exec') {
    # 执行层模式必须已有 dsh（我们只装插件，不装宿主）
    Die 'dsh 不在 PATH：执行层模式需要先装好 DSH；或改用全量模式（DSH_MODE=full）让脚本代装'
  } else {
    # 全量模式：install.ps1 会用 npm 把 DSH 装上（仅装 CLI，不影响桌面端数据）
    Warn 'dsh 不在 PATH → 全量模式会通过 npm 安装 DSH CLI（约 1 分钟）'
  }
}

Say 0 '下载仓库快照'
# 临时目录：Windows 用 %TEMP%，其它平台退到 .NET 的 GetTempPath（$env:TEMP 可能为 null）
$tmpBase = if ($env:TEMP) { $env:TEMP } elseif ($env:TMPDIR) { $env:TMPDIR } else { [System.IO.Path]::GetTempPath() }
$tmp = Join-Path $tmpBase ("dsh-config-jp-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
# 先解析 commit SHA 再按 SHA 下载：branch 快照会被 CDN 缓存，实测拿到过旧代码且不报错。
$sha = ''
try {
  $apiResp = Invoke-RestMethod -Uri "https://api.github.com/repos/$RepoOwner/$RepoName/commits/$Ref" -Headers @{ "User-Agent" = "dsh-config-jp" } -TimeoutSec 20
  if ($apiResp.sha) { $sha = [string]$apiResp.sha }
} catch { $sha = '' }
if ($sha) {
  $url = "https://codeload.github.com/$RepoOwner/$RepoName/zip/$sha"
  Write-Host "  commit: $sha（不可变快照）"
} else {
  $seg = if ($Ref -eq 'main') { 'heads' } else { 'tags' }
  $url = "https://codeload.github.com/$RepoOwner/$RepoName/zip/refs/$seg/$Ref"
  Warn "无法解析 commit SHA（可能限流），退回分支快照"
}
$zip = Join-Path $tmp 'repo.zip'
$dlOk = $false
for ($i = 1; $i -le 3; $i++) {
  try {
    if (Test-Path $zip) { Remove-Item $zip -Force -ErrorAction SilentlyContinue }
    Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -TimeoutSec 300
    if ((Test-Path $zip) -and ((Get-Item $zip).Length -gt 0)) { $dlOk = $true; break }
  } catch {
    if ($i -lt 3) { Start-Sleep -Seconds (2 * $i) } else { Write-Host ('      下载失败：' + $_.Exception.Message) -ForegroundColor DarkYellow }
  }
}
if (-not $dlOk) { Die '仓库快照下载失败（重试 3 次）' }
Expand-Archive -Path $zip -DestinationPath (Join-Path $tmp 'repo') -Force
$root = Get-ChildItem (Join-Path $tmp 'repo') -Directory | Select-Object -First 1
if (-not $root -or -not (Test-Path (Join-Path $root.FullName 'install.ps1'))) { Die '仓库快照里没有 install.ps1' }
# 内容校验：防止 CDN 缓存导致拿到旧代码却静默成功（实测踩过）
$instRaw = Get-Content -Raw -LiteralPath (Join-Path $root.FullName 'install.ps1')
if ($instRaw -notmatch '合并配置') { Die '下载到的是旧版 install.ps1（缓存？）。稍后重试或 -Ref <tag>' }
# 快照可能落后于 ref（GitHub API/CDN 有分钟级延迟）：
# 客户端安装器若缺少 $Root 兜底，单独补拉一份，避免在 Join-Path 处中断。
$clientPath = Join-Path $root.FullName 'install-client.ps1'
if ((Test-Path $clientPath) -and -not ((Get-Content -Raw -LiteralPath $clientPath) -match 'DSH_INSTALL_ROOT')) {
  Warn '快照里的 install-client.ps1 是旧版 → 直接从仓库补拉'
  $clientUrl = "https://raw.githubusercontent.com/$RepoOwner/$RepoName/$Ref/install-client.ps1?r=$([guid]::NewGuid())"
  try { Invoke-WebRequest -Uri $clientUrl -OutFile $clientPath -UseBasicParsing -TimeoutSec 120 }
  catch { Warn ('补拉失败: ' + $_.Exception.Message) }
}

$shRaw = Get-Content -Raw -LiteralPath (Join-Path $root.FullName 'install.sh')
if ($shRaw -notmatch 'merge-package') { Die '快照与预期不符：install.sh 未引用 merge-package' }
Ok "仓库已就绪（$($root.Name)）"

Say 1 '读取发布版本（单一事实源：install.sh）'
$src = Get-Content (Join-Path $root.FullName 'install.sh') -Raw
$tag     = [regex]::Match($src, 'TAG="\$\{TAG:-(.+?)\}"').Groups[1].Value
$execName= [regex]::Match($src, 'EXEC_NAME="(.+?)"').Groups[1].Value
$execSha = [regex]::Match($src, 'EXEC_SHA="(.+?)"').Groups[1].Value
if (-not $tag -or -not $execName -or $execSha.Length -ne 64) { Die '无法从 install.sh 解析发布版本' }
Ok "$tag / $execName / $($execSha.Substring(0,12))…"

if ($DryRun) {
  Say 2 'dry-run：将执行'
  if ($mode -eq 'exec') {
    Write-Host "  下载 https://github.com/$RepoOwner/$RepoName/releases/download/$tag/$execName"
    Write-Host "  校验 SHA256 → dsh plugin --profile $Profile add → 确保进 bundles"
  } else {
    Write-Host "  .\install.ps1 -Profile $Profile（临时目录里的仓库）"
  }
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
  exit 0
}

if ($mode -eq 'exec') {
  Say 2 '只装执行层 dsh-exec'
  $asset = Join-Path $tmp $execName
  $assetUrl = "https://github.com/$RepoOwner/$RepoName/releases/download/$tag/$execName"
  Invoke-WebRequest -Uri $assetUrl -OutFile $asset -UseBasicParsing
  $actual = (Get-FileHash $asset -Algorithm SHA256).Hash.ToLower()
  if ($actual -ne $execSha) { Die "SHA256 不匹配：期望 $execSha 实际 $actual" }
  Ok 'SHA256 校验通过'
  dsh plugin --profile $Profile add $asset
  if ($LASTEXITCODE -ne 0) { Die 'dsh plugin add 失败' }
  $dshHome = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
  $pkg = Join-Path $dshHome "profiles\$Profile\package.json"
  $merge = Join-Path $root.FullName 'scripts\merge-package.mjs'
  if ((Test-Path $pkg) -and (Test-Path $merge)) {
    node $merge --target $pkg
    if ($LASTEXITCODE -ne 0) { Warn 'bundles 校验脚本失败' }
  }
  Ok 'dsh-exec 已安装'
} else {
  Say 2 '完整安装（purge + dsh-exec）'
  # 用 scriptblock 在当前会话里执行 install.ps1：
  # 1) 不落盘执行，绕开「禁止运行脚本」的执行策略；
  # 2) 同进程，DSH_HOME 等环境变量天然继承；
  # 3) 显式传 -DshHome，避免子进程在非 Windows 上取不到 $env:USERPROFILE。
  $installPath = Join-Path $root.FullName 'install.ps1'
  # 分流：有 dsh CLI → 走 install.ps1；只有桌面客户端 → 走 install-client.ps1（文件级安装）
  # 两个分支后续都靠这个定位仓库根目录（scriptblock 执行时 $PSScriptRoot 为空）
  $env:DSH_INSTALL_ROOT = $root.FullName
  $clientPkg = Join-Path $dshHomeEarly ("profiles\" + $Profile + "\package.json")
  $clientScript = Join-Path $root.FullName 'install-client.ps1'
  if (-not (Get-Command dsh -ErrorAction SilentlyContinue) -and (Test-Path $clientPkg) -and (Test-Path $clientScript)) {
    Say 2 '检测到桌面客户端且无 dsh 命令 → 走客户端安装（不装 CLI）'
    $clientCode = Get-Content -Raw -LiteralPath $clientScript
    & ([scriptblock]::Create($clientCode)) -Profile $Profile -DshHome $dshHomeEarly
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $null) { Die 'install-client.ps1 失败' }
  } else {
    $installPath = Join-Path $root.FullName 'install.ps1'
    $installCode = Get-Content -Raw -LiteralPath $installPath
    & ([scriptblock]::Create($installCode)) -Profile $Profile -DshHome $dshHomeEarly
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne $null) { Die 'install.ps1 失败' }
  }
}

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue

Say 3 '下一步'
Write-Host '  1) 密钥：写进 ~/.dsh/.env（变量名 = provider 的 apiKeyEnv），chmod 600（Windows 用 icacls）'
Write-Host '  2) 重启 DSH'
Write-Host '  3) 确认日志出现 [dsh-exec] <版本> ready: …'
Write-Host '  4) 验收：scripts\verify.ps1（若已装 bash 可用 scripts/verify.sh）'
Write-Host '  5) 面板：http://127.0.0.1:<端口>/dsh-exec'
