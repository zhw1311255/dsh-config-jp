<#
.SYNOPSIS
Windows 本机 DSH 启动与隧道脚本（与 scripts/start-web.sh 对应）

.DESCRIPTION
1) 从 ~/.dsh/.env 加载密钥到当前进程环境，启动 DSH（desktop 或 web profile）
2) 可选拉起本地 3080 正向隧道到远程服务器
3) 打印当前 token URL

.EXAMPLE
.\scripts\start.ps1 -Profile desktop
.\scripts\start.ps1 -RemoteHost <user>@<your-server-ip> -KeyPath "$env:USERPROFILE\.ssh\id_ed25519"
#>
param(
  [ValidateSet('desktop','web')][string]$Profile = 'desktop',
  [string]$DshHome = (Join-Path $env:USERPROFILE '.dsh'),
  [string]$RemoteHost = '',
  [string]$KeyPath = '',
  [int]$LocalPort = 3080,
  [switch]$NoTunnel
)

$ErrorActionPreference = 'Stop'

function Write-Step($n, $msg) { Write-Host "`n[$n/3] $msg" -ForegroundColor Cyan }
function Write-Ok($msg) { Write-Host "      OK  $msg" -ForegroundColor Green }

Write-Host "DSH Windows 启动" -ForegroundColor Cyan

Write-Step 1 '加载密钥'
$envFile = Join-Path $DshHome '.env'
if (-not (Test-Path $envFile)) { Write-Host "      WARN  $envFile 不存在（模型可能无 key）" -ForegroundColor Yellow }
else {
  Get-Content $envFile | Where-Object { $_ -match '^[A-Z0-9_]+=' } | ForEach-Object {
    $line = $_ -replace "`r",''
    $idx = $line.IndexOf('=')
    $k = $line.Substring(0, $idx)
    $v = $line.Substring($idx + 1)
    Set-Item -Path "Env:$k" -Value $v
  }
  Write-Ok "已加载: $((Get-Content $envFile | Where-Object { $_ -match '^[A-Z0-9_]+=' } | ForEach-Object { ($_ -split '=')[0] }) -join ', ')"
}

Write-Step 2 '启动 DSH'
$log = Join-Path $DshHome 'windows.log'
Start-Process -FilePath 'dsh' -ArgumentList @($Profile, '--no-open') `
  -RedirectStandardOutput $log -RedirectStandardError "$log.err" -WindowStyle Hidden -PassThru | Out-Null
Start-Sleep -Seconds 12
$tokLine = Select-String -Path $log -Pattern 'token=[A-Za-z0-9_-]+' -ErrorAction SilentlyContinue | Select-Object -Last 1
if ($tokLine) {
  $tok = ($tokLine.Line -split 'token=')[1].Trim()
  Write-Ok "token = $tok"
} else {
  Write-Host "      WARN  日志里没找到 token，见 $log" -ForegroundColor Yellow
}

Write-Step 3 '可选：拉取远程隧道'
if (-not $NoTunnel -and $RemoteHost -and $KeyPath) {
  $listen = Get-NetTCPConnection -LocalPort $LocalPort -State Listen -ErrorAction SilentlyContinue
  if ($listen) { Write-Host "      端口 $LocalPort 已被占用，跳过隧道" -ForegroundColor Yellow }
  else {
    $argList = @('-N', "-L", "${LocalPort}:127.0.0.1:3080", '-o', 'ExitOnForwardFailure=yes',
                 '-o', 'ServerAliveInterval=30', '-o', 'BatchMode=yes', '-i', $KeyPath, $RemoteHost)
    Start-Process -FilePath 'ssh' -ArgumentList $argList -WindowStyle Hidden -PassThru | Out-Null
    Write-Ok "隧道: 127.0.0.1:$LocalPort -> $RemoteHost`:3080"
  }
} else {
  Write-Host '      未指定 -RemoteHost / -KeyPath，跳过隧道'
}

Write-Host "`n完成" -ForegroundColor Green
if ($tok) { Write-Host "本机打开: http://127.0.0.1:3080/?token=$tok" }
