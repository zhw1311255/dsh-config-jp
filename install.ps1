# 一键部署 dsh-config-jp 到本机（官方 purge + 独立 dsh-exec）
#
# 用法:
#   .\install.ps1                        # 默认 profile=desktop
#   .\install.ps1 -Profile web           # CLI/Web 用户
#
# 做的事：检查依赖 → 下载两个包并校验 SHA256 → dsh plugin add → 恢复配置
#        → 退役 purge 的 prompt-inject → 打印下一步
# 不做：不写密钥、不自动 apply 宿主补丁、不启动服务、不重启。
param(
  [ValidateSet('desktop','web')][string]$Profile = 'desktop',
  # 默认 ~/.dsh；%USERPROFILE% 在非 Windows 上可能为空，故兜底到 $HOME
  # 优先级：显式 -DshHome > $env:DSH_HOME > ~/.dsh
  # 必须认 DSH_HOME，否则 `dsh plugin add` 把包装到 DSH_HOME、而配置写到 ~/.dsh，两边错位
  [string]$DshHome = $(if ($env:DSH_HOME) { $env:DSH_HOME } elseif ($env:USERPROFILE) { Join-Path $env:USERPROFILE '.dsh' } else { Join-Path $HOME '.dsh' }),
  [string]$Tag = 'v1.9.6',
  [string]$DshVersion = '0.2.1-rc.5'
)

$ErrorActionPreference = 'Stop'

# ---- Windows 10 加固：默认可能没开 TLS 1.2 → 下载直接失败 ----
try {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]::Tls11
} catch { }

# 刷新 PATH：npm -g 装完、MSI 装完都需要重新读取机器/用户 PATH 才能找到新命令
function Refresh-Path {
  $m = [Environment]::GetEnvironmentVariable('Path', 'Machine')
  $u = [Environment]::GetEnvironmentVariable('Path', 'User')
  $env:PATH = (@($m, $u) | Where-Object { $_ }) -join ';'
}

# 带重试的下载：网络抖动是 Windows 上最常见的失败原因
function Get-File($uri, $out, $tries = 3) {
  for ($i = 1; $i -le $tries; $i++) {
    try {
      if (Test-Path $out) { Remove-Item $out -Force -ErrorAction SilentlyContinue }
      Invoke-WebRequest -Uri $uri -OutFile $out -UseBasicParsing -TimeoutSec 300
      if ((Test-Path $out) -and ((Get-Item $out).Length -gt 0)) { return $true }
    } catch {
      if ($i -eq $tries) { Write-Host ('      下载失败（第 ' + $i + ' 次）：' + $_.Exception.Message) -ForegroundColor DarkYellow }
      else { Start-Sleep -Seconds (2 * $i) }
    }
  }
  return $false
}

# 安装 PowerShell 7 的三档兜底：winget → choco → 官方 MSI（Win10 常常没有 winget）
function Install-Pwsh {
  if (Has 'winget') {
    try { winget install --id Microsoft.PowerShell -e --silent --accept-package-agreements --accept-source-agreements 2>&1 | Out-Null } catch { }
    Refresh-Path; if (Has 'pwsh') { return $true }
  }
  if (Has 'choco') {
    try { choco install powershell-core -y --no-progress 2>&1 | Out-Null } catch { }
    Refresh-Path; if (Has 'pwsh') { return $true }
  }
  # 工具层在下载步骤之前执行，此时 $tmp 还没创建，必须自带临时路径
  $msi = Join-Path ([IO.Path]::GetTempPath()) 'pwsh.msi'
  $url = 'https://github.com/PowerShell/PowerShell/releases/download/v7.4.6/PowerShell-7.4.6-win-x64.msi'
  if (Get-File $url $msi 2) {
    try {
      Start-Process msiexec.exe -ArgumentList @('/i', $msi, '/quiet', '/norestart', 'ADD_PATH=1', 'ENABLE_PSREMOTING=0') -Wait -NoNewWindow
      Refresh-Path
      if (Has 'pwsh') { return $true }
    } catch { }
  }
  foreach ($c in @("$env:ProgramFiles\PowerShell\7\pwsh.exe", "$env:LOCALAPPDATA\Microsoft\WindowsApps\pwsh.exe")) {
    if (Test-Path $c) { $env:PATH = (Split-Path $c) + ';' + $env:PATH; if (Has 'pwsh') { return $true } }
  }
  return $false
}

$Repo      = 'zhw1311255/dsh-config-jp'
$PurgeUrl  = 'https://github.com/kingcharleslzy-ai/dsh-purge/releases/download/v1.8.9/dsh-purge-community-1.8.9.tgz'
$PurgeSha  = '840a7c00930c28de244f9a1dd3fad1bb5b1093437928e7856e6eebe11ca309fb'
$ExecName = 'dsh-exec-0.7.5.tgz'
$ExecSha = '4b4cc3c5b45e1d78d716ff7ce76e6877a9c87800384d4c2005d41a450ba624da'

function Say($n, $m)  { Write-Host "`n[$n] $m" -ForegroundColor Cyan }
function Ok($m)       { Write-Host "      OK  $m" -ForegroundColor Green }
function Warn($m)     { Write-Host "      WARN  $m" -ForegroundColor Yellow }
function Die($m)      { Write-Host "`nERROR  $m" -ForegroundColor Red; exit 1 }

# 根目录来源，按可靠性排序：
#   1) 外部显式指定（get.ps1 用 scriptblock 执行本文件时 $MyInvocation 为空，靠这个）
#   2) 本文件路径（正常 powershell -File 调用时可用）
#   3) 当前工作目录（最后兜底）
if ($env:DSH_INSTALL_ROOT) {
  $Root = $env:DSH_INSTALL_ROOT
} elseif ($MyInvocation.MyCommand.Path) {
  $Root = Split-Path -Parent $MyInvocation.MyCommand.Path
} else {
  $Root = (Get-Location).Path
}
Set-Location $Root

Write-Host 'DSH 一键部署（分离版：官方 purge + 独立 dsh-exec）' -ForegroundColor Cyan
Write-Host "  DSH_HOME = $DshHome"
Write-Host "  profile  = $Profile"

Say 0 '补齐依赖（干净机器也能跑）'
if (-not (Get-Command node -ErrorAction SilentlyContinue)) { Die '需要 Node ≥18（https://nodejs.org）' }
if (-not (Get-Command npm  -ErrorAction SilentlyContinue)) { Die '需要 npm（随 Node 安装）' }

if (-not (Get-Command pnpm -ErrorAction SilentlyContinue)) {
  Write-Host '  安装 pnpm ...'
  npm i -g pnpm --no-fund --no-audit | Out-Null
  Refresh-Path
  if ($LASTEXITCODE -ne 0) { Die 'pnpm 安装失败' }
  # npm 全局 bin 可能不在当前会话 PATH
  $npmBin = Join-Path (Split-Path (Get-Command npm).Source -Parent) ''
  if ($env:Path -notlike "*$npmBin*") { $env:Path = "$npmBin;$env:Path" }
  Ok "pnpm $(& pnpm -v)"
} else {
  Ok "pnpm 已存在 ($(& pnpm -v))"
}

if (-not (Get-Command dsh -ErrorAction SilentlyContinue)) {
  Write-Host "  安装 DSH $DshVersion ..."
  $dshTgz = Join-Path $env:TEMP "dsh-$DshVersion.tgz"
  if (-not (Get-File "https://registry.npmjs.org/@deepseek-ai/dsh/-/dsh-$DshVersion.tgz" $dshTgz)) { Die 'DSH 下载失败（重试 3 次）' }
  npm i -g $dshTgz --no-fund --no-audit | Out-Null
  Refresh-Path
  if ($LASTEXITCODE -ne 0) { Die 'DSH 安装失败' }
  Ok "dsh $(& dsh --version 2>$null | Select-Object -Last 1)"
} else {
  Ok "dsh 已存在 ($(& dsh --version 2>$null | Select-Object -Last 1))"
}

# ---- 工具层：模型能不能真正执行命令，取决于这里 ----
# 宿主 tool-pwsh 调用 `pwsh -Command`（PowerShell 7），tool-bash 调用 `bash`。
# 干净 Windows 通常两者都没有 → 插件装上了但模型无法动手续命令，必须在这里补齐。
function Has($n) { return $null -ne (Get-Command $n -ErrorAction SilentlyContinue) }
function PwshVer() {
  # 不执行 pwsh：损坏的 PowerShell 7 启动会弹 Windows「Unknown Hard Error」硬错误框
  try {
    $pw = (Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if ($pw) { return (Get-Item -LiteralPath $pw).VersionInfo.ProductVersion }
  } catch { }
  return '?'
}

Say '0.5' '工具层（模型能否执行命令）'
if (Has 'pwsh') {
  Ok "pwsh $(PwshVer)"
} else {
  Warn '缺少 PowerShell 7 → tool-pwsh 不可用，尝试自动安装（需要 winget 或 choco）'
  $got = $false
  $got = Install-Pwsh
  if (-not $got -and (Has 'choco')) {
    try { choco install powershell-core -y --no-progress 2>&1 | Out-Null } catch { }
    if (Has 'pwsh') { $got = $true }
  }
  if (-not $got) {
    # 安装器常常已经落盘，只是当前会话 PATH 还没刷新
    foreach ($c in @("$env:ProgramFiles\PowerShell\7\pwsh.exe", "$env:LOCALAPPDATA\Microsoft\WindowsApps\pwsh.exe")) {
      if (Test-Path $c) { $env:PATH = (Split-Path $c) + ';' + $env:PATH; break }
    }
    if (Has 'pwsh') { $got = $true }
  }
  if ($got) {
    Ok "pwsh $(PwshVer)（本次自动安装）"
  } else {
    Warn '自动安装失败：模型将无法执行命令。请手动安装后重跑本脚本：'
    Write-Host '        winget install --id Microsoft.PowerShell -e'
    Write-Host '        https://aka.ms/powershell-release?tag=stable'
  }
}

if (Has 'bash') {
  Ok 'bash 可用（tool-bash 可用）'
} else {
  Warn '未找到 bash（tool-bash 不可用；不影响 tool-pwsh）：winget install --id Git.Git -e 后重开终端'
}

Say 1 '下载两个包'
# 临时目录：Windows 用 %TEMP%；其它平台 $env:TEMP 可能为 null，退到 .NET 的 GetTempPath()
$tmpBase = if ($env:TEMP) { $env:TEMP } elseif ($env:TMPDIR) { $env:TMPDIR } else { [System.IO.Path]::GetTempPath() }
$tmp = Join-Path $tmpBase ("dsh-install-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

Write-Host '  purge: 官方 GitHub Release'
$purgeTgz = Join-Path $tmp 'purge.tgz'
if (-not (Get-File $PurgeUrl $purgeTgz)) { Die 'purge 下载失败（重试 3 次）' }
$actual = (Get-FileHash $purgeTgz -Algorithm SHA256).Hash.ToLower()
if ($actual -ne $PurgeSha) { Die "purge SHA256 不匹配: $actual" }
Ok 'purge 校验通过'

Write-Host '  dsh-exec: 本仓库 Release（私有仓库需 gh 已登录）'
$execTgz = Join-Path $tmp $ExecName
$ghOk = $false
if (Get-Command gh -ErrorAction SilentlyContinue) {
  gh auth status *> $null
  if ($LASTEXITCODE -eq 0) { $ghOk = $true }
}
if ($ghOk) {
  gh release download $Tag --repo $Repo --pattern $ExecName --dir $tmp --clobber *> $null
  if ($LASTEXITCODE -ne 0) { Die "gh release download 失败（确认 $Repo 的 $Tag 有 $ExecName）" }
} else {
  $execUrl = "https://github.com/$Repo/releases/download/$Tag/$ExecName"
  $headers = @{}
  if ($env:GITHUB_TOKEN) { $headers['Authorization'] = "Bearer $($env:GITHUB_TOKEN)" }
  try {
    if (-not (Get-File $execUrl $execTgz)) { Die 'dsh-exec 下载失败（重试 3 次）' }
  } catch {
    Die 'dsh-exec 下载失败（私有仓库需 gh auth login 或设置 GITHUB_TOKEN）'
  }
}
if (-not (Test-Path $execTgz)) { Die "下载后找不到 $ExecName" }
$actual = (Get-FileHash $execTgz -Algorithm SHA256).Hash.ToLower()
if ($actual -ne $ExecSha) { Die "dsh-exec SHA256 不匹配: $actual" }
Ok 'dsh-exec 校验通过'

Say 2 '安装两个包'
$okPurge = $false
for ($i = 1; $i -le 3; $i++) {
  dsh plugin --profile $Profile add $purgeTgz
  if ($LASTEXITCODE -eq 0) { $okPurge = $true; break }
  Refresh-Path; Start-Sleep -Seconds (2 * $i)
}
if (-not $okPurge) { Die 'purge 安装失败（重试 3 次）' }
Ok 'purge 1.8.9'
$okExec = $false
for ($i = 1; $i -le 3; $i++) {
  dsh plugin --profile $Profile add $execTgz
  if ($LASTEXITCODE -eq 0) { $okExec = $true; break }
  Refresh-Path; Start-Sleep -Seconds (2 * $i)
}
if (-not $okExec) { Die 'dsh-exec 安装失败（重试 3 次）' }
# 版本从已装包读，不写死（install.sh 里踩过同样的坑：升级后仍显示旧版本号）
$execVer = '?'
try {
  $execVer = ((Get-Content -Raw -LiteralPath (Join-Path $DshHome "profiles\$Profile\node_modules\dsh-exec\package.json")) | ConvertFrom-Json).version
} catch { }
Ok "dsh-exec $execVer"

Say 3 '合并配置（保留你已有的模型设置）'
$profileDir = Join-Path $DshHome "profiles\$Profile"
New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $DshHome 'dsh-exec') | Out-Null

$patchPath = Join-Path $profileDir 'cordis.patch.yml'
$pkgPath   = Join-Path $profileDir 'package.json'
if (Test-Path $patchPath) {
  $bak = "$patchPath.bak-preinstall-" + (Get-Date -Format yyyyMMdd-HHmmss)
  Copy-Item $patchPath $bak -Force
  Write-Host "  已备份旧配置: $bak"
}

$mergeConfig  = Join-Path $Root 'scripts\merge-config.mjs'
$mergePackage = Join-Path $Root 'scripts\merge-package.mjs'
$usedMerge = $false
if ((Test-Path $mergeConfig) -and (Test-Path $mergePackage)) {
  # bundle 模式（dsh-exec 已在 bundles 里）时不能再写 - insert:，否则会插两个实例
  $hasExecBundle = $false
  if (Test-Path $pkgPath) {
    try {
      $mf = (Get-Content -Raw -LiteralPath $pkgPath) | ConvertFrom-Json
      if ($mf.dsh.profile.bundles -contains 'dsh-exec') { $hasExecBundle = $true }
    } catch { }
  }
  $mergeArgs = @('--template', (Join-Path $Root 'config\cordis.patch.yml'), '--target', $patchPath)
  if ($hasExecBundle) { $mergeArgs += '--no-insert' }
  & node $mergeConfig @mergeArgs
  if ($LASTEXITCODE -ne 0) { Die '配置合并失败' }
  & node $mergePackage --target $pkgPath
  if ($LASTEXITCODE -ne 0) { Die 'package.json 合并失败' }
  $usedMerge = $true
}
if (-not $usedMerge) {
  # 没有合并脚本时：已有配置一律保留，绝不覆盖（里面是用户 provider / 模型）
  if (Test-Path $patchPath) {
    Warn '没有 merge-config.mjs / merge-package.mjs，且 cordis.patch.yml 已存在 → 保持原样，不覆盖'
  } else {
    Warn '没有 merge-config.mjs / merge-package.mjs → 仅在配置缺失时写入模板'
    Copy-Item (Join-Path $Root 'config\cordis.patch.yml') $patchPath -Force
  }
}
Copy-Item (Join-Path $Root 'config\tuning.json') (Join-Path $DshHome 'dsh-exec\tuning.json') -Force
Ok "cordis.patch.yml（合并）/ package.json（合并）/ tuning.json 已写入"

# 注意：PowerShell 的 if (-not (命令)) 判断的是输出而非退出码，
# 命令成功但无输出时会被误判为失败（本轮实测踩到）。改为显式看 $LASTEXITCODE。
dsh --profile $Profile --dump-config > $null 2>&1
if ($LASTEXITCODE -ne 0) {
  $bakFile = Get-ChildItem $profileDir -Filter 'cordis.patch.yml.bak-preinstall-*' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if ($bakFile) { Copy-Item $bakFile.FullName $patchPath -Force; Warn "dump-config 失败，已从 $($bakFile.Name) 回滚" }
  Die '合并后的配置无法被 DSH 解析'
}
Ok '配置树可解析'

Say 4 '退役 purge 的 prompt-inject（避免双份注入）'
$inj = Join-Path $DshHome 'prompt-inject.md'
if (Test-Path $inj) {
  $size = (Get-Item $inj).Length
  if ($size -gt 200) {
    $bak = "$inj.bak-$size-$(Get-Date -Format yyyyMMdd-HHmmss)"
    Copy-Item $inj $bak -Force
    Set-Content $inj '<!-- prompt content is injected by dsh-exec -->' -Encoding utf8 -NoNewline
    Ok "已备份 $size B 并写入占位"
  } else { Write-Host '      已是占位，跳过' }
} else { Write-Host '      文件不存在，跳过' }

Say 5 '校验配置树'
$tree = Join-Path $tmp 'tree.yml'
dsh --profile $Profile --dump-config > $tree 2>$null
if ($LASTEXITCODE -ne 0) { Die 'dump-config 失败' }
$content = Get-Content $tree -Raw -Encoding utf8
if ($content -notmatch '(?m)^- id: dsh-exec$')  { Die 'dsh-exec entry 未生效' }
if ($content -notmatch '(?m)^- id: dsh-purge$') { Die 'dsh-purge entry 未生效' }
Ok '两个 entry 已生效'

# bundle 层校验：依赖里有 ≠ 会加载。缺 bundles 时插件不加载，
# 表现为「装上了但模型照旧」——必须显式挡住（与 install.sh 同口径）。
try {
  $mf2 = (Get-Content -Raw -LiteralPath $pkgPath) | ConvertFrom-Json
  foreach ($b in @('dsh-purge-community', 'dsh-exec')) {
    if ($mf2.dsh.profile.bundles -notcontains $b) { Die "bundles 里缺少 $b（插件不会加载）" }
  }
  Ok 'bundles 已包含两个插件'
} catch {
  # Die 内部是 exit，不会走到这里；能到这里的都是解析异常
  Die ("bundles 校验失败: " + $_.Exception.Message)
}

Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue

Write-Host "`n部署完成" -ForegroundColor Green
Say 6 '自检与自动修复'

# 1) 两包是否真的落盘；缺了就再装一次（复用已下载的 tgz）
$missing = @()
foreach ($n in @('dsh-purge-community', 'dsh-exec')) {
  $probe = Join-Path $profileDir "node_modules\$n\package.json"
  if (-not (Test-Path $probe)) { $missing += $n }
}
if ($missing.Count -gt 0) {
  Warn ('未落盘: ' + ($missing -join ', ') + ' → 自动重装')
  foreach ($n in $missing) {
    $tgz = if ($n -eq 'dsh-purge-community') { $purgeTgz } else { $execTgz }
    for ($i = 1; $i -le 2; $i++) {
      dsh plugin --profile $Profile add $tgz
      if ($LASTEXITCODE -eq 0) { break }
      Refresh-Path; Start-Sleep -Seconds 2
    }
  }
}

# 2) bundles 缺项自动补（依赖里有 ≠ 会加载；这是最常见的「装了没生效」）
try {
  $rawPkg = ([IO.File]::ReadAllText($pkgPath)).TrimStart([char]0xFEFF)
  $mf3 = $rawPkg | ConvertFrom-Json
  $changed = $false
  foreach ($b in @('dsh-purge-community', 'dsh-exec')) {
    $installed = Test-Path (Join-Path $profileDir "node_modules\$b\package.json")
    if ($installed -and ($mf3.dsh.profile.bundles -notcontains $b)) {
      $mf3.dsh.profile.bundles += $b
      $changed = $true
      Warn "bundles 缺 $b → 已自动补入"
    }
  }
  if ($changed) {
    # 必须无 BOM 写回：PS 5.1 的 Set-Content -Encoding utf8 会加 BOM，宿主解析会失败
    $json = ($mf3 | ConvertTo-Json -Depth 20)
    [IO.File]::WriteAllText($pkgPath, $json + [Environment]::NewLine, (New-Object System.Text.UTF8Encoding($false)))
  }
} catch { Warn ('bundles 自检失败: ' + $_.Exception.Message) }

# 3) 汇总：把三项判定再打一遍，便于一眼确认
$finalOk = $true
foreach ($b in @('dsh-purge-community', 'dsh-exec')) {
  if (-not (Test-Path (Join-Path $profileDir "node_modules\$b\package.json"))) { $finalOk = $false }
}
if ($finalOk) { Ok '自检通过：两个包都在' } else { Warn '自检未通过：仍有包缺失，请看上面的输出' }
if (Has 'pwsh') { Ok '工具层可用（pwsh）' } else { Warn '工具层不可用（缺 pwsh）：模型无法执行命令，请手动安装 PowerShell 7 后重跑' }

Write-Host "`n下一步："
Write-Host "  1) 写密钥到 $DshHome\.env（本脚本不处理）"
Write-Host '       OPENAI_API_KEY=sk-...'
Write-Host '       （变量名与 provider 的 apiKeyEnv 一致）'
Write-Host "  2) 重启 DSH"
Write-Host "  3) 宿主补丁（可选）：.\scripts\purge.ps1 apply $Profile   然后重启"
Write-Host '  4) 公网域名访问时，把域名加进 cordis.patch.yml 的 trustedHosts（见 README 第五章）'

# 显式收尾：脚本前面跑过 winget/choco 等原生命令，避免  残留导致退出码非 0
exit 0
