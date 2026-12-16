param(
  [ValidateSet('install','status','apply','revert')][string]$Action = 'status',
  [ValidateSet('desktop','web')][string]$Profile = 'desktop',
  [string]$DshHome = (Join-Path $env:USERPROFILE '.dsh')
)

$ErrorActionPreference = 'Stop'
# 单独部署 / 检查 dsh-purge-community 官方 1.8.9
# 用法:
#   .\purge.ps1 install [profile]
#   .\purge.ps1 status  [profile]
#   .\purge.ps1 apply   [profile]
#   .\purge.ps1 revert  [profile]

$Version = '1.8.9'
$Url = "https://github.com/kingcharleslzy-ai/dsh-purge/releases/download/v$Version/dsh-purge-community-$Version.tgz"
$Expect = '840a7c00930c28de244f9a1dd3fad1bb5b1093437928e7856e6eebe11ca309fb'
$PurgeDir = Join-Path $DshHome "profiles\$Profile\node_modules\dsh-purge-community"
$Cli = Join-Path $PurgeDir 'bin\dsh-purge.js'

switch ($Action) {
  'install' {
    Write-Host "下载 purge $Version ..." -ForegroundColor Cyan
    $tmp = Join-Path $env:TEMP 'dsh-purge.tgz'
    Invoke-WebRequest -Uri $Url -OutFile $tmp -UseBasicParsing
    $actual = (Get-FileHash $tmp -Algorithm SHA256).Hash.ToLower()
    Write-Host "  SHA256: $actual"
    if ($actual -ne $Expect) { throw "校验失败" }
    Write-Host "  校验通过" -ForegroundColor Green
    dsh plugin --profile $Profile add $tmp
    Write-Host "  安装完成（重启 DSH 加载；补丁需单独 apply）" -ForegroundColor Green
  }
  'status' {
    if (-not (Test-Path $Cli)) { throw "purge 未安装" }
    node $Cli selfcheck
  }
  'apply' {
    if (-not (Test-Path $Cli)) { throw "purge 未安装" }
    node $Cli selfcheck --apply
    Write-Host "  补丁已写入宿主文件，重启 DSH 后生效" -ForegroundColor Green
  }
  'revert' {
    if (-not (Test-Path $Cli)) { throw "purge 未安装" }
    node $Cli revert
    Write-Host "  宿主补丁已回滚，重启 DSH 后生效" -ForegroundColor Green
  }
}
