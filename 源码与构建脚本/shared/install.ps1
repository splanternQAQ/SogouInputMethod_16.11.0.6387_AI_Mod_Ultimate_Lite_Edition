# Command-line entry for a clean installation. Use the wizard for validated migration.
#Requires -Version 5.1
#Requires -RunAsAdministrator
param([string]$Dest, [switch]$WantCloud, [switch]$WantOpt, [switch]$NoCloud, [switch]$WantHand, [switch]$AllowUnverifiedNetwork)
$ErrorActionPreference = 'Stop'
if ($NoCloud -and $WantCloud) {throw '不能同时选择 -WantCloud 和 -NoCloud。'}
function Get-SgExpanded([string]$Path) {
    $abs=[IO.Path]::GetFullPath($Path)
    if(!$abs.Contains('~')){return $abs}
    if(!('SgR4LongPath' -as [type])){
        Add-Type -TypeDefinition 'using System.Text; using System.Runtime.InteropServices; public static class SgR4LongPath { [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] public static extern uint GetLongPathName(string path, StringBuilder buffer, uint size); }' -ErrorAction Stop
    }
    $buf=[Text.StringBuilder]::new(32768)
    $n=[SgR4LongPath]::GetLongPathName($abs,$buf,32768)
    if(!$n -or $n -ge 32768){throw "[路径] 无法展开本地目录 $abs。请检查临时目录是否存在且可读。"}
    return $buf.ToString()
}
function Get-SgRelative([string]$BasePath,[string]$FilePath) {
    $prefix=(Get-SgExpanded $BasePath).TrimEnd('\')+'\'
    $full=Get-SgExpanded $FilePath
    if(!$full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or $full.Length -le $prefix.Length){
        throw "[路径] 枚举结果超出来源目录。来源 $prefix，文件 $full。已停止，请保存日志。"
    }
    return $full.Substring($prefix.Length)
}
$Root = Get-SgExpanded (Split-Path -Parent $MyInvocation.MyCommand.Path)

$versions = @('11.0.0.4909','16.11.0.6387' | Where-Object {
    [IO.File]::Exists((Join-Path $Root "ProgramFiles\$_\SGTool.exe"))
})
if ($versions.Count -ne 1) {throw '无法确定唯一的安装包版本。'}
$VER = $versions[0]
$CN_TITLE = '搜狗输入法精简版 '+$VER
. ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $Root 'install_safety.ps1'))))
. ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $Root 'ime_support.ps1'))))
Assert-SogouImeFiles $Root
$HasHandPkg = Test-Path (Join-Path $Root 'HandInput\1.1.0.3449\handinput.exe')
$HasCloudPkg = Test-Path (Join-Path $Root 'Cloud\userNetSchedule.exe')
$HasOptPkg   = Test-Path (Join-Path $Root 'Optional\SGKaomoji.exe')

# ---- 0b. 安装目录解析（默认沿用已装搜狗的位置；缺失目录链自动创建）----
function Resolve-DestPath([string]$raw) {
    $d = $raw.Trim().TrimEnd('\')
    if (-not $d -or $d -match '^[A-Za-z]:$') {
        return @{ ok = $false; why = '不能装到磁盘根目录，请填一个专门放程序的文件夹。' }
    }
    $forbidden = @(
        $env:SystemRoot, "$env:SystemRoot\System32", "$env:SystemRoot\SysWOW64",
        "$env:SystemRoot\System32\drivers", "$env:SystemRoot\System32\IME",
        $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData,
        $env:USERPROFILE, "$env:USERPROFILE\Desktop", "$env:USERPROFILE\Documents",
        "$env:USERPROFILE\Downloads", "$env:windir\Fonts")
    if ($forbidden -contains $d) {
        return @{ ok = $false; why = '这是系统目录，不能装到这儿（会覆盖系统文件）。' }
    }
    if ((Split-Path $d -Leaf) -ne 'SogouInput') { $d = $d + '\SogouInput' }
    if ($d -notmatch '^[A-Za-z]:\\') {
        return @{ ok = $false; why = '请填写完整路径（以盘符开头），例如：D:\搜狗输入法' }
    }
    $drive = $d.Substring(0, 2) + '\'
    if (-not (Test-Path $drive)) {
        return @{ ok = $false; why = "找不到磁盘 $drive，请换一个存在的盘。" }
    }
    return @{ ok = $true; dest = $d; willCreate = (-not (Test-Path $d)) }
}
function Find-ExistingSogouDir {
    $cands = New-Object System.Collections.Generic.List[string]
    foreach ($k in 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input',
                  'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput',
                  'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\SogouInput') {
        try {
            $p = Get-ItemProperty $k -ErrorAction Stop
            foreach ($n in 'InstallLocation','(default)') {
                $v = $p.$n
                if ($v -is [string] -and $v -match '^[A-Za-z]:\\') { $cands.Add($v.TrimEnd('\')) }
            }
        } catch { }
    }
    foreach ($root in 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
                      'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
                      'Registry::HKEY_CURRENT_USER\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall') {
        Get-ChildItem $root -ErrorAction SilentlyContinue | ForEach-Object {
            $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
            if ($p.DisplayName -match '搜狗|Sogou') {
                if ($p.InstallLocation -is [string] -and $p.InstallLocation -match '^[A-Za-z]:\\') { $cands.Add($p.InstallLocation.TrimEnd('\')) }
                if ($p.UninstallString -is [string] -and $p.UninstallString -match '([A-Za-z]:\\[^"]*?SogouInput)') { $cands.Add($Matches[1].TrimEnd('\')) }
            }
        }
    }
    Get-Process -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -match '^(SGTool|SogouImeBroker|SogouExe|SogouSvc|SGMyInput|SogouCloud|userNetSchedule|SogouComMgr|SGWebRender)$'
    } | ForEach-Object {
        $pp = $null
        try { $pp = $_.Path } catch { }
        if ($pp -and $pp -match '^(.*?\\SogouInput)\\') { $cands.Add($Matches[1]) }
    }
    try {
        $cv = (Get-ItemProperty 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouComponents' -ErrorAction Stop).'(default)'
        if ($cv -is [string] -and $cv -match '^(.*?)\\Components\\?$') { $cands.Add($Matches[1]) }
    } catch { }
    foreach ($d in 'C:\Program Files (x86)\SogouInput', 'C:\Program Files\SogouInput') { $cands.Add($d) }
    foreach ($c in $cands) {
        if (-not $c) { continue }
        if ((Split-Path $c -Leaf) -ne 'SogouInput') { continue }
        if ((Test-Path $c) -and (Get-ChildItem $c -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '^(11|16)\.' })) { return $c }
    }
    return 'C:\Program Files (x86)\SogouInput'
}
if (-not $Dest) { $Dest = Find-ExistingSogouDir }
$r = Resolve-DestPath $Dest
if (-not $r.ok) { Write-Host ('错误：' + $r.why) -ForegroundColor Red; Read-Host '按回车退出'; exit 1 }
$Dest = $r.dest
Assert-SogouTarget $Dest $VER
if($WantCloud -and !$HasCloudPkg){throw "本包未包含云组件"}
Write-Host "=== $CN_TITLE ===" -ForegroundColor Cyan
Write-Host ('安装目录：' + $Dest + $(if ($r.willCreate) { '（将自动创建）' } else { '' }))

if($WantOpt -and !$HasOptPkg){throw '本包没有可选扩展。'}
# ---- 0c. 组件选择 ----
$wantCloud = [bool]$PSBoundParameters['WantCloud']
$wantOpt = [bool]$PSBoundParameters['WantOpt']
if ($WantHand -and -not $HasHandPkg) { throw '当前安装包不含手写输入' }
$useHand = [bool]$WantHand
if ($HasHandPkg -and -not $useHand -and -not ($WantCloud -or $WantOpt -or $NoCloud)) {
    $useHand = ((Read-Host '安装手写输入（本地识别）[y/N]') -match '^[Yy]')
}
if ($HasCloudPkg) {
    if ($WantCloud) { $wantCloud = $true }
    elseif ($NoCloud) { $wantCloud = $false }
    else {
        if ($VER -eq '11.0.0.4909') {
            $ans = Read-Host '安装云组件（云候选可能上传输入内容，默认安装）[Y/n]'
            $wantCloud = ($ans -notmatch '^[Nn]')
        } else {
            $ans = Read-Host '安装云组件（同步未确认，云候选可能上传输入内容，默认不装）[y/N]'
            $wantCloud = ($ans -match '^[Yy]')
        }
    }
}
if ($HasOptPkg) {
    if ($WantOpt) { $wantOpt = $true }
    else {
        $ans = Read-Host '安装颜文字/富输入扩展（纯本地）[y/N]'
        $wantOpt = ($ans -match '^[Yy]')
    }
}

$created=$false
$gate=[Threading.Mutex]::new($false,'Global\SogouLite.SGAI.Setup.v7',[ref]$created)
$tx=$null
try {
    if(!$created){throw '安装器或维护工具已打开，请先关闭。'}
    [void](Assert-SgLocalFile $Dest)
    if ((Test-Path -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\SogouInput') -or
        ([IO.Directory]::Exists($Dest) -and @(Get-ChildItem -LiteralPath $Dest -Force).Count)) {
        throw '检测到已有安装或目标目录非空，请使用图形向导核对现有文件并进行迁移。'
    }
    $tx=New-SgTransaction $Dest $VER
    if($AllowUnverifiedNetwork){$tx.NetworkConsent={param($why) Write-Warning "联网限制未确认，搜狗可能联网。$why";return $true}}
    Write-Host '[1/8] 校验安装文件并备份…'
    $plan=New-SgInstallPlan $tx $Root $wantCloud $wantOpt $useHand
    Write-Host '[2/8] 写入程序和所选组件…'
    Install-SgFiles $tx $plan.AppPlan
    Install-SgFiles $tx $plan.Runtime
    Assert-SgFiles $plan.Items
    $extras=@("$VER\PinyinUp.exe","$VER\SGDownload.exe",'SogouExe\SogouSvc.exe','SogouExe\HWSignatureEx.dll')
    foreach($name in $extras){New-SgPlaceholder $tx (Join-Path $Dest $name)}
    Write-Host '[3/8] 写入系统文件，配置并核对联网限制…'
    Install-SgSystem $tx $plan
    Write-Host (Start-SgInstallPolicy $tx $Dest $VER $wantCloud)
    Write-Host '[4/8] 注册输入服务并核对两个架构…'
    Invoke-SgRegistration $tx $Root $Dest
    try {
        $immSig = '[DllImport("imm32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr ImmInstallIME(string lpszIMEFileName, string lpszLayoutText);'
        $imm = Add-Type -MemberDefinition $immSig -Name 'SgCliImm' -Namespace 'Win32' -PassThru -ErrorAction Stop
        $hkl = $imm::ImmInstallIME('SogouPY.ime', '搜狗拼音输入法')
        if ($hkl -ne [IntPtr]::Zero) { Write-Host ('      经典输入法布局已注册（HKL=0x' + $hkl.ToInt64().ToString('X8') + '）') }
        else { Write-Host '      [提示] ImmInstallIME 返回 0（TSF 注册仍有效，不影响使用）' -ForegroundColor Yellow }
    } catch { Write-Host ('      [提示] 经典布局注册失败：' + $_.Exception.Message) -ForegroundColor Yellow }

    Invoke-SgInstallHelpers $tx $plan $wantCloud
    Write-Host '[5/8] 准备皮肤目录...'
    try {
        $skinLib = Join-Path $Dest 'Skins'
        New-Item -ItemType Directory -Force -Path $skinLib | Out-Null
        $skinBase=Assert-SgLocalFile (Get-SgSkinLocation $env:USERPROFILE)
        New-Item -ItemType Directory -Force -Path $skinBase | Out-Null
        $wsSkin = New-Object -ComObject WScript.Shell
        $lnkSkin = $wsSkin.CreateShortcut((Join-Path $Dest '皮肤目录（C盘皮肤列表）.lnk'))
        $lnkSkin.TargetPath = $skinBase
        $lnkSkin.Description = '搜狗皮肤列表目录（必须在C盘用户配置下，皮肤才能被输入法识别）'
        $lnkSkin.Save()
        Write-Host ('  自己的皮肤放 ' + $skinLib + '，双击 .ssf 即可换肤；安装目录已建 C 盘皮肤列表快捷方式')
    } catch { Write-Host ('  [提示] 皮肤目录准备失败：' + $_.Exception.Message) -ForegroundColor Yellow }

    Write-Host '[6/8] 复查联网限制并添加快捷方式…'
    Assert-SgNetwork $Dest $VER $wantCloud $tx
    Write-Host (Protect-SgUpdates $Dest $VER)
    $smDir = Join-Path ([Environment]::GetFolderPath('CommonStartMenu')) 'Programs'
    $smDir = Join-Path $smDir '搜狗输入法'
    New-Item $smDir -ItemType Directory -Force | Out-Null
    $ws = New-Object -ComObject WScript.Shell
    $sgSet = Join-Path $Dest "$VER\SGMyInput.exe"
    if (-not (Test-Path $sgSet)) { $sgSet = Join-Path $Dest "$VER\SGTool.exe" }
    if (Test-Path $sgSet) {
        $lnk = $ws.CreateShortcut((Join-Path $smDir '设置.lnk'))
        $lnk.TargetPath = $sgSet
        if($VER -eq '16.11.0.6387'){
            $lnk.TargetPath = Join-Path $Dest "$VER\SGTool.exe"
            $lnk.Arguments='--appid=config'
        }
        $lnk.WorkingDirectory = Split-Path $sgSet
        $lnk.Description = '搜狗输入法原生设置面板（输入 / 皮肤等）'
        $lnk.Save()
        if ($wantCloud -and (Test-Path (Join-Path $Dest "$VER\PersonalCenter.cupf"))) {
            $lnkCloud = $ws.CreateShortcut((Join-Path $smDir '登录云同步.lnk'))
            $lnkCloud.TargetPath = $sgSet; $lnkCloud.WorkingDirectory = Split-Path $sgSet
            $lnkCloud.Arguments = '-page=personcenter -click -from=statusmenu -login=0 -logonfrom 4'
            $lnkCloud.Description = '搜狗账号登录与词库同步（原生面板里的账号中心）'
            $lnkCloud.Save()
        }
    }

    Set-SogouHandShortcut $smDir $Dest $useHand
    Set-SgDailyShortcut $smDir $Dest $VER $wantOpt

    # ---- 7. 登记输入法：语言列表 + 默认输入法 + 普通权限重启 ctfmon ----
    Write-Host '[7/8] 激活输入法...'
    $tipStr = '0804:{E7EA138E-69F8-11D7-A6EA-00065B844310}{E7EA138F-69F8-11D7-A6EA-00065B844311}'
    try {
        $list = Get-WinUserLanguageList -ErrorAction Stop
        $zh = $list | Where-Object { $_.LanguageTag -like 'zh*' } | Select-Object -First 1
        if ($zh -and -not ($zh.InputMethodTips -contains $tipStr)) {
            [void]$zh.InputMethodTips.Add($tipStr)
            Set-WinUserLanguageList $list -Force -ErrorAction Stop
        }
        Set-WinDefaultInputMethodOverride -InputTip $tipStr -ErrorAction Stop
    } catch {Write-Warning ('请手动核对输入法列表。'+$_.Exception.Message)}
    Save-SgFileRecord $Dest $VER $plan.Items ($extras+@('皮肤目录（C盘皮肤列表）.lnk')) -Transaction $tx
    Assert-SgFiles $plan.System
    Assert-SgRegistration
    Complete-SgTransaction $tx
    if($tx.NetworkWarning){Write-Warning $tx.NetworkWarning}
    if($VER -eq '16.11.0.6387' -and !$wantCloud){
        try{Write-Host (Remove-SgCef $env:ProgramData)}catch{Write-Warning $_.Exception.Message}
    }
} catch {
    $failure=$_.Exception.Message
    try{Undo-SgTransaction $tx}catch{throw ($failure+' / '+$_.Exception.Message)}
    throw $failure
} finally {
    if($tx -and !(Get-Process ctfmon -ErrorAction SilentlyContinue | Where-Object SessionId -eq ([Diagnostics.Process]::GetCurrentProcess().SessionId))){
        Start-Process "$env:SystemRoot\System32\ctfmon.exe" -WindowStyle Hidden -ErrorAction SilentlyContinue
    }
    $gate.Dispose()
}
Write-Host '[8/8] 安装完成。请在目标应用中试打，必要时保存工作并重启。' -ForegroundColor Green
