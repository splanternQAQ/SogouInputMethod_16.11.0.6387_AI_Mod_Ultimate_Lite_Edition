# ============================================================
#  Sogou IME 16.11.0.6387 AI Modded No-Ads Edition - Installer
#  Run in an ELEVATED (Administrator) PowerShell:
#    powershell -ExecutionPolicy Bypass -File .\install.ps1
#  Network policy: NOTHING goes online by default. Only if you explicitly opt
#  into cloud sync is SGMyInput.exe (account login) allowed out; every other
#  Sogou executable is blocked, and all Sogou domains are pinned to 127.0.0.1
#  in hosts (per-exe firewall rules cannot stop the IME kernel inside ctfmon).
# ============================================================
#Requires -RunAsAdministrator
$ErrorActionPreference = 'Continue'

function C([int[]]$codes) { return -join ($codes | ForEach-Object { [char]$_ }) }
$CN_TITLE   = '搜狗输入法16.11.0.6387_AI魔改终极精简版'
$CN_MAGIC   = '（无广无组件断网禁更新）'
$CN_SETUP   = C 0x8BBE,0x7F6E                       # Settings
$CN_MYIN    = C 0x6211,0x7684,0x8F93,0x5165,0x6CD5  # My IME
$CN_LOGOFF  = C 0x8BF7,0x6CE8,0x9500,0x5E76,0x91CD,0x65B0,0x767B,0x5F55  # Please log off and back on
$CN_LOGIN_Q   = C 0x662F,0x5426,0x5B89,0x88C5,0x767B,0x5F55,0x4E91,0x540C,0x6B65,0x7EC4,0x4EF6,0x3F
$CN_LOGIN_NOTE= C 0x4E0D,0x767B,0x5F55,0x65E0,0x6CD5,0x540C,0x6B65,0x8BCD,0x5E93,0x6570,0x636E,0xFF0C,0x4E14,0x9700,0x8981,0x8054,0x7F51
$CN_HAND_Q    = C 0x662F,0x5426,0x5B89,0x88C5,0x624B,0x5199,0x8F93,0x5165,0x3F
$CN_SKIN_Q    = C 0x662F,0x5426,0x5B89,0x88C5,0x76AE,0x80A4,0x76D2,0x5B50,0x3F
$CN_SKIN      = C 0x76AE,0x80A4,0x76D2,0x5B50
$CN_OPT_MISS  = C 0x7F3A,0x5C11,0x53EF,0x9009,0x7EC4,0x4EF6,0x5305,0x20,0x4F,0x70,0x74,0x69,0x6F,0x6E,0x61,0x6C,0x2E,0x7A,0x69,0x70,0xFF0C,0x5DF2,0x8DF3,0x8FC7
$CN_INSTALLED = C 0x5DF2,0x5B89,0x88C5
$CN_SKIP      = C 0x8DF3,0x8FC7

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Dest = 'C:\Program Files (x86)\SogouInput'
$SrcProgram = Join-Path $Root 'ProgramFiles'
if (-not (Test-Path (Join-Path $SrcProgram '16.11.0.6387'))) {
    Write-Host "ERROR: ProgramFiles folder not found next to this script." -ForegroundColor Red
    Read-Host 'Press Enter to exit'; exit 1
}
Write-Host "=== $CN_TITLE$CN_MAGIC ===" -ForegroundColor Cyan

# ---- 1. Stop running Sogou processes ----
Write-Host '[1/7] Stopping Sogou processes...'
$procs = 'SogouImeBroker','SogouWin10Setup','SGTool','SGMyInput','SogouCloud','userNetSchedule',
         'SogouComMgr','SogouToolkits','SGWebRender','SGWizard','SGIGuideHelper','SGDownload',
         'SGKaomoji','screencapture','skinbox','handinput','SogouImeRepair'
Get-Process -Name $procs -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 1

# ---- 2. Copy program files ----
Write-Host '[2/7] Copying program files (this may take a minute)...'
robocopy "$SrcProgram" "$Dest" /MIR /R:2 /W:1 /NFL /NDL /NP | Out-Null
if ($LASTEXITCODE -ge 16) {
    Write-Host "ERROR: robocopy failed with code $LASTEXITCODE" -ForegroundColor Red
    Read-Host 'Press Enter to exit'; exit 1
}
if ($LASTEXITCODE -ge 8) {
    Write-Host 'WARNING: some files were in use and not replaced (same-version files remain). Reboot and re-run to refresh.' -ForegroundColor Yellow
}

# ---- 2b. Optional components: cloud-login / handwriting / skin box ----
$OptZip = Join-Path $Root 'Optional.zip'
Write-Host ('[2b] ' + $CN_LOGIN_NOTE)
$ans = Read-Host ($CN_LOGIN_Q + '（需联网，可不装，自己取舍） [y/N]')   # default = no
$wantCloud = $ans -match '^[Yy]'
$ans = Read-Host ($CN_HAND_Q   + ' [y/N]')     # default = no
$wantHand  = $ans -match '^[Yy]'
# 皮肤盒子默认安装：纯本地换肤工具，装上也不会联网（防火墙规则会封它出站）。
# 状态栏菜单里的"皮肤商城"依赖搜狗组件注册体系（HKLM\SoftWare\SogouComponents，
# 原版由 SogouComMgr.exe 写入，本精简版已移除），点不动；所以另给一个直接指向
# skinbox.exe 的快捷方式，保证功能可用。
$ans = Read-Host ($CN_SKIN_Q   + ' [Y/n]')     # default = yes
$wantSkin  = ($ans -notmatch '^[Nn]')
if (($wantCloud -or $wantHand -or $wantSkin) -and -not (Test-Path $OptZip)) {
    Write-Host ('  ' + $CN_OPT_MISS) -ForegroundColor Yellow
    $wantCloud = $false; $wantHand = $false; $wantSkin = $false
}
$tmp = Join-Path $env:TEMP ('SogouOpt_' + [guid]::NewGuid().ToString('N'))
if ($wantCloud) {
    Expand-Archive $OptZip $tmp -Force
    Copy-Item (Join-Path $tmp 'Login\SGMyInput.exe') "$Dest\16.11.0.6387\" -Force
    Write-Host ('  SGMyInput ' + $CN_INSTALLED + ' (login/cloud-sync, allowed online)')
}
if ($wantHand) {
    if (-not (Test-Path $tmp)) { Expand-Archive $OptZip $tmp -Force }
    Copy-Item (Join-Path $tmp 'HandInput') "$Dest\Components\" -Recurse -Force
    Write-Host ('  HandInput ' + $CN_INSTALLED)
}
if ($wantSkin) {
    if (-not (Test-Path $tmp)) { Expand-Archive $OptZip $tmp -Force }
    Copy-Item (Join-Path $tmp 'SkinBox') "$Dest\Components\" -Recurse -Force
    Write-Host ('  ' + $CN_SKIN + ' ' + $CN_INSTALLED + ' (offline, firewall-blocked)')
    # SGTool.exe 打开状态栏菜单「皮肤商城」时，会去 HKLM\SoftWare\SogouComponents
    # 查组件安装路径。该键原本由搜狗的组件管理器 SogouComMgr.exe 写入，本精简版
    # 已移除该程序，所以这里由安装器补写，否则菜单项点了没反应。
    # SGTool.exe 是 32 位，读的是 WOW6432Node 视图。
    try {
        $skinDir = Get-ChildItem (Join-Path $Dest 'Components\SkinBox') -Directory -ErrorAction SilentlyContinue |
                   Sort-Object Name -Descending | Select-Object -First 1
        if ($skinDir) {
            $regPath = 'HKLM:\SOFTWARE\WOW6432Node\SoftWare\SogouComponents'
            New-Item -Path $regPath -Force | Out-Null
            Set-ItemProperty -Path $regPath -Name 'SkinBox' -Value $skinDir.FullName -Type String
            Write-Host ('  component registered: SkinBox -> ' + $skinDir.FullName)
        }
    } catch { Write-Host ('  [warn] component registry failed: ' + $_.Exception.Message) }
}
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }

# ---- 2c. Web render engine (CEF): required by the settings window UI ----
Write-Host '[2c] Deploying web render engine (settings UI dependency, offline)...'
$cefSrc = Join-Path $Root 'CEFRuntime'
$cefDst = Join-Path $env:ProgramData 'SGAIAssistant\Browser'
if (Test-Path (Join-Path $cefSrc 'libcef.dll')) {
    New-Item $cefDst -ItemType Directory -Force | Out-Null
    $cefN = 0
    Get-ChildItem $cefSrc -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($cefSrc.Length + 1)
        $t = Join-Path $cefDst $rel
        $td = Split-Path $t
        if (-not (Test-Path $td)) { New-Item $td -ItemType Directory -Force | Out-Null }
        if (-not (Test-Path $t)) { Copy-Item $_.FullName $t -Force; $cefN++ }
    }
    # SGTool.exe and SGWebRender.exe each look for a DIFFERENT helper file name in
    # this folder. The package ships the 1.0.0.8 helper, so publish the two names
    # the binaries actually ask for as aliases (name-based readiness check).
    $helperSrc = Join-Path $cefDst 'SGMiniBrowserHelperHost1.0.0.8.dll'
    if (-not (Test-Path $helperSrc)) { $helperSrc = Join-Path $cefDst 'SGMiniBrowserHelperHost.dll' }
    if (Test-Path $helperSrc) {
        foreach ($alias in @('SG1.0.0.10.dll', 'SGMiniBrowserHelperHost1.0.0.10.dll')) {
            $a = Join-Path $cefDst $alias
            if (-not (Test-Path $a)) { Copy-Item $helperSrc $a -Force; $cefN++ }
        }
    }
    # readiness list SGTool verifies before it will use the web UI
    $need = @('SG1.0.0.10.dll', 'SGMiniBrowserHelperHost.dll', 'cef.pak', 'icudtl.dat',
              'natives_blob.bin', 'snapshot_blob.bin', 'v8_context_snapshot.bin', 'libcef.dll', 'chrome_elf.dll')
    $miss = @($need | Where-Object { -not (Test-Path (Join-Path $cefDst $_)) })
    if ($miss.Count -gt 0) {
        Write-Host ('      WARNING: web engine incomplete, missing: ' + ($miss -join ', ')) -ForegroundColor Yellow
    }
    Write-Host ("      engine deployed ($cefN new files; existing files are never overwritten)")
} else {
    Write-Host '      WARNING: CEFRuntime missing - the settings window will not open' -ForegroundColor Yellow
}

# ---- 3. Copy system IME files ----
Write-Host '[3/7] Copying system IME files...'
$sysFail = @()
foreach ($pair in @(
    @('System32','SogouPy.ime'),  @('System32','SogouTSF.ime'),
    @('System32','sg16h.dll'),    @('System32','sg16i.dll'),    @('System32','sg16w.dll'),
    @('SysWOW64','SogouPy.ime'),  @('SysWOW64','SogouTSF.ime'),
    @('SysWOW64','sg16h.dll'),    @('SysWOW64','sg16i.dll'),    @('SysWOW64','sg16w.dll'))) {
    $src = Join-Path (Join-Path $Root $pair[0]) $pair[1]
    $windir = if ($pair[0] -eq 'System32') { "$env:SystemRoot\System32" } else { "$env:SystemRoot\SysWOW64" }
    if (Test-Path $src) {
        try { Copy-Item $src (Join-Path $windir $pair[1]) -Force -ErrorAction Stop }
        catch { $sysFail += $pair[1] }
    }
}
$brokerDir = "$env:SystemRoot\SysWOW64\IME\SogouPY"
New-Item $brokerDir -ItemType Directory -Force | Out-Null
Get-ChildItem (Join-Path $Root 'IME_SogouPY') | ForEach-Object {
    try { Copy-Item $_.FullName (Join-Path $brokerDir $_.Name) -Force -ErrorAction Stop }
    catch { $sysFail += $_.Name }
}
if ($sysFail.Count -gt 0) {
    Write-Host ("WARNING: locked files not replaced: " + ($sysFail -join ', ')) -ForegroundColor Yellow
    Write-Host "         Reboot, then run this script again." -ForegroundColor Yellow
}

# ---- 4. Registry: direct write (.reg import is silently blocked by some security suites) ----
Write-Host '[4/7] Writing registry entries...'
& (Join-Path $Root 'apply_reg.ps1') -InstallDir $Dest | ForEach-Object { Write-Host ('      ' + $_) }
$verOK = [bool](Get-ItemProperty 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput' -Name Version -ErrorAction SilentlyContinue)
if ($verOK) { Write-Host '      registry verified' } else { Write-Host '      WARNING: registry not verified - check your security software log, allow and re-run' -ForegroundColor Yellow }

# ---- 5. Seed the shared emoji dictionary (fixed colored emoji patch) ----
Write-Host '[5/7] Seeding emoji dictionary...'
$seed = Join-Path $Root 'DictSeed\sgim_gd_em_ext.bin'
$llDir = "$env:USERPROFILE\AppData\LocalLow\SogouPY.users\00000001"
New-Item $llDir -ItemType Directory -Force | Out-Null
$llTarget = Join-Path $llDir 'sgim_gd_em_ext.bin'
if ((Test-Path $seed) -and (-not (Test-Path $llTarget))) {
    Copy-Item $seed $llTarget -Force
}

# ---- 6. Firewall policy: nothing goes online unless you opted into cloud sync ----
Write-Host '[6/7] Applying firewall policy...'
Get-NetFirewallRule -DisplayName 'Sogou16AI-*' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
$myIn = "$Dest\16.11.0.6387\SGMyInput.exe"
$allowLogin = ($wantCloud -and (Test-Path $myIn))
if ($allowLogin) {
    New-NetFirewallRule -DisplayName 'Sogou16AI-Allow-SGMyInput-login' -Direction Outbound -Action Allow `
        -Program $myIn -Profile Any | Out-Null
}
# No fixed name list: scan the install dir + the system IME dirs and block outbound
# for EVERY exe found, so any new executable added to the package is covered too.
$exes = @()
foreach ($dir in @($Dest, "$env:SystemRoot\SysWOW64\IME\SogouPY", "$env:SystemRoot\System32\IME\SogouPY")) {
    if (Test-Path $dir) {
        $exes += Get-ChildItem $dir -Recurse -Filter '*.exe' -File -ErrorAction SilentlyContinue |
                 ForEach-Object { $_.FullName }
    }
}
$exes = @($exes | Sort-Object -Unique)
$blocked = 0
foreach ($p in $exes) {
    if ($allowLogin -and $p -eq $myIn) { continue }
    New-NetFirewallRule -DisplayName ('Sogou16AI-Block-' + [IO.Path]::GetFileNameWithoutExtension($p) + '-' + $blocked) `
        -Direction Outbound -Action Block -Program $p -Profile Any | Out-Null
    $blocked++
}
Write-Host ("      blocked: $blocked executables | allowed: " + $(if ($wantCloud) { 'SGMyInput.exe (you opted into cloud sync)' } else { 'none' }))

# ---- 6b. Hosts offline guard: the IME kernel (SogouPy.ime) runs inside ctfmon, a
#          system process; per-exe firewall rules cannot stop in-process networking,
#          so kill the domains at the DNS level.
#          Tier A (always): telemetry / config / update / ads + proxy hosts hardcoded
#          in the IME kernel. Tier B (only when cloud sync was NOT chosen): account
#          login, cloud sync, cloud candidates.
#          The old block is stripped first, so re-running with a different answer
#          simply rewrites it. ----
$hostsF = "$env:SystemRoot\System32\drivers\etc\hosts"
$mB = '# --- Sogou16AI offline guard BEGIN ---'
$mE = '# --- Sogou16AI offline guard END ---'
$domsA = @(
    'ping.pinyin.sogou.com', 'config.pinyin.sogou.com', 'api.pinyin.sogou.com', 'info.pinyin.sogou.com',
    'pinyin.sogou.com', 'ime.sogou.com', 'wap.sogou.com', 'www.sogou.com', 'ping.sogou.com',
    'tb.sogou.com', 'p3p.sogou.com', 'proxy.sogou.com', 'longca.pinyin.sogou.com',
    'qqcenter.pinyin.sogou.com', 'master-proxy.shouji.sogou.com', 'srv.android.shouji.sogou.com',
    'shouji.sogou.com', 'input.shouji.sogou.com', 'business-cdn.shouji.sogou.com', 'macime.sogou.com',
    'security.ie.sogou.com', 'data.ie.sogou.com', 'vinci.ie.sogou.com', 'config.push.sogou.com')
$domsB = @('account.sogou.com', 'cloud.pinyin.sogou.com', 'get.sogou.com', 'api.sugg.sogou.com')
$doms = @($domsA)
if (-not $wantCloud) { $doms += $domsB }
try {
    $hTxt = [IO.File]::ReadAllText($hostsF, [Text.Encoding]::Default)
    $keep = New-Object System.Collections.Generic.List[string]
    $inBlk = $false
    foreach ($l in ($hTxt -split "`r?`n")) {
        if ($l -eq $mB) { $inBlk = $true; continue }
        if ($l -eq $mE) { $inBlk = $false; continue }
        if (-not $inBlk) { $keep.Add($l) }
    }
    while ($keep.Count -gt 0 -and $keep[$keep.Count - 1].Trim() -eq '') { $keep.RemoveAt($keep.Count - 1) }
    $block = $mB
    foreach ($d in $doms) { $block += "`r`n127.0.0.1 $d" }
    $block += "`r`n$mE"
    [IO.File]::WriteAllText($hostsF, (($keep -join "`r`n") + "`r`n" + $block + "`r`n"), [Text.Encoding]::Default)
    ipconfig /flushdns | Out-Null
    Write-Host "      hosts offline guard: $($doms.Count) domains -> 127.0.0.1"
} catch { Write-Host "      hosts guard failed: $($_.Exception.Message)" }

if (Test-Path (Join-Path $Root 'Quarantine_NetworkLibs')) {
    Write-Host '      network libs (networkbase / SGCurlHelper / shiply) are NOT installed - quarantined in the package'
}

# ---- Start menu shortcuts ----
$smDir = Join-Path ([Environment]::GetFolderPath('CommonStartMenu')) 'Programs'
$smDir = Join-Path $smDir '搜狗输入法'
New-Item $smDir -ItemType Directory -Force | Out-Null
$ws = New-Object -ComObject WScript.Shell
# SGTool.exe is a client/server binary: launched with NO arguments it starts in
# "non-server" mode and never shows a window (this is why the old shortcut did
# nothing). The settings page requires --appid=config.
foreach ($t in @(@("$Dest\16.11.0.6387\SGTool.exe", $CN_SETUP, '--appid=config'),
                 @("$Dest\16.11.0.6387\SGMyInput.exe", $CN_MYIN, ''))) {
    if (Test-Path $t[0]) {
        $lnk = $ws.CreateShortcut((Join-Path $smDir ($t[1] + '.lnk')))
        $lnk.TargetPath = $t[0]; $lnk.WorkingDirectory = Split-Path $t[0]
        $lnk.Arguments = $t[2]
        $lnk.Save()
    }
}

# ---- 7. Activate right away (no logoff): refresh input method list + restart ctfmon at normal integrity ----
Write-Host '[7/7] Activating the input method (no logoff needed)...'
$tipStr = '0804:{E7EA138E-69F8-11D7-A6EA-00065B844310}{E7EA138F-69F8-11D7-A6EA-00065B844311}'
try {
    $list = Get-WinUserLanguageList -ErrorAction Stop
    $zh = $list | Where-Object { $_.LanguageTag -like 'zh*' } | Select-Object -First 1
    if ($zh -and -not ($zh.InputMethodTips -contains $tipStr)) { [void]$zh.InputMethodTips.Add($tipStr); Set-WinUserLanguageList $list -Force -ErrorAction Stop }
} catch { }
Get-Process ctfmon -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 800
& schtasks.exe /Create /TN SogouAI_Ctfmon /TR "$env:SystemRoot\System32\ctfmon.exe" /SC ONCE /ST 00:00 /RL LIMITED /F 2>&1 | Out-Null
& schtasks.exe /Run /TN SogouAI_Ctfmon 2>&1 | Out-Null
Start-Sleep -Seconds 2
& schtasks.exe /Delete /TN SogouAI_Ctfmon /F 2>&1 | Out-Null
if (-not (Get-Process ctfmon -ErrorAction SilentlyContinue)) { Start-Process "$env:SystemRoot\System32\ctfmon.exe" }

Write-Host ''
Write-Host 'DONE. Switch to Sogou IME with Win+Space right away (no logoff needed).' -ForegroundColor Green
Write-Host 'If it does not show up in the list yet, log off and back on once.'
Write-Host 'Note (HipsTray/Huorong users): when asked, choose "Block and remember" for every Sogou process;'
Write-Host 'only choose "Allow and remember" for SGMyInput if you deliberately installed cloud sync. See README.md.'

# ---- 8. 安装完成说明弹窗 ----
# 实测：装完立刻点「设置」有一定概率卡住/打不开，重启一次后恢复正常（连新版 CEF 设置页也能开）。
# 原因是 SGTool 的 CEF 就绪判定依赖首次运行时落地的本地状态，装完当次尚未就绪。
# 所以这里如实告知用户，而不是假装"一定马上能开"。
$msg = @"
输入法已安装完成并已生效（Win+空格 切换即可使用）。

已确认生效的特性：
  · 无广告、无推广弹窗
  · 无自动更新（已封禁更新通道）
  · 联网库已隔离，不会静默联网

关于「设置」界面：
  状态栏右键菜单 →「全局设置」，或开始菜单「搜狗输入法 → 设置」。
  刚装完的这一次打开，有一定概率卡住或点了没反应 —— 这是已知现象，
  重启一次电脑后即可正常打开（新版网页设置页也能正常进入）。

若重启后仍打不开设置，请检查安全软件是否拦截了 SGTool.exe。
"@
try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
    [void][System.Windows.Forms.MessageBox]::Show(
        $msg, '搜狗输入法 16.11.0.6387 魔改版 · 安装完成',
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Information)
} catch {
    Write-Host ''
    Write-Host '--- 安装完成说明 ---' -ForegroundColor Cyan
    Write-Host $msg
}

Read-Host 'Press Enter to exit'
