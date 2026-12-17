# Windows 验收脚本：与 scripts/verify.sh 对齐的关键检查
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\verify.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\verify.ps1 -Profile web
#
# 输出 PASS / WARN / FAIL，任意 FAIL 以退出码 1 结束。
param(
  [ValidateSet('desktop', 'web')][string]$Profile = 'desktop',
  [int]$Port = 3080
)

$ErrorActionPreference = 'Continue'
$pass = 0; $warn = 0; $fail = 0
function Ok($m) { Write-Host "  PASS  $m" -ForegroundColor Green; $script:pass++ }
function Wr($m) { Write-Host "  WARN  $m" -ForegroundColor Yellow; $script:warn++ }
function No($m) { Write-Host "  FAIL  $m" -ForegroundColor Red; $script:fail++ }
function Has($n) { return $null -ne (Get-Command $n -ErrorAction SilentlyContinue) }

$dshHome = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }
$profileDir = Join-Path $dshHome "profiles\$Profile"
$pkgPath = Join-Path $profileDir 'package.json'

Write-Host "DSH 插件验收（Windows）  profile=$Profile  DSH_HOME=$dshHome`n"

Write-Host '[1] 基础'
if (Has 'dsh') { Ok ("dsh " + ((& dsh --version 2>$null | Select-Object -Last 1) -join '')) } else { No 'dsh 不在 PATH' }
if (Test-Path $profileDir) { Ok 'profile 目录存在' } else { No "profile 目录缺失: $profileDir" }

Write-Host "`n[2] 两个包"
$purgePkg = Join-Path $profileDir 'node_modules\dsh-purge-community\package.json'
$execPkg = Join-Path $profileDir 'node_modules\dsh-exec\package.json'
$hasPurge = Test-Path $purgePkg
$hasExec = Test-Path $execPkg
if ($hasPurge) { Ok ("purge " + ((Get-Content -Raw -LiteralPath $purgePkg | ConvertFrom-Json).version)) } else { Wr 'purge 未安装（仅执行层模式）' }
if ($hasExec) { Ok ("dsh-exec " + ((Get-Content -Raw -LiteralPath $execPkg | ConvertFrom-Json).version)) } else { No 'dsh-exec 未安装' }

Write-Host "`n[2a] bundles（依赖里有 ≠ 会加载）"
if (Test-Path $pkgPath) {
  try {
    $mf = (Get-Content -Raw -LiteralPath $pkgPath).TrimStart([char]0xFEFF) | ConvertFrom-Json
    $bundles = @($mf.dsh.profile.bundles)
    if ($hasPurge) {
      if ($bundles -contains 'dsh-purge-community') { Ok 'bundles 含 dsh-purge-community' } else { No 'bundles 缺 dsh-purge-community → 这一层不会加载' }
    }
    if ($hasExec) {
      if ($bundles -contains 'dsh-exec') { Ok 'bundles 含 dsh-exec' } else { No 'bundles 缺 dsh-exec → 这一层不会加载' }
    }
  } catch { No ('package.json 解析失败: ' + $_.Exception.Message) }
} else { No "找不到 $pkgPath" }

Write-Host "`n[3] 配置树"
$tree = $null
try {
  $tree = (& dsh --profile $Profile --dump-config 2>$null) -join "`n"
  if ($LASTEXITCODE -ne 0) { No 'dump-config 失败' }
} catch { No 'dump-config 异常' }
if ($tree) {
  if ($hasPurge) { if ($tree -match '(?m)^- id: dsh-purge$') { Ok 'entry: dsh-purge' } else { No 'entry: dsh-purge 缺失' } }
  if ($tree -match '(?m)^- id: dsh-exec$') { Ok 'entry: dsh-exec' } else { No 'entry: dsh-exec 缺失' }
  foreach ($t in @('tool-bash', 'tool-pwsh', 'tool-jobs')) {
    if ($tree -match ('(?m)^- id: ' + $t + '$')) { Ok "$t 在配置树里" } else { Wr "$t 不在配置树里" }
  }
  if ($tree -match '(?m)^- id: sandbox-policy') { Ok 'sandbox-policy 在配置树里' } else { Wr 'sandbox-policy 不在配置树里' }
}

Write-Host "`n[4] 工具层（模型能否执行命令）"
if (Has 'pwsh') {
  $pw = (Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -First 1).Source
  $pv = ''
  try { $pv = (Get-Item -LiteralPath $pw).VersionInfo.ProductVersion } catch { }
  Ok ('pwsh 存在' + $(if ($pv) { ' ' + $pv } else { '' }) + '（仅读文件版本，不启动 pwsh）')
} else { No 'pwsh 缺失 → tool-pwsh 不可用，模型无法执行 PowerShell 命令' }
if (Has 'bash') { Ok 'bash 可用（tool-bash 可用）' } else { Wr 'bash 缺失 → tool-bash 不可用（可选）' }

Write-Host "`n[5] 运行时开关"
$tune = Join-Path $dshHome 'dsh-exec\tuning.json'
if (Test-Path $tune) {
  try {
    $t = (Get-Content -Raw -LiteralPath $tune).TrimStart([char]0xFEFF) | ConvertFrom-Json
    $pick = @('refusalMax', 'refusalSeed', 'askPolicy', 'fallbackModel', 'fallbackMax')
    $shown = foreach ($k in $pick) { if ($null -ne $t.$k -and "$($t.$k)" -ne '') { "$k=$($t.$k)" } }
    Ok ('tuning.json: ' + ($shown -join ' '))
  } catch { Wr 'tuning.json 解析失败' }
} else { Wr 'tuning.json 不存在 → 用包内 bundle 层默认值（3 臂）' }

Write-Host "`n[6] 面板与端口"
$listening = $false
try {
  $conns = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
  if ($conns) { $listening = $true }
} catch {
  $listening = $false
}
if ($listening) {
  Ok "$Port 正在监听"
  try {
    $code = (Invoke-WebRequest -Uri "http://127.0.0.1:$Port/dsh-exec" -UseBasicParsing -TimeoutSec 8).StatusCode
    if ($code -eq 200) { Ok '/dsh-exec 面板 200' } else { Wr "/dsh-exec 返回 $code" }
  } catch { Wr '/dsh-exec 取不到响应（宿主可能未运行）' }
} else { Wr "$Port 未监听（DSH 未运行？）" }

Write-Host ''
Write-Host ("结果：{0} PASS  {1} WARN  {2} FAIL" -f $pass, $warn, $fail)
if ($fail -gt 0) { exit 1 }
