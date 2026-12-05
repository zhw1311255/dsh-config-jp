# 彻底卸载 DSH 与本仓库部署的插件（含会话记录）
# 用法:
#   .\scripts\uninstall.ps1              # 交互确认
#   .\scripts\uninstall.ps1 -Yes         # 跳过确认
#   .\scripts\uninstall.ps1 -KeepData    # 只删程序，保留 ~/.dsh
param(
  [switch]$Yes,
  [switch]$KeepData,
  [string]$DshHome = (Join-Path $env:USERPROFILE '.dsh')
)

$ErrorActionPreference = 'Stop'

Write-Host '将要删除：' -ForegroundColor Yellow
Write-Host '  1) dsh / cloudflared 进程'
Write-Host '  2) DSH 程序包（npm 全局）与 dsh 命令'
if (-not $KeepData) {
  Write-Host "  3) 数据目录 $DshHome（含全部会话记录、配置、日志）"
} else {
  Write-Host "  3) 保留 $DshHome（-KeepData）"
}

if (-not $Yes) {
  $ans = Read-Host "`n确认执行？(yes/no)"
  if ($ans -ne 'yes') { Write-Host '已取消'; exit 1 }
}

Write-Host "`n== 1. 停进程 =="
Get-Process -Name cloudflared -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Get-Process -Name node -ErrorAction SilentlyContinue |
  Where-Object { $_.Path -and (Get-CimInstance Win32_Process -Filter "ProcessId=$($_.Id)" -ErrorAction SilentlyContinue).CommandLine -match 'dsh' } |
  ForEach-Object { try { Stop-Process -Id $_.Id -Force; Write-Host "  killed $($_.Id)" } catch {} }

Write-Host '== 2. 删程序 =='
$pkg = & npm root -g 2>$null
if ($pkg -and (Test-Path (Join-Path $pkg '@deepseek-ai\dsh'))) {
  Remove-Item (Join-Path $pkg '@deepseek-ai\dsh') -Recurse -Force
  Write-Host '  已删 npm 全局 dsh 包'
}
foreach ($p in @(
  (Join-Path $env:APPDATA 'npm\dsh.cmd'),
  (Join-Path $env:APPDATA 'npm\dsh.ps1'),
  (Join-Path $env:APPDATA 'npm\dsh')
)) {
  if (Test-Path $p) { Remove-Item $p -Force; Write-Host "  已删 $p" }
}

if (-not $KeepData) {
  Write-Host '== 3. 删数据（含会话）=='
  if (Test-Path $DshHome) {
    $sess = (Get-ChildItem $DshHome -Recurse -Directory -Filter 'session-*' -ErrorAction SilentlyContinue).Count
    $size = [math]::Round(((Get-ChildItem $DshHome -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum / 1MB), 1)
    Write-Host "  会话目录 $sess 个，体积 $size MB"
    Remove-Item $DshHome -Recurse -Force
    Write-Host "  已删除 $DshHome"
  } else { Write-Host '  目录不存在，跳过' }
} else {
  Write-Host '== 3. 保留数据 =='
}

Write-Host '== 4. 清安装残留 =='
Get-ChildItem $env:TEMP -Filter 'dsh-install-*' -Directory -ErrorAction SilentlyContinue |
  ForEach-Object { Remove-Item $_.FullName -Recurse -Force; Write-Host "  removed $($_.Name)" }
foreach ($f in @('official-purge.tgz','dsh-exec-0.2.0.tgz','SHA256SUMS.txt','dsh-purge.tgz')) {
  $p = Join-Path $env:TEMP $f
  if (Test-Path $p) { Remove-Item $p -Force; Write-Host "  removed $f" }
}

Write-Host "`n== 验证 =="
Write-Host "  ~/.dsh 存在: $(Test-Path $DshHome)"
Write-Host "  dsh 命令: $(if (Get-Command dsh -ErrorAction SilentlyContinue) { '仍在' } else { '已移除' })"
Write-Host "  3080 监听: $((Get-NetTCPConnection -LocalPort 3080 -State Listen -ErrorAction SilentlyContinue | Measure-Object).Count)"
Write-Host "`n完成。重新部署：git clone <本仓库> && .\install.ps1" -ForegroundColor Green
