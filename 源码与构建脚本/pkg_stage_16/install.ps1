# ============================================================
#  搜狗输入法 16.11.0.6387 AI魔改精简版 — 命令行安装器
#  在管理员 PowerShell 里运行：
#    powershell -ExecutionPolicy Bypass -File .\install.ps1
#  可选参数：
#    -Dest <目录>   指定安装目录（默认多路探测已装搜狗的位置）
#    -WantCloud     免交互安装云同步（词库同步+云候选）
#    -NoCloud       免交互不装云同步（限制联网）
#    -WantOpt       免交互安装颜文字/富输入扩展
#  联网策略：默认限制联网。只有明确选择云同步时，才放行同步相关的
#  原生程序。其余程序限制出站。
# ============================================================
#Requires -RunAsAdministrator
param([string]$Dest, [switch]$WantCloud, [switch]$WantOpt, [switch]$NoCloud, [switch]$WantHand)
$ErrorActionPreference = 'Continue'

$CN_TITLE = '搜狗输入法16.11_AI魔改精简版'
$CN_MAGIC = ''
$VER = '16.11.0.6387'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path

# ---- 0. 载荷检查 ----
$SrcProgram = Join-Path $Root 'ProgramFiles'
if (-not (Test-Path (Join-Path $SrcProgram $VER))) {
    Write-Host "错误：本脚本旁边没有 ProgramFiles\$VER 载荷目录。" -ForegroundColor Red
    Read-Host '按回车退出'; exit 1
}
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
Write-Host "=== $CN_TITLE$CN_MAGIC ===" -ForegroundColor Cyan
Write-Host ('安装目录：' + $Dest + $(if ($r.willCreate) { '（将自动创建）' } else { '' }))
if ($r.willCreate) { New-Item -ItemType Directory -Force -Path $Dest | Out-Null }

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
        $ans = Read-Host '安装云组件（同步未确认，云候选可能上传输入内容，默认不装）[y/N]'
        $wantCloud = ($ans -match '^[Yy]')
    }
}
if ($HasOptPkg) {
    if ($WantOpt) { $wantOpt = $true }
    else {
        $ans = Read-Host '安装颜文字/富输入扩展（纯本地）[y/N]'
        $wantOpt = ($ans -match '^[Yy]')
    }
}

# ---- 1. 停搜狗进程 ----
Write-Host '[1/8] 停止搜狗相关进程...'
$procs = 'SGTool','SGMyInput','SogouCloud','userNetSchedule','SogouImeBroker','SogouImeRepair',
         'SGKaomoji','SogouExe','SogouSvc','PinyinUp','SGDownload','crashrpt','SogouComMgr',
         'SGSmartAssistant','SGWebRender','screencapture','SogouToolkits'
Get-Process -Name $procs -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 1

# ---- 2. 复制程序文件（/E 只增不删，绝不镜像用户目录）----
Write-Host '[2/8] 复制程序文件...'
robocopy "$SrcProgram" "$Dest" /E /R:2 /W:1 /NFL /NDL /NP | Out-Null
if ($LASTEXITCODE -ge 8) { Write-Host "错误：robocopy 失败（代码 $LASTEXITCODE）" -ForegroundColor Red; Read-Host '按回车退出'; exit 1 }
if ($wantCloud) {
    robocopy (Join-Path $Root 'Cloud') (Join-Path $Dest $VER) /E /R:2 /W:1 /NFL /NDL /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { Write-Host "错误：复制云同步组件失败（代码 $LASTEXITCODE）" -ForegroundColor Red; Read-Host '按回车退出'; exit 1 }
    Write-Host '  云同步组件文件已安装，账号状态需在原生面板确认'
}
if ($wantOpt) {
    robocopy (Join-Path $Root 'Optional') (Join-Path $Dest $VER) /E /R:2 /W:1 /NFL /NDL /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { Write-Host "错误：复制可选扩展失败（代码 $LASTEXITCODE）" -ForegroundColor Red; Read-Host '按回车退出'; exit 1 }
    Write-Host '  颜文字/富输入扩展已安装'
}

Install-SogouRuntime $Root $VER $env:ProgramData $env:USERPROFILE $wantCloud
# ---- 2a. 官方残留清场 + 复活通道拆除 ----
# 先装过官方版的机器：/E 只复制不删，官方留下的更新程序/服务/自启/计划任务
# 就是「死灰复燃」的祸根。按本包清单清掉安装目录里不属于本包的文件。
Write-Host '[2a] 官方残留清场与防更新加固...'
$manifest = New-Object 'System.Collections.Generic.HashSet[string]'
Get-ChildItem $SrcProgram -Recurse -File | ForEach-Object {
    [void]$manifest.Add($_.FullName.Substring($SrcProgram.Length + 1).ToLower())
}
if ($wantCloud) {
    $sd = Join-Path $Root 'Cloud'
    if (Test-Path $sd) {
        Get-ChildItem $sd -Recurse -File | ForEach-Object {
            [void]$manifest.Add(($VER + '\' + $_.FullName.Substring($sd.Length + 1)).ToLower())
        }
    }
}
if ($wantOpt) {
    $sd = Join-Path $Root 'Optional'
    if (Test-Path $sd) {
        Get-ChildItem $sd -Recurse -File | ForEach-Object {
            [void]$manifest.Add(($VER + '\' + $_.FullName.Substring($sd.Length + 1)).ToLower())
        }
    }
}
if ($useHand) { Install-SogouHand $Root $Dest $manifest }
# 先停官方看门服务并杀其进程，再删文件——否则守护 exe 被占用，清场静默失败
try {
    if (Get-Service -Name 'SogouSvc' -ErrorAction SilentlyContinue) {
        Stop-Service SogouSvc -Force -ErrorAction SilentlyContinue
        & sc.exe delete SogouSvc 2>&1 | Out-Null
        Write-Host '  已停止并删除官方看门服务 SogouSvc'
    }
} catch { }
Get-Process -Name 'SogouExe','SogouSvc','Install64','SogouWin10Setup' -ErrorAction SilentlyContinue |
    Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 600
$rmCount = 0; $rmLocked = 0
# 仅清理明确列出的产品文件。未知文件、旧版本目录和用户资料原样保留。
$managed = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
foreach($n in 'PinyinUp.exe','SGDownload.exe','crashrpt.exe','SGMedalLoader.exe','sogou_torrent.dll','SGSmartAssistant.exe','SGMyInput.exe','SGWebRender.exe','SGDeviceModule.dll','SGMiniBrowserHelperHost.dll','SogouToolkits.exe','SogouToolkitsCore.dll','userNetSchedule.exe','UserExportDll.dll','PersonalCenter.cupf','PersonalCenter.ini','ThirdPassport.ini','UserExportDll64.dll','SGCurlHelper.dll','Data\PersonalCenter.ini','networkbase.dll','skin_recommend.cupf','skin_btn_tips.cupf','sgim_gd_cloud_ca_convert.bin','SogouCloud.exe','SGKaomoji.exe','SGKaomoji.cupf','kaomoji_sugg.bin','richinput.cupf'){
    [void]$managed.Add("$VER\$n")
}
foreach($n in 'handinput.exe','HandInput.dll','HandInput64.dll','certificate','certificate64','handinput.cupf','icon.png','lm_HW_PB_7000_kn.arpa.7e9.prune.1e-7.lm.fixed','overlapEngine.dll','sgim_annex.bin','sgim_hz.bin','sgim_py.bin','singleEngine.dll'){
    [void]$managed.Add("Components\HandInput\1.1.0.3449\$n")
}
[void]$managed.Add("$VER\ThirdPassportIcon\QQ.png")
[void]$managed.Add("$VER\ThirdPassportIcon\renren.png")
[void]$managed.Add("$VER\ThirdPassportIcon\sina.png")
[void]$managed.Add("$VER\ThirdPassportIcon\weixin.png")
[void]$managed.Add("$VER\RichInput\richinputconfig.ini")
foreach($rel in $managed){
    $candidate=Join-Path $dest $rel
    if(!$manifest.Contains($rel.ToLower()) -and (Test-Path -LiteralPath $candidate -PathType Leaf)){
        try{ Remove-Item -LiteralPath $candidate -Force -ErrorAction Stop; $rmCount++ }
        catch{ $rmLocked++; Write-Host ('文件被占用，未移除　'+$rel) }
    }
}
# 计划任务 / 自启 / 运行时下载缓存
Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -eq 'Sogou16AI-SetupResume' -or ($_.Actions.Execute -match 'SogouInput.+(PinyinUp|SGDownload|SogouSvc)\.exe') } | ForEach-Object {
    Unregister-ScheduledTask -TaskName $_.TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host ('  已移除计划任务：' + $_.TaskName)
}
foreach ($rk in 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
                'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce',
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce',
                'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce') {
    $rp = Get-ItemProperty $rk -ErrorAction SilentlyContinue
    if ($rp) {
        $rp.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' -and "$($_.Value)" -match 'SogouInput|SogouExe|PinyinUp' } | ForEach-Object {
            Remove-ItemProperty $rk -Name $_.Name -ErrorAction SilentlyContinue
            Write-Host ('  已移除自启项：' + $_.Name)
        }
    }
}
if ($rmCount -gt 0 -or $rmLocked -gt 0) {
    Write-Host ("  清场完成：移除 $rmCount 个非本包文件" + $(if ($rmLocked -gt 0) { "，$rmLocked 个被占用（重启后重跑可清掉）" } else { '' }))
} else { Write-Host '  无官方残留需要清理' }

# 防更新占位：更新链关键路径放 0 字节只读文件，官方更新器想重建也写不进去
# 注意：SogouExe.exe 是状态栏/候选栏 UI 宿主（随包安装），绝不能占位
foreach ($ph in @((Join-Path $Dest "$VER\PinyinUp.exe"),
                  (Join-Path $Dest "$VER\SGDownload.exe"),
                  (Join-Path $Dest 'SogouExe\SogouSvc.exe'),
                  (Join-Path $Dest 'SogouExe\HWSignatureEx.dll'))) {
    $phDone = $false
    foreach ($attempt in 1..3) {
        try {
            $pd = Split-Path $ph
            if (-not (Test-Path $pd)) { New-Item -ItemType Directory -Force -Path $pd | Out-Null }
            if (Test-Path $ph) { attrib -r $ph 2>$null; Remove-Item -LiteralPath $ph -Force -ErrorAction Stop }
            [IO.File]::WriteAllBytes($ph, @())
            Set-ItemProperty -LiteralPath $ph -Name IsReadOnly -Value $true
            $phDone = $true; break
        } catch { if ($attempt -lt 3) { Start-Sleep -Milliseconds 500 } }
    }
    if (-not $phDone) { Write-Host ('  [提示] 占位失败（重启后重跑）：' + $ph) -ForegroundColor Yellow }
}
Write-Host '  更新程序与守护进程路径已放置只读占位（防重建）'

$owned=@()
foreach($part in 'ProgramFiles','Cloud','Optional','HandInput'){
    if(($part -eq 'Cloud' -and !$wantCloud) -or ($part -eq 'Optional' -and !$wantOpt) -or ($part -eq 'HandInput' -and !$useHand)){continue}
    $from=Join-Path $Root $part
    $to=if($part -eq 'ProgramFiles'){$Dest}elseif($part -eq 'HandInput'){Join-Path $Dest 'Components\HandInput'}else{Join-Path $Dest $VER}
    foreach($item in Get-ChildItem -LiteralPath $from -File -Recurse -ErrorAction Stop){
        $owned+=[pscustomobject]@{Src=$item.FullName;Dst=(Join-Path $to $item.FullName.Substring($from.Length+1))}
    }
}
foreach($n in 'apply_reg.ps1','uninstall.ps1','undo_install.ps1'){
    $ps=Join-Path $Root $n
    $dst=Join-Path $Dest $n
    Copy-Item -LiteralPath $ps -Destination $dst -Force -ErrorAction Stop
    $owned+=[pscustomobject]@{Src=$ps;Dst=$dst}
}
Save-SgFileRecord $Dest $VER $owned @("$VER\PinyinUp.exe","$VER\SGDownload.exe",'SogouExe\SogouSvc.exe','SogouExe\HWSignatureEx.dll')

# ---- 3. 系统 IME 文件（备份 → 改名挪开 → 写入 → 校验 → 失败回滚 → 重启替换兜底）----
Write-Host '[3/8] 复制系统 IME 文件（先备份校验，失败立刻回滚）...'
Get-Process ctfmon -ErrorAction SilentlyContinue | Where-Object SessionId -eq ([Diagnostics.Process]::GetCurrentProcess().SessionId) | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 1500
$bakDir = Join-Path $env:ProgramData 'SGAIInstall\Backup'
$imeState = 'ok'
$imeDetail = @()
foreach ($pair in @(
    @('System32','SogouPY.ime'),  @('System32','SogouTSF.ime'),
    @('SysWOW64','SogouPY.ime'),  @('SysWOW64','SogouTSF.ime'))) {
    $src = Join-Path (Join-Path $Root $pair[0]) $pair[1]
    $windir = if ($pair[0] -eq 'System32') { "$env:SystemRoot\System32" } else { "$env:SystemRoot\SysWOW64" }
    $dst = Join-Path $windir $pair[1]
    if (-not (Test-Path $src)) { continue }
    $tag = $pair[0] + '\' + $pair[1]
    if ((Test-Path $dst) -and
        ((Get-Item $dst).Length -eq (Get-Item $src).Length) -and
        ((Get-FileHash $dst -Algorithm SHA256).Hash -eq (Get-FileHash $src -Algorithm SHA256).Hash)) { continue }
    $bk = Join-Path $bakDir ($pair[0] + '_' + $pair[1])
    if (Test-Path $dst) {
        try {
            New-Item $bakDir -ItemType Directory -Force | Out-Null
            Copy-Item $dst $bk -Force -ErrorAction Stop
        } catch {
            $imeState = 'fail'
            $imeDetail += ($tag + '：备份失败（' + $_.Exception.Message + '），未写入')
            continue
        }
    }
    $movedOld = $null
    $why = ''
    try {
        if (Test-Path $dst) {
            $movedOld = $dst + '.sgai_old_' + [guid]::NewGuid().ToString('N').Substring(0, 8)
            Move-Item -LiteralPath $dst -Destination $movedOld -Force -ErrorAction Stop
        }
        try {
            Copy-Item $src $dst -Force -ErrorAction Stop
            $same = ((Get-Item $dst).Length -eq (Get-Item $src).Length) -and
                    ((Get-FileHash $dst -Algorithm SHA256).Hash -eq (Get-FileHash $src -Algorithm SHA256).Hash)
            if (-not $same) { throw '写入后校验不一致' }
            if ($movedOld) { Remove-Item -LiteralPath $movedOld -Force -ErrorAction SilentlyContinue }
        } catch {
            $why = $_.Exception.Message
            if ($movedOld) {
                try { Move-Item -LiteralPath $movedOld -Destination $dst -Force -ErrorAction Stop; $movedOld = $null } catch { }
            }
            throw $why
        }
    } catch {
        if (-not $why) { $why = $_.Exception.Message }
        $pfroOk = $false
        try {
            $pendDir = Join-Path $env:ProgramData 'SGAIInstall\Pending'
            New-Item $pendDir -ItemType Directory -Force | Out-Null
            $pendSrc = Join-Path $pendDir ($pair[0] + '_' + $pair[1])
            Copy-Item $src $pendSrc -Force -ErrorAction Stop
            $sig = '[DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool MoveFileEx(string lpExistingFileName, string lpNewFileName, int dwFlags);'
            $k32 = Add-Type -MemberDefinition $sig -Name 'SGAI16K32' -Namespace 'Win32' -PassThru -ErrorAction Stop
            $flags = 4; if (Test-Path $dst) { $flags = 5 }
            $pfroOk = $k32::MoveFileEx($pendSrc, $dst, $flags)
        } catch { $pfroOk = $false }
        if ($pfroOk) {
            if ($imeState -ne 'fail') { $imeState = 'reboot' }
            $imeDetail += ($tag + '：运行中被占用/拦截（' + $why + '），已安排重启后自动替换')
            Write-Host ('      [重启替换] ' + $tag) -ForegroundColor Yellow
        } else {
            $imeState = 'fail'
            $imeDetail += ($tag + '：' + $why + '（重启替换也未能登记）')
            Write-Host ('      [失败] ' + $tag + '：' + $why) -ForegroundColor Red
        }
    }
}
# Metro/UWP 代理：System32 与 SysWOW64 两处 IME\SogouPY
$brokerSrc = Join-Path $Root 'System32\IME\SogouPY\SogouImeBroker.exe'
$brokerFail = @()
if (Test-Path $brokerSrc) {
    foreach ($bd in @("$env:SystemRoot\System32\IME\SogouPY", "$env:SystemRoot\SysWOW64\IME\SogouPY")) {
        New-Item $bd -ItemType Directory -Force | Out-Null
        try { Copy-Item $brokerSrc (Join-Path $bd 'SogouImeBroker.exe') -Force -ErrorAction Stop }
        catch { $brokerFail += $bd }
    }
}
if ($brokerFail.Count -gt 0) { Write-Host ('提示：broker 未写入：' + ($brokerFail -join '、') + '，重启后重跑。') -ForegroundColor Yellow }
# Win10 每用户装配助手落到两处系统 IME 目录
$w10Src = Join-Path $Root 'System32\IME\SogouPY\SogouWin10Setup.exe'
if (Test-Path $w10Src) {
    foreach ($bd in @("$env:SystemRoot\System32\IME\SogouPY", "$env:SystemRoot\SysWOW64\IME\SogouPY")) {
        New-Item $bd -ItemType Directory -Force | Out-Null
        Copy-Item $w10Src (Join-Path $bd 'SogouWin10Setup.exe') -Force -ErrorAction SilentlyContinue
    }
}
if ($imeState -eq 'fail') {
    Write-Host ('错误：系统 IME 文件写入失败：' + ($imeDetail -join '；')) -ForegroundColor Red
    Write-Host ('已中止安装，注册表未改动。请退出安全软件防护后重跑；备份在 ' + $bakDir) -ForegroundColor Red
    # 兜底：失败也要把输入法框架拉回来（与向导 finally 行为一致）
    & schtasks.exe /Create /TN SogouAI16_Ctfmon /TR "$env:SystemRoot\System32\ctfmon.exe" /SC ONCE /ST 00:00 /RL LIMITED /F 2>&1 | Out-Null
    & schtasks.exe /Run /TN SogouAI16_Ctfmon 2>&1 | Out-Null
    Start-Sleep -Seconds 2
    & schtasks.exe /Delete /TN SogouAI16_Ctfmon /F 2>&1 | Out-Null
    if (-not (Get-Process ctfmon -ErrorAction SilentlyContinue)) { Start-Process "$env:SystemRoot\System32\ctfmon.exe" }
    Read-Host '按回车退出'; exit 1
}
if ($imeState -eq 'reboot') { Write-Host '注意：个别系统文件被占用，已登记重启后自动替换，装完请重启一次。' -ForegroundColor Yellow }

# ---- 4. 注册表（ScriptBlock 直写，绕过 ExecutionPolicy 对 .ps1 的拦截）----
Write-Host '[4/8] 写入注册表...'
$regCode = Get-Content -LiteralPath (Join-Path $Root 'apply_reg.ps1') -Raw -Encoding UTF8
& ([ScriptBlock]::Create($regCode)) -InstallDir $Dest | ForEach-Object { Write-Host ('      ' + $_) }
$verOK = [bool](Get-ItemProperty 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput' -Name Version -ErrorAction SilentlyContinue)
if ($verOK) { Write-Host '      注册表已验证' } else { Write-Host '      警告：注册表未验证，请检查安全软件拦截记录后重跑' -ForegroundColor Yellow }

# ---- 4b. 经典 IMM32 布局注册（官方 API 自动分配 E0xx0804 布局号）----
try {
    $immSig = '[DllImport("imm32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr ImmInstallIME(string lpszIMEFileName, string lpszLayoutText);'
    $imm = Add-Type -MemberDefinition $immSig -Name 'SGAI16Imm' -Namespace 'Win32' -PassThru -ErrorAction Stop
    $hkl = $imm::ImmInstallIME('SogouPY.ime', '搜狗拼音输入法')
    if ($hkl -ne [IntPtr]::Zero) { Write-Host ('      经典输入法布局已注册（HKL=0x' + $hkl.ToInt64().ToString('X8') + '）') }
    else { Write-Host '      [提示] ImmInstallIME 返回 0（TSF 注册仍有效，不影响使用）' -ForegroundColor Yellow }
} catch { Write-Host ('      [提示] 经典布局注册失败：' + $_.Exception.Message) -ForegroundColor Yellow }

# ---- 4c. 官方注册助手：每用户 CTF 装配（装完立即出现在输入法列表的关键）----
Write-Host '[4c] 运行官方注册助手（每用户装配）...'
$inst64 = Join-Path $Dest "$VER\Install64.exe"
if (Test-Path $inst64) {
    try {
        $ip = Start-Process -FilePath $inst64 -ArgumentList '-i' -WorkingDirectory (Split-Path $inst64) -PassThru -WindowStyle Hidden
        if (-not $ip.WaitForExit(60000)) { try { Stop-Process -Id $ip.Id -Force -ErrorAction SilentlyContinue } catch { }; Write-Host '      [提示] Install64 超时已终止' -ForegroundColor Yellow }
        else { Write-Host ('      Install64.exe -i 完成（退出码 ' + $ip.ExitCode + '）') }
    } catch { Write-Host ('      [提示] Install64 运行失败：' + $_.Exception.Message) -ForegroundColor Yellow }
} else { Write-Host '      [警告] 载荷缺少 Install64.exe' -ForegroundColor Yellow }
foreach ($w10 in @("$env:SystemRoot\System32\IME\SogouPY\SogouWin10Setup.exe",
                   "$env:SystemRoot\SysWOW64\IME\SogouPY\SogouWin10Setup.exe")) {
    if (Test-Path $w10) {
        try {
            $wp = Start-Process -FilePath $w10 -WorkingDirectory (Split-Path $w10) -PassThru -WindowStyle Hidden
            if (-not $wp.WaitForExit(30000)) { try { Stop-Process -Id $wp.Id -Force -ErrorAction SilentlyContinue } catch { } }
        } catch { }
    }
}
# 由下方系统语言列表接口完成当前用户装配。

# ---- 5. 皮肤路径（默认只有官方经典皮肤；用户自己的皮肤放安装目录 Skins）----
Write-Host '[5/8] 准备皮肤目录...'
try {
    $skinLib = Join-Path $Dest 'Skins'
    New-Item -ItemType Directory -Force -Path $skinLib | Out-Null
    $skinBase=Get-SgSkinLocation $env:USERPROFILE
    New-Item -ItemType Directory -Force -Path $skinBase | Out-Null
    $wsSkin = New-Object -ComObject WScript.Shell
    $lnkSkin = $wsSkin.CreateShortcut((Join-Path $Dest '皮肤目录（C盘皮肤列表）.lnk'))
    $lnkSkin.TargetPath = $skinBase
    $lnkSkin.Description = '搜狗皮肤列表目录（必须在C盘用户配置下，皮肤才能被输入法识别）'
    $lnkSkin.Save()
    Write-Host ('  自己的皮肤放 ' + $skinLib + '，双击 .ssf 即可换肤；安装目录已建 C 盘皮肤列表快捷方式')
} catch { Write-Host ('  [提示] 皮肤目录准备失败：' + $_.Exception.Message) -ForegroundColor Yellow }

# ---- 6. 防火墙：全部 exe 封出站；勾云仅放行同步相关 4 进程 ----
Write-Host '[6/8] 更新联网规则...'
Write-Host (Set-SogouNetwork $Dest $VER $wantCloud)
Write-Host (Protect-SgUpdates $Dest $VER)
if(!(Test-SogouNetworkPolicy $Dest $VER $wantCloud)){throw '联网规则未通过核对，请检查 Windows 防火墙状态与本机规则。'}

# ---- 开始菜单快捷方式 ----
$smDir = Join-Path ([Environment]::GetFolderPath('CommonStartMenu')) 'Programs'
$smDir = Join-Path $smDir '搜狗输入法'
New-Item $smDir -ItemType Directory -Force | Out-Null
$ws = New-Object -ComObject WScript.Shell
$sgSet = Join-Path $Dest "$VER\SGMyInput.exe"
if (-not (Test-Path $sgSet)) { $sgSet = Join-Path $Dest "$VER\SGTool.exe" }
if (Test-Path $sgSet) {
    $lnk = $ws.CreateShortcut((Join-Path $smDir '设置.lnk'))
    $lnk.TargetPath = Join-Path $Dest "$VER\SGTool.exe"
    $lnk.Arguments='--appid=config'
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
} catch { }
Get-Process ctfmon -ErrorAction SilentlyContinue | Where-Object SessionId -eq ([Diagnostics.Process]::GetCurrentProcess().SessionId) | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 800
& schtasks.exe /Create /TN SogouAI16_Ctfmon /TR "$env:SystemRoot\System32\ctfmon.exe" /SC ONCE /ST 00:00 /RL LIMITED /F 2>&1 | Out-Null
& schtasks.exe /Run /TN SogouAI16_Ctfmon 2>&1 | Out-Null
Start-Sleep -Seconds 2
& schtasks.exe /Delete /TN SogouAI16_Ctfmon /F 2>&1 | Out-Null
if (-not (Get-Process ctfmon -ErrorAction SilentlyContinue)) { Start-Process "$env:SystemRoot\System32\ctfmon.exe" }

# ---- 8. 完成说明 ----
Write-Host '[8/8] 安装完成。' -ForegroundColor Green
$msg = @"
输入文件已安装。换版本或旧应用无候选时，请保存工作，重启 Windows 后再试打。

安装选项
  · 无自动更新（更新程序已移除并放置只读占位）
  · 官方每日维护计划任务与自启项已清除
$(if ($wantCloud) { "  · 云组件已安装，请在账号中心验证同步和云候选" } else { "  · 限制联网：阻止已知搜狗程序出入站，并限制部分域名" })

设置入口：状态栏右键菜单，或开始菜单「搜狗输入法 → 设置」。
默认皮肤为官方经典皮肤；自己的皮肤放安装目录 Skins 文件夹，双击 .ssf 即可换肤。
若打不开设置，请检查安全软件是否拦截了 SGTool.exe。
"@
if ($imeState -eq 'reboot') { $msg += "`r`n`r`n注意：个别系统文件被占用，已登记重启后自动替换，请重启一次电脑。" }
try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
    [void][System.Windows.Forms.MessageBox]::Show($msg, '搜狗输入法 16.11 魔改版 · 安装完成',
        [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
} catch { Write-Host $msg }
Read-Host '按回车退出'