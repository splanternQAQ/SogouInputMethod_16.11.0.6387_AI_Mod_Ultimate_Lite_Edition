# apply_reg.ps1 — 搜狗输入法 16.11.0.6387 AI魔改精简版：注册表逐项直写（不导 .reg）
# 用法：.\apply_reg.ps1 -InstallDir <安装目录>
# 由 install.ps1 / 安装向导以 ScriptBlock 方式调用（绕过 ExecutionPolicy 对 .ps1 的拦截）。
# GUID 依据：16.11 官方二进制（SogouPY.ime / SGTool.exe）静态扫描确认与 16.11 相同的
#           TIP {E7EA138E-69F8-11D7-A6EA-00065B844310} / Profile {E7EA138F-69F8-11D7-A6EA-00065B844311}。
param([string]$InstallDir = 'C:\Program Files (x86)\SogouInput', [switch]$InputOnly)
$ErrorActionPreference = 'Continue'
$script:keys = 0; $script:vals = 0; $script:fail = @()
function SetKey([string]$p) { if (-not (Test-Path -LiteralPath $p)) { New-Item -Path $p -Force -ErrorAction SilentlyContinue | Out-Null; $script:keys++ } }
function SetVal([string]$p, [string]$n, [string]$t, $v) { try { Set-ItemProperty -LiteralPath $p -Name $n -Type $t -Value $v -ErrorAction Stop; $script:vals++ } catch { $script:fail += ($p + ' :: ' + $n + ' :: ' + $_.Exception.Message) } }

# ---- 1. 产品信息键（只写有官方依据的值；16.11 特有的 HSign/Region 等不编造）----
SetKey 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput'
SetVal 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput' '(default)' String $InstallDir
SetVal 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput' 'Version' String '16.11.0.6387'
SetVal 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput' 'StartMenuFolder' String '搜狗输入法'
SetVal 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput' 'EnableSogouEudc' DWord 1
SetVal 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput' 'ImeHint' DWord 0

foreach($field in 'MIVersion','CSVersion','HQBOVersion'){
    SetVal 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput' $field String '16.11.0.6387'
}
SetVal 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput' 'VersionType' String 'Final'
# ---- 2. CTF TIP 全树（TSF 注册，结构与官方一致）----
$tip = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\CTF\TIP\{E7EA138E-69F8-11D7-A6EA-00065B844310}'
SetKey $tip
SetKey "$tip\Category"
SetKey "$tip\Category\Category"
foreach ($cat in '{046B8C80-1647-40F7-9B21-B93B81AABC1B}',
                 '{13A016DF-560B-46CD-947A-4C3AF1E0E35D}',
                 '{25504FB4-7BAB-4BC1-9C69-CF81890F0EF5}',
                 '{34745C63-B2F0-4784-8B67-5E12C8701A31}',
                 '{364215D9-75BC-11D7-A6EF-00065B84435C}',
                 '{364215DA-75BC-11D7-A6EF-00065B84435C}',
                 '{49D2F9CE-1F5E-11D7-A6D3-00065B84435C}',
                 '{49D2F9CF-1F5E-11D7-A6D3-00065B84435C}',
                 '{CCF05DD7-4A87-11D7-A6E2-00065B84435C}') {
    SetKey "$tip\Category\Category\$cat"
    SetKey "$tip\Category\Category\$cat\{E7EA138E-69F8-11D7-A6EA-00065B844310}"
}
SetKey "$tip\Category\Item"
SetKey "$tip\Category\Item\{E7EA138E-69F8-11D7-A6EA-00065B844310}"
foreach ($cat in '{046B8C80-1647-40F7-9B21-B93B81AABC1B}',
                 '{13A016DF-560B-46CD-947A-4C3AF1E0E35D}',
                 '{25504FB4-7BAB-4BC1-9C69-CF81890F0EF5}',
                 '{34745C63-B2F0-4784-8B67-5E12C8701A31}',
                 '{364215D9-75BC-11D7-A6EF-00065B84435C}',
                 '{364215DA-75BC-11D7-A6EF-00065B84435C}',
                 '{49D2F9CE-1F5E-11D7-A6D3-00065B84435C}',
                 '{49D2F9CF-1F5E-11D7-A6D3-00065B84435C}',
                 '{CCF05DD7-4A87-11D7-A6E2-00065B84435C}') {
    SetKey "$tip\Category\Item\{E7EA138E-69F8-11D7-A6EA-00065B844310}\$cat"
}
SetKey "$tip\LanguageProfile"
SetKey "$tip\LanguageProfile\0x00000804"
SetKey "$tip\LanguageProfile\0x00000804\{E7EA138F-69F8-11D7-A6EA-00065B844311}"
SetVal "$tip\LanguageProfile\0x00000804\{E7EA138F-69F8-11D7-A6EA-00065B844311}" 'Description' String '搜狗拼音输入法'
SetVal "$tip\LanguageProfile\0x00000804\{E7EA138F-69F8-11D7-A6EA-00065B844311}" 'IconFile' String "$env:SystemRoot\System32\SogouTSF.ime"
SetVal "$tip\LanguageProfile\0x00000804\{E7EA138F-69F8-11D7-A6EA-00065B844311}" 'IconIndex' DWord 0
SetVal "$tip\LanguageProfile\0x00000804\{E7EA138F-69F8-11D7-A6EA-00065B844311}" 'Enable' DWord 1

# ---- 3. CLSID（64 位视图 + 32 位视图；32 位程序必须用 SysWOW64 的那份）----
SetKey 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}'
SetVal 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}' '(default)' String '搜狗拼音输入法'
SetKey 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}\InProcServer32'
SetVal 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}\InProcServer32' '(default)' String "$env:SystemRoot\System32\SogouTSF.ime"
SetVal 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}\InProcServer32' 'ThreadingModel' String 'Apartment'
if (Test-Path "$env:SystemRoot\SysWOW64\SogouTSF.ime") {
    SetKey 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}\InProcServer32'
    SetVal 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}\InProcServer32' '(default)' String "$env:SystemRoot\SysWOW64\SogouTSF.ime"
    SetVal 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}\InProcServer32' 'ThreadingModel' String 'Apartment'
}

if (-not $InputOnly) {
# ---- 4. 卸载信息键 ----
$un = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input'
SetKey $un
SetVal $un 'DisplayIcon' String ('"' + $InstallDir + '\16.11.0.6387\SGTool.exe"')
SetVal $un 'DisplayName' String '搜狗输入法16.11_AI魔改精简版'
SetVal $un 'DisplayVersion' String '16.11'
SetVal $un 'UninstallString' String ('powershell.exe -ExecutionPolicy Bypass -File "' + $InstallDir + '\uninstall.ps1"')
SetVal $un 'InstallLocation' String $InstallDir
SetVal $un 'VersionMajor' String '16.11.0.6387'
SetVal $un 'VersionMinor' String '0'
SetVal $un 'Publisher' String 'AI Modded Build (unofficial, not affiliated with Sogou)'

# ---- 5. .ssf 皮肤文件关联（官方格式整套；双击 .ssf 直接换肤，不需要皮肤盒子）----
$sgtoolExe = Join-Path $InstallDir '16.11.0.6387\SGTool.exe'
if (Test-Path $sgtoolExe) {
    $c = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes'
    SetKey "$c\.ssf"
    SetVal "$c\.ssf" '(default)' String 'SogouSkinFile'
    SetKey "$c\SogouSkinFile"
    SetVal "$c\SogouSkinFile" '(default)' String 'Sogou Skin File'
    SetVal "$c\SogouSkinFile" 'EditFlags' DWord 0x10000
    SetKey "$c\SogouSkinFile\DefaultIcon"
    SetVal "$c\SogouSkinFile\DefaultIcon" '(default)' String ($sgtoolExe + ',-128')
    SetKey "$c\SogouSkinFile\Entry\SogouPY"
    SetVal "$c\SogouSkinFile\Entry\SogouPY" '(default)' String '搜狗输入法'
    SetVal "$c\SogouSkinFile\Entry\SogouPY" 'Command' String $sgtoolExe
    SetVal "$c\SogouSkinFile\Entry\SogouPY" 'Params' String '-line 0 -border --appid=skinreg -install -c '
    SetVal "$c\SogouSkinFile\Entry\SogouPY" 'RebootPath' String 'Software\SogouImeBS\Reboot'
    SetVal "$c\SogouSkinFile\Entry\SogouPY" 'Priority' DWord 1
    SetVal "$c\SogouSkinFile\Entry\SogouPY" 'InstallType' DWord 1
    SetVal "$c\SogouSkinFile\Entry\SogouPY" 'MaxVersion' DWord 3
    SetKey "$c\SogouSkinFile\Shell\Open"
    SetVal "$c\SogouSkinFile\Shell\Open" '(default)' String '安装搜狗输入法皮肤'
    SetKey "$c\SogouSkinFile\Shell\Open\Command"
    SetVal "$c\SogouSkinFile\Shell\Open\Command" '(default)' String ('"{0}" --appid=skinreg -install "%1" -q -nonotify' -f $sgtoolExe)
}

}
Write-Output ('keys=' + $script:keys + ' vals=' + $script:vals + ' fail=' + $script:fail.Count)
$script:fail | ForEach-Object { Write-Output ('FAIL ' + $_) }