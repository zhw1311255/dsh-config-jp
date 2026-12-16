<#
.SYNOPSIS
Windows 本机 DSH 部署脚本（与 scripts/bootstrap.sh 对应）

.DESCRIPTION
目标形态：官方 dsh-purge-community 1.8.9 + 独立 dsh-exec 0.2.0
适用于 Windows + DSH Desktop（profile = desktop）或 DSH CLI（profile = web）。

不做：不写密钥、不启隧道、不自动 apply 宿主补丁、不自动重启、不动 .env。

.EXAMPLE
.\scripts\bootstrap.ps1 -Profile desktop -ExecTgz .\dsh-exec-0.2.0.tgz -PurgeTgz .\dsh-purge-community-1.8.9.tgz
#>
param(
  [Parameter(Mandatory=$true)][string]$ExecTgz,
  [Parameter(Mandatory=$true)][string]$PurgeTgz,
  [ValidateSet('desktop','web')][string]$Profile = 'desktop',
  [string]$DshHome = (Join-Path $env:USERPROFILE '.dsh')
)

$ErrorActionPreference = 'Stop'

function Write-Step($n, $msg) { Write-Host "`n[$n/6] $msg" -ForegroundColor Cyan }
function Write-Ok($msg) { Write-Host "      OK  $msg" -ForegroundColor Green }
function Fail($msg) { Write-Host "`nERROR  $msg" -ForegroundColor Red; exit 1 }

Write-Host "DSH Windows 部署（分离版）" -ForegroundColor Cyan
Write-Host "  DSH_HOME = $DshHome"
Write-Host "  profile  = $Profile"

Write-Step 0 '前置检查'
foreach ($f in @($ExecTgz, $PurgeTgz)) {
  if (-not (Test-Path $f)) { Fail "找不到: $f" }
}
if (-not (Get-Command dsh -ErrorAction SilentlyContinue)) { Fail 'dsh 命令不在 PATH（先安装 DSH Desktop 或 npm i -g @deepseek-ai/dsh）' }
if (-not (Get-Command pnpm -ErrorAction SilentlyContinue)) { Fail 'pnpm 不在 PATH（dsh plugin 依赖它）' }
Write-Ok 'dsh / pnpm / 两个 tgz 都在'

Write-Step 1 '备份 profile'
$profileDir = Join-Path $DshHome "profiles\$Profile"
if (Test-Path $profileDir) {
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $bak = "$profileDir.bak-$stamp"
  Copy-Item $profileDir $bak -Recurse -Force
  Write-Ok "备份 -> $bak"
} else {
  Write-Host "      profile 不存在，稍后由 dsh 创建"
}

Write-Step 2 '安装两个包'
& dsh plugin --profile $Profile add $PurgeTgz
if ($LASTEXITCODE -ne 0) { Fail 'purge 安装失败' }
Write-Ok 'purge 1.8.9'
& dsh plugin --profile $Profile add $ExecTgz
if ($LASTEXITCODE -ne 0) { Fail 'dsh-exec 安装失败' }
Write-Ok 'dsh-exec 0.2.0'

Write-Step 3 '写入缺失的配置模板（不覆盖已有文件）'
$configDir = Join-Path $PSScriptRoot '..\config'
New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $DshHome 'dsh-exec') | Out-Null
foreach ($pair in @(
  @{ Src = (Join-Path $configDir 'cordis.patch.yml'); Dst = (Join-Path $profileDir 'cordis.patch.yml') },
  @{ Src = (Join-Path $configDir 'package.json');    Dst = (Join-Path $profileDir 'package.json') },
  @{ Src = (Join-Path $configDir 'tuning.json');     Dst = (Join-Path $DshHome 'dsh-exec\tuning.json') }
)) {
  if (Test-Path $pair.Dst) { Write-Ok ('保留已有 ' + (Split-Path $pair.Dst -Leaf) + '（不覆盖 provider/模型）') }
  else { Copy-Item $pair.Src $pair.Dst -Force; Write-Ok ('写入 ' + (Split-Path $pair.Dst -Leaf)) }
}

Write-Step 4 '退役 purge 的 prompt-inject（避免双份注入）'
$inject = Join-Path $DshHome 'prompt-inject.md'
if (Test-Path $inject) {
  $size = (Get-Item $inject).Length
  if ($size -gt 200) {
    $bak = "$inject.bak-$size-$(Get-Date -Format yyyyMMdd-HHmmss)"
    Copy-Item $inject $bak -Force
    Set-Content $inject '<!-- prompt content is injected by dsh-exec -->' -Encoding utf8 -NoNewline
    Write-Ok "已备份 ${size} B -> $bak，写入占位"
  } else {
    Write-Host '      已是占位，跳过'
  }
} else {
  Write-Host '      文件不存在，跳过'
}

Write-Step 5 '校验配置树'
$tree = Join-Path $env:TEMP 'dsh-config-tree.yml'
& dsh --profile $Profile --dump-config > $tree 2>$null
$content = Get-Content $tree -Raw -Encoding utf8
if ($content -notmatch '(?m)^- id: dsh-exec$') { Fail 'dsh-exec entry 未生效' }
if ($content -notmatch '(?m)^- id: dsh-purge$') { Fail 'dsh-purge entry 未生效' }
if ($content -notmatch '(?m)^- id: tool-pwsh[\s\S]{0,80}disabled: false') { Write-Host '      WARN  pwsh 工具未启用（Linux 服务器需要，Windows 桌面端通常默认启用）' -ForegroundColor Yellow }
Write-Ok '两个 entry 已生效'

Write-Host "`n完成" -ForegroundColor Green
Write-Host '下一步：'
Write-Host '  1) 确认 ~/.dsh/.env 里有你 provider 的 API key（本脚本不写密钥）'
Write-Host '  2) 重启 DSH'
Write-Host '  3) 宿主补丁可选：purge 面板点「应用」后重启'
