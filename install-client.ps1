param(
  [ValidateSet('desktop','web')][string]$Profile = 'desktop',
  [string]$DshHome = $(if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }),
  [string]$PurgeTgz = '',
  [string]$ExecTgz = '',
  [string]$ExecSha = '',
  [string]$PurgeSha = '',
  [string]$Ref = 'main',
  [string]$Repo = 'zhw1311255/dsh-config-jp'
)

# 桌面客户端专用的安装路径：不需要 dsh 命令行。
#
# 为什么需要它：DSH 桌面客户端（DeepSeek.exe）只有图形界面，没有 `dsh` 可执行文件，
# 所以 `dsh plugin add` 这条路在纯客户端机器上走不通。本脚本改用：
#   npm 在临时目录装好两个包（顺带解决 purge 的 yaml 依赖）
#   → 把包复制进 profile 的 node_modules
#   → 更新 package.json 的 dependencies 与 bundles
#   → 合并 cordis.patch.yml
#   → 写 tuning.json
# 全程不执行 pnpm、不触碰客户端安装目录。

$ErrorActionPreference = 'Stop'

# 仓库根目录：用 scriptblock 执行时 $Root 为空字符串，必须兜底
#   1) get.ps1 传入的 $env:DSH_INSTALL_ROOT
#   2) 本文件自身路径
#   3) 当前工作目录
if ($env:DSH_INSTALL_ROOT) { $Root = $env:DSH_INSTALL_ROOT }
elseif ($Root) { $Root = $Root }
else { $Root = (Get-Location).Path }
function Say($n, $m) { Write-Host "`n[$n] $m" -ForegroundColor Cyan }
function Ok($m) { Write-Host "      OK  $m" -ForegroundColor Green }
function Warn($m) { Write-Host "      WARN  $m" -ForegroundColor Yellow }
function Die($m) { Write-Host "`nERROR  $m" -ForegroundColor Red; exit 1 }
function Sha256Of($p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower() }
function Has($n) { return $null -ne (Get-Command $n -ErrorAction SilentlyContinue) }

Write-Host "DSH 客户端安装（无需 dsh 命令行）  profile=$Profile  DSH_HOME=$DshHome"

$profileDir = Join-Path $DshHome "profiles\$Profile"
if (-not (Test-Path $profileDir)) {
  Die "找不到客户端 profile：$profileDir`n先启动一次 DSH 桌面端，让它生成这个目录，然后再运行本脚本"
}
$pkgPath = Join-Path $profileDir 'package.json'
if (-not (Test-Path $pkgPath)) { Die "找不到 $pkgPath" }

Say 0 '前置检查'
if (-not (Has 'node')) { Die 'node 不在 PATH：请先安装 Node.js 18+' }
Ok ("node " + (& node -v))
if (-not (Has 'npm')) { Die 'npm 不在 PATH（通常随 Node 一起安装）' }
Ok ("npm " + ((& npm -v) -join ''))

Say 0.5 '准备安装包（缺就下载）'
# 版本与校验值以 install.sh 为单一事实源；拿不到就退回内置默认值
$execName = 'dsh-exec-0.7.3.tgz'
$execShaExpected = 'ff44734aabb0f7ca9fcb642aab138e856037701fa172476af3d922ff6058e275'
$purgeUrl = 'https://github.com/kingcharleslzy-ai/dsh-purge/releases/download/v1.7.26/dsh-purge-community-1.7.26.tgz'
$tag = 'v1.9.3'
$localSh = Join-Path $Root 'install.sh'
if (Test-Path $localSh) {
  $shText = Get-Content -Raw -LiteralPath $localSh
  $m1 = [regex]::Match($shText, 'TAG="\$\{TAG:-(.+?)\}"'); if ($m1.Success) { $tag = $m1.Groups[1].Value }
  $m2 = [regex]::Match($shText, 'EXEC_NAME="(.+?)"'); if ($m2.Success) { $execName = $m2.Groups[1].Value }
  $m3 = [regex]::Match($shText, 'EXEC_SHA="(.+?)"'); if ($m3.Success) { $execShaExpected = $m3.Groups[1].Value }
  $m4 = [regex]::Match($shText, 'PURGE_URL="(.+?)"'); if ($m4.Success) { $purgeUrl = $m4.Groups[1].Value }
}
if (-not $ExecSha) { $ExecSha = $execShaExpected }

$dlDir = Join-Path ([IO.Path]::GetTempPath()) ('dsh-client-dl-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $dlDir | Out-Null
function Get-File($uri, $out, $tries = 3) {
  for ($i = 1; $i -le $tries; $i++) {
    try {
      if (Test-Path $out) { Remove-Item $out -Force -ErrorAction SilentlyContinue }
      Invoke-WebRequest -Uri $uri -OutFile $out -UseBasicParsing -TimeoutSec 300
      if ((Test-Path $out) -and ((Get-Item $out).Length -gt 0)) { return $true }
    } catch { if ($i -lt $tries) { Start-Sleep -Seconds (2 * $i) } }
  }
  return $false
}
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

if (-not $ExecTgz) {
  $ExecTgz = Join-Path $dlDir $execName
  if (-not (Get-File "https://github.com/$Repo/releases/download/$tag/$execName" $ExecTgz)) { Die 'dsh-exec 下载失败（重试 3 次）' }
  Ok "dsh-exec 已下载 $execName"
}
if (-not $PurgeTgz) {
  $PurgeTgz = Join-Path $dlDir 'dsh-purge-community.tgz'
  if (-not (Get-File $purgeUrl $PurgeTgz)) { Die 'purge 下载失败（重试 3 次）' }
  Ok 'purge 已下载'
}

Say 1 '校验安装包'
$h = Sha256Of $ExecTgz
if ($h -ne $ExecSha.ToLower()) { Die "dsh-exec SHA256 不匹配：$h" }
Ok 'dsh-exec 校验通过'
if ($PurgeSha) {
  $ph = Sha256Of $PurgeTgz
  if ($ph -ne $PurgeSha.ToLower()) { Die "purge SHA256 不匹配：$ph" }
  Ok 'purge 校验通过'
}

Say 2 '在临时目录安装（解决 yaml 依赖）'
$stage = Join-Path ([IO.Path]::GetTempPath()) ("dsh-client-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Push-Location $stage
try {
  & npm install $PurgeTgz $ExecTgz --no-save --no-audit --no-fund --loglevel=error | Out-Null
  if ($LASTEXITCODE -ne 0) { Die 'npm install 失败（检查网络或代理）' }
} finally { Pop-Location }
$stageMods = Join-Path $stage 'node_modules'
foreach ($n in @('dsh-purge-community', 'dsh-exec')) {
  if (-not (Test-Path (Join-Path $stageMods "$n\package.json"))) { Die "临时目录里没有 $n" }
}
Ok '两个包已在临时目录装好'

Say 3 '复制进客户端 profile'
$targetMods = Join-Path $profileDir 'node_modules'
New-Item -ItemType Directory -Force -Path $targetMods | Out-Null
foreach ($n in @('dsh-purge-community', 'dsh-exec')) {
  $dst = Join-Path $targetMods $n
  if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
  Copy-Item (Join-Path $stageMods $n) $dst -Recurse -Force
  Ok "复制 $n"
}
# 依赖：只补 profile 里缺的，不动已有的
Get-ChildItem $stageMods -Directory | Where-Object { $_.Name -notin @('dsh-purge-community', 'dsh-exec') -and $_.Name -notlike '.*' } | ForEach-Object {
  $dst = Join-Path $targetMods $_.Name
  if (-not (Test-Path $dst)) {
    Copy-Item $_.FullName $dst -Recurse -Force
    Ok ("补依赖 " + $_.Name)
  }
}

Say 4 '更新 package.json（dependencies + bundles）'
$bak = "$pkgPath.bak-clientinstall-" + (Get-Date -Format yyyyMMdd-HHmmss)
Copy-Item $pkgPath $bak -Force
$raw = ([IO.File]::ReadAllText($pkgPath)).TrimStart([char]0xFEFF)
$mf = $raw | ConvertFrom-Json
if (-not $mf.dependencies) { $mf | Add-Member -NotePropertyName dependencies -NotePropertyValue ([pscustomobject]@{}) -Force }
foreach ($n in @('dsh-purge-community', 'dsh-exec')) {
  $ver = ((Get-Content -Raw -LiteralPath (Join-Path $targetMods "$n\package.json")) | ConvertFrom-Json).version
  $mf.dependencies | Add-Member -NotePropertyName $n -NotePropertyValue ("^" + $ver) -Force
}
foreach ($b in @('dsh-purge-community', 'dsh-exec')) {
  if ($mf.dsh.profile.bundles -notcontains $b) { $mf.dsh.profile.bundles += $b }
}
$json = ($mf | ConvertTo-Json -Depth 20)
[IO.File]::WriteAllText($pkgPath, $json + [Environment]::NewLine, (New-Object System.Text.UTF8Encoding($false)))
Ok ("bundles: " + (($mf.dsh.profile.bundles | ForEach-Object { $_ }) -join ", "))

Say 5 '合并配置'
$patchPath = Join-Path $profileDir 'cordis.patch.yml'
$template = Join-Path $Root 'config\cordis.patch.yml'
$mergeConfig = Join-Path $Root 'scripts\merge-config.mjs'
if ((Test-Path $mergeConfig) -and (Test-Path $template)) {
  if (Test-Path $patchPath) {
    Copy-Item $patchPath "$patchPath.bak-clientinstall-$(Get-Date -Format yyyyMMdd-HHmmss)" -Force
  }
  & node $mergeConfig --template $template --target $patchPath --no-insert
  if ($LASTEXITCODE -ne 0) { Die '配置合并失败' }
  Ok 'cordis.patch.yml 已合并（保留已有 provider）'
} else {
  Warn '缺少 config/cordis.patch.yml 或 scripts/merge-config.mjs → 跳过配置合并（插件仍会加载）'
}

Say 6 '写运行时开关'
$tuneDir = Join-Path $DshHome 'dsh-exec'
New-Item -ItemType Directory -Force -Path $tuneDir | Out-Null
$tune = Join-Path $tuneDir 'tuning.json'
# 与服务器版本保持同一取向：不反问、3 臂重建、seed、空响应守卫、注入置顶
$tuneObj = [ordered]@{
  askPolicy = "off"
  refusalRetry = $true
  refusalMax = 3
  refusalSeed = $true
  refusalDecompose = $true
  emptyResponseGuard = $true
  capabilityProtocol = $true
  injectPosition = "head"
  retirePromptInject = $true
  verbose = $true
}
if (-not (Test-Path $tune)) {
  ($tuneObj | ConvertTo-Json) | Set-Content -LiteralPath $tune -Encoding ascii
  Ok 'tuning.json 已创建（askPolicy=off / 3 臂 / seed / 空响应守卫）'
} else {
  # 已存在则不覆盖用户配置，只提示差异
  try {
    $cur = Get-Content -Raw -LiteralPath $tune | ConvertFrom-Json
    Ok ('tuning.json 已存在，保持不变（askPolicy=' + $cur.askPolicy + ', refusalMax=' + $cur.refusalMax + '）')
  } catch { Warn 'tuning.json 已存在但解析失败，保持不动' }
}

Say 6.5 '宿主补丁（可选，与服务器版对齐）'
$purgeBin = Join-Path $targetMods 'dsh-purge-community\bin\dsh-purge.js'
if (Test-Path $purgeBin) {
  Warn '将尝试应用 purge 的宿主补丁（会改动 DSH 程序文件，自动备份，可回滚）'
  try {
    & node $purgeBin apply 2>&1 | Select-Object -Last 6 | ForEach-Object { Write-Host ('        ' + $_) }
    if ($LASTEXITCODE -eq 0) { Ok '宿主补丁已应用（备份在 ~/.dsh/dsh-purge-community/backups）' }
    else { Warn '宿主补丁未完全应用：可在 DSH 面板或 dsh-purge apply 里重试' }
  } catch { Warn ('宿主补丁跳过: ' + $_.Exception.Message) }
} else { Warn '找不到 purge 的 bin，跳过宿主补丁（插件本身不受影响）' }

Say 7 '自检'
$ok = $true
foreach ($n in @('dsh-purge-community', 'dsh-exec')) {
  if (-not (Test-Path (Join-Path $targetMods "$n\package.json"))) { Warn "$n 未落盘"; $ok = $false }
}
$mf2 = ([IO.File]::ReadAllText($pkgPath)).TrimStart([char]0xFEFF) | ConvertFrom-Json
foreach ($b in @('dsh-purge-community', 'dsh-exec')) {
  if ($mf2.dsh.profile.bundles -notcontains $b) { Warn "bundles 缺 $b"; $ok = $false }
}
if ($ok) { Ok '自检通过：两个包已就位且在 bundles 里' } else { Warn '自检未通过，见上面提示' }

Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue

Write-Host "`n下一步：" -ForegroundColor Cyan
Write-Host '  1) 完全退出 DSH 桌面端（托盘图标也要退出），再重新打开'
Write-Host '  2) 重开后，日志或状态页应出现 [dsh-exec] ... ready: arms=3 ...'
Write-Host '  3) 备用包（旧配置）: 上面生成的 *.bak-clientinstall-* 文件'
exit 0
