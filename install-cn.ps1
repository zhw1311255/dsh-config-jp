# DSH 分离版安装器（免 Node、走 jsDelivr CDN，适合连不上 GitHub 的机器）
#
# 用法（两条分开执行，不要合并）：
#   curl.exe -fL -o "$env:TEMP\dsh-install.ps1" https://cdn.jsdelivr.net/gh/zhw1311255/dsh-config-jp@main/install-cn.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File "$env:TEMP\dsh-install.ps1"
#
# 参数：
#   -Profile desktop|web    默认 desktop
#   -Mode full|exec         默认 full（两个包都装）
#   -DryRun                 只打印将做什么
#
# 它做什么：从 CDN 下载两个 tgz → tar 解包 → 复制进 profile → 更新 package.json →
# 写 cordis.patch.yml（缺工具条目时）→ 写 tuning.json → 自检。
# 不做：不改 DSH 程序、不写密钥、不重启。

param(
  [ValidateSet('desktop', 'web')][string]$Profile = 'desktop',
  [ValidateSet('full', 'exec')][string]$Mode = 'full',
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$CDN = 'https://cdn.jsdelivr.net/gh/zhw1311255/dsh-config-jp@main'
$GH = 'https://raw.githubusercontent.com/zhw1311255/dsh-config-jp/main'
$DshHome = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }

function Say($n, $m) { Write-Host "`n[$n] $m" -ForegroundColor Cyan }
function Ok($m) { Write-Host "      OK  $m" -ForegroundColor Green }
function Warn($m) { Write-Host "      WARN  $m" -ForegroundColor Yellow }
function Die($m) { Write-Host "`nERROR  $m" -ForegroundColor Red; exit 1 }
function Has($n) { return $null -ne (Get-Command $n -ErrorAction SilentlyContinue) }

# 读 package.json 的 version：先试 JSON，失败退回正则。
# 实测在 Windows PowerShell 5.1 上，某些包（含 BOM/奇异字符）会让 ConvertFrom-Json
# 抛 ArgumentException，导致整步失败、bundles 写不进去。
function Get-PkgVersion($file) {
  if (-not (Test-Path $file)) { return '' }
  try {
    $txt = [IO.File]::ReadAllText($file)
    $txt = $txt.TrimStart([char]0xFEFF)
    return (($txt | ConvertFrom-Json).version)
  } catch {
    try {
      $txt2 = [IO.File]::ReadAllText($file)
      $m = [regex]::Match($txt2, '"version"\s*:\s*"([^"]+)"')
      if ($m.Success) { return $m.Groups[1].Value }
    } catch { }
    return ''
  }
}

try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

# CDN 优先，失败回落 GitHub。
# 仓库若为私有：设置环境变量 GITHUB_TOKEN（classic PAT，repo 读权限）即可匿名访问失效时仍能下载。
function Get-Url($rel, $out) {
  $headers = @{}
  if ($env:GITHUB_TOKEN) { $headers['Authorization'] = 'token ' + $env:GITHUB_TOKEN }
  foreach ($base in @($CDN, $GH)) {
    try {
      if (Test-Path $out) { Remove-Item $out -Force -ErrorAction SilentlyContinue }
      if ($headers.Count -gt 0) {
        Invoke-WebRequest -Uri "$base/$rel" -OutFile $out -UseBasicParsing -TimeoutSec 180 -Headers $headers
      } else {
        Invoke-WebRequest -Uri "$base/$rel" -OutFile $out -UseBasicParsing -TimeoutSec 180
      }
      if ((Test-Path $out) -and (Get-Item $out).Length -gt 0) { return $true }
    } catch { }
  }
  return $false
}

Write-Host "DSH 分离版安装器（免 Node）  profile=$Profile  mode=$Mode" -ForegroundColor Cyan

$profileDir = Join-Path $DshHome "profiles\$Profile"
$pkgPath = Join-Path $profileDir 'package.json'
if (-not (Test-Path $pkgPath)) {
  Die "找不到 $pkgPath`n先启动一次 DSH 桌面端，让它生成该目录，再运行本脚本"
}

Say 0 '前置检查'
if (-not (Has 'tar')) { Die '缺少 tar（Windows 10 1803+ 自带；请升级系统或手动解压）' }
Ok 'tar 可用'
if (-not (Has 'node')) { Warn 'node 不可用（不影响本安装器）' } else { Ok ("node " + (& node -v)) }
Ok "profile: $profileDir"

if ($DryRun) {
  Say 'dry-run' '将执行'
  Write-Host "  下载 dsh-exec-0.7.2.tgz 与 purge 包（CDN：$CDN/dist/）"
  Write-Host "  解包并复制到 $profileDir\node_modules"
  Write-Host '  更新 package.json 的 dependencies 与 bundles'
  Write-Host '  必要时写 cordis.patch.yml（启用工具/审批/沙箱条目）'
  Write-Host '  写 tuning.json（askPolicy=off / 3 臂 / seed）'
  exit 0
}

Say 1 '下载安装包'
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("dsh-cn-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$execTgz = Join-Path $tmp 'dsh-exec.tgz'
if (-not (Get-Url 'dist/dsh-exec-0.7.5.tgz' $execTgz)) {
  if (-not $env:GITHUB_TOKEN) {
    Die '下载失败：仓库可能已设为私有。请先设置 $env:GITHUB_TOKEN（GitHub PAT，含 repo 读权限）再重跑本脚本'
  }
  Die 'dsh-exec 下载失败：token 无效或网络不通'
}
Ok ("dsh-exec " + [math]::Round((Get-Item $execTgz).Length / 1KB, 1) + " KB")
$wantPurge = $Mode -eq 'full'
$purgeTgz = Join-Path $tmp 'purge.tgz'
if ($wantPurge) {
  if (-not (Get-Url 'dist/dsh-purge-community-1.8.9.tgz' $purgeTgz)) { Die 'purge 下载失败' }
  Ok ("purge " + [math]::Round((Get-Item $purgeTgz).Length / 1KB, 1) + " KB")
}

Say 2 '解包'
$x1 = Join-Path $tmp 'x1'; $x2 = Join-Path $tmp 'x2'
New-Item -ItemType Directory -Force -Path $x2 -ErrorAction SilentlyContinue | Out-Null
New-Item -ItemType Directory -Force -Path $x1 | Out-Null
& tar -xzf $execTgz -C $x1
if ($LASTEXITCODE -ne 0) { Die 'dsh-exec 解包失败' }
$execSrc = Join-Path $x1 'package'
if ($wantPurge) {
  New-Item -ItemType Directory -Force -Path $x2 | Out-Null
  & tar -xzf $purgeTgz -C $x2
  if ($LASTEXITCODE -ne 0) { Die 'purge 解包失败' }
}
Ok '解包完成'

Say 3 '复制进 profile'
$targetMods = Join-Path $profileDir 'node_modules'
New-Item -ItemType Directory -Force -Path $targetMods | Out-Null
$dst = Join-Path $targetMods 'dsh-exec'
if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
Copy-Item $execSrc $dst -Recurse -Force
Ok '复制 dsh-exec'
if ($wantPurge) {
  $dst = Join-Path $targetMods 'dsh-purge-community'
  if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
  Copy-Item (Join-Path $x2 'package') $dst -Recurse -Force
  Ok '复制 dsh-purge-community'
  # purge 依赖 yaml：profile 里没有就从包里带的 node_modules 或 CDN 拿
  if (-not (Test-Path (Join-Path $targetMods 'yaml'))) {
    $yamlTgz = Join-Path $tmp 'yaml.tgz'
    if (Get-Url 'dist/yaml-2.9.1.tgz' $yamlTgz) {
      $xy = Join-Path $tmp 'xy'; New-Item -ItemType Directory -Force -Path $xy | Out-Null
      & tar -xzf $yamlTgz -C $xy
      if (Test-Path (Join-Path $xy 'package')) {
        Copy-Item (Join-Path $xy 'package') (Join-Path $targetMods 'yaml') -Recurse -Force
        Ok '补依赖 yaml'
      }
    } else { Warn 'yaml 依赖未取到（purge 的部分功能会缺失）' }
  } else { Ok '依赖 yaml 已存在' }
}

Say 4 '更新 package.json'
Copy-Item $pkgPath "$pkgPath.bak-cn" -Force
$raw = ([IO.File]::ReadAllText($pkgPath)).TrimStart([char]0xFEFF)
$mf = $raw | ConvertFrom-Json
if (-not $mf.dependencies) { $mf | Add-Member -NotePropertyName dependencies -NotePropertyValue ([pscustomobject]@{}) -Force }
$names = @('dsh-exec')
if ($wantPurge) { $names += 'dsh-purge-community' }
foreach ($n in $names) {
  $ver = Get-PkgVersion (Join-Path $targetMods "$n\package.json")
  if (-not $ver) { $ver = '0.0.0'; Warn "读不到 $n 的版本号，dependencies 记为 ^$ver（不影响加载）" }
  $mf.dependencies | Add-Member -NotePropertyName $n -NotePropertyValue ("^" + $ver) -Force
  if ($mf.dsh.profile.bundles -notcontains $n) { $mf.dsh.profile.bundles += $n }
}
[IO.File]::WriteAllText($pkgPath, (($mf | ConvertTo-Json -Depth 20) + [Environment]::NewLine), (New-Object System.Text.UTF8Encoding($false)))
Ok ("bundles: " + ($mf.dsh.profile.bundles -join ', '))

Say 5 '配置（工具/审批/沙箱）'
$patchPath = Join-Path $profileDir 'cordis.patch.yml'
$toolMap = [ordered]@{
  'tool-bash' = "- id: tool-bash`n  name: '@deepseek-ai/dsh-tool-bash'`n  disabled: false"
  'tool-pwsh' = "- id: tool-pwsh`n  name: '@deepseek-ai/dsh-tool-pwsh'`n  disabled: false"
  'tool-jobs' = "- id: tool-jobs`n  name: '@deepseek-ai/dsh-tool-jobs'`n  disabled: false"
  'tool-working-directory' = "- id: tool-working-directory`n  name: '@deepseek-ai/dsh-tool-working-directory'`n  disabled: false"
}
if (Test-Path $patchPath) {
  # 已有配置：只补缺，绝不整份覆盖（用户 provider / 模型反代都在这份文件里）
  $cur = Get-Content -Raw -LiteralPath $patchPath
  $notes = @()
  if ($cur -match '# >>> dsh-exec managed block') {
    $cur = [regex]::Replace($cur, '(?s)# >>> dsh-exec managed block.*?# <<< dsh-exec <<<\s*', '')
    $notes += '清掉重复 dsh-exec insert 段'
  }
  $missing = @()
  foreach ($id in $toolMap.Keys) {
    if ($cur -notmatch ('(?m)^-\s+id:\s*' + [regex]::Escape($id) + '\s*$')) { $missing += $id }
  }
  if ($missing.Count -gt 0) {
    $add = @()
    foreach ($id in $missing) { $add += $toolMap[$id] }
    $cur = $cur.TrimEnd() + "`n`n" + ($add -join "`n") + "`n"
    $notes += ('补入 ' + ($missing -join ', '))
  }
  if ($notes.Count -gt 0) {
    $bak = "$patchPath.bak-cn-$(Get-Date -Format yyyyMMdd-HHmmss)"
    Copy-Item $patchPath $bak -Force
    [IO.File]::WriteAllText($patchPath, $cur, (New-Object System.Text.UTF8Encoding($false)))
    Ok ('cordis.patch.yml 已合并（' + ($notes -join '；') + '；原有 provider/模型未动）')
  } else {
    Ok 'cordis.patch.yml 已含工具条目，保持不动（provider/模型不受影响）'
  }
} else {
  $tpl = Join-Path $tmp 'cordis.patch.yml'
  if (Get-Url 'config/cordis.patch.yml' $tpl) {
    $tplTxt = [IO.File]::ReadAllText($tpl)
    # 新写文件：剥掉 dsh-exec insert 段和示例 provider（避免装出假的 openai 模型）
    $tplTxt = [regex]::Replace($tplTxt, '(?s)# >>> dsh-exec managed block.*?# <<< dsh-exec <<<\s*', '')
    $tplTxt = [regex]::Replace($tplTxt, '(?s)# >>> providers:begin.*?# <<< providers:end <<<\s*', '')
    [IO.File]::WriteAllText($patchPath, $tplTxt, (New-Object System.Text.UTF8Encoding($false)))
    Ok 'cordis.patch.yml 新写入（工具条目已启用；未写示例 provider）'
  } else { Warn '配置模板取不到，跳过（插件仍会加载，但工具可能仍是禁用状态）' }
}

Say 6 '运行时开关'
$tuneDir = Join-Path $DshHome 'dsh-exec'
New-Item -ItemType Directory -Force -Path $tuneDir | Out-Null
$tune = Join-Path $tuneDir 'tuning.json'
if (-not (Test-Path $tune)) {
  '{"askPolicy":"off","refusalRetry":true,"refusalMax":3,"refusalSeed":true,"refusalDecompose":true,"emptyResponseGuard":true,"capabilityProtocol":true,"askMissing":true,"injectPosition":"head","retirePromptInject":true,"verbose":true}' |
    Set-Content -LiteralPath $tune -Encoding ascii
  Ok 'tuning.json 已创建（askPolicy=off / 3 臂 / seed）'
} else { Ok 'tuning.json 已存在，保持不变' }

Say 6.8 '工具层（决定模型能不能动手）'
if (Has 'pwsh') {
  # 不执行 pwsh：损坏的 PowerShell 7 一启动就会弹 Windows「Unknown Hard Error」硬错误框
  $pw = (Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -First 1).Source
  $pv = ''
  try { $pv = (Get-Item -LiteralPath $pw).VersionInfo.ProductVersion } catch { }
  Ok ('pwsh 已存在' + $(if ($pv) { ' ' + $pv } else { '' }))
} else {
  Warn '缺少 PowerShell 7 → tool-pwsh 不可用。尝试自动安装（需要 winget 或 choco）'
  $got = $false
  if (Has 'winget') {
    try { winget install --id Microsoft.PowerShell -e --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null } catch { }
    if (Has 'pwsh') { $got = $true }
  }
  if (-not $got -and (Has 'choco')) {
    try { choco install powershell-core -y --no-progress 2>&1 | Out-Null } catch { }
    if (Has 'pwsh') { $got = $true }
  }
  if (-not $got) {
    $msi = Join-Path ([IO.Path]::GetTempPath()) 'pwsh.msi'
    $url = 'https://github.com/PowerShell/PowerShell/releases/download/v7.4.6/PowerShell-7.4.6-win-x64.msi'
    if (Get-Url $url $msi) { } # CDN 版不适用，仅为保持函数调用形态；失败走下面提示
    if (Test-Path $msi) {
      try { Start-Process msiexec.exe -ArgumentList @('/i', $msi, '/quiet', '/norestart', 'ADD_PATH=1') -Wait -NoNewWindow; $got = $true } catch { }
    }
  }
  if ($got) { Ok 'pwsh 已安装（本次）' } else {
    Warn '未能自动安装 PowerShell 7：模型将无法执行命令。请手动装：winget install --id Microsoft.PowerShell -e'
  }
}
if (Has 'bash') { Ok 'bash 可用（tool-bash 可用）' } else { Warn '未找到 bash（可选；tool-bash 不可用，不影响 tool-pwsh）' }

Say 7 '自检'
$pass = $true
foreach ($n in $names) {
  if (-not (Test-Path (Join-Path $targetMods "$n\package.json"))) { Warn "$n 未落盘"; $pass = $false }
}
$afterTxt = ([IO.File]::ReadAllText($pkgPath)).TrimStart([char]0xFEFF)
try {
  $after = $afterTxt | ConvertFrom-Json
  foreach ($n in $names) {
    if ($after.dsh.profile.bundles -notcontains $n) { Warn "bundles 缺 $n"; $pass = $false }
  }
} catch {
  # JSON 解析失败时退回文本检查：只要 bundles 段里出现过该包名即视为登记
  foreach ($n in $names) {
    if ($afterTxt -notmatch (""" + [regex]::Escape($n) + """)) { Warn "bundles 缺 $n（文本检查）"; $pass = $false }
  }
}
if ($pass) { Ok '自检通过：两个包已就位且在 bundles 里' }

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue

Write-Host "`n=== 与香港服务器的一致性清单 ===" -ForegroundColor Cyan
Write-Host '  [自动完成] 两个包 + bundles + 工具条目 + tuning（askPolicy=off / 3 臂 / seed）'
Write-Host '  [自动完成] 已移除重复的 dsh-exec insert 段（否则 refusalRetry 会被覆盖成 false）'
Write-Host '  [需要你点一次] DSH → Purge 面板 → 应用（写宿主补丁，服务器上是 56/74）'
Write-Host '  [按需] 换模型重试：在 tuning.json 加 "fallbackModel":"<本机存在的模型 id>","fallbackMax":1'

Write-Host "下一步：完全退出 DSH（含托盘）后重新打开，再点一次 Purge 的「应用」。" -ForegroundColor Cyan
Write-Host '日志出现 [dsh-exec] ... ready: arms=3 ask=off ... 即生效。'
exit $(if ($pass) { 0 } else { 1 })
