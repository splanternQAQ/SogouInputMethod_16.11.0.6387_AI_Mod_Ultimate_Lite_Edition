# Sogou IME __VERSION__ AI Mod - GUI Installer (compiled to exe via ps2exe)
param([switch]$noelevate)
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# One shared ownership handle across 11 / 16, including renamed installer copies.
$script:gateName='Global\SogouLite.SGAI.Setup.v7'
$script:gate=$null
function Test-SgSetupOpen {
    $other=$null
    try{
        $other=[Threading.Mutex]::OpenExisting($script:gateName)
        return $true
    }catch [Threading.WaitHandleCannotBeOpenedException]{return $false}
    catch [UnauthorizedAccessException]{return $true}
    finally{if($other){$other.Dispose()}}
}
function Enter-SgSetup {
    $created=$false
    try{$script:gate=[Threading.Mutex]::new($false,$script:gateName,[ref]$created)}
    catch [UnauthorizedAccessException]{return $false}
    if(!$created){$script:gate.Dispose();$script:gate=$null}
    return $created
}
function Show-SgExistingSetup {
    try{
        $self=[Diagnostics.Process]::GetCurrentProcess()
        $first=Get-Process | Where-Object {$_.Id -ne $self.Id -and $_.SessionId -eq $self.SessionId -and $_.MainWindowTitle -match '^搜狗拼音 (11\.0|16\.11) AI魔改版\s+·\s+2026 圣诞版\s+·\s+安装与维护(?: · R[234])?$'} | Select-Object -First 1
        if($first){[void](New-Object -ComObject WScript.Shell).AppActivate($first.Id)}
    }catch{}
}
if(!$env:SOGOUAI_UNPACK -and (Test-SgSetupOpen)){Show-SgExistingSetup;exit 0}

# ---- elevation: relaunch as admin unless testing ----
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin = (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $noelevate) {
    try {
        $exe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
        Start-Process -FilePath $exe -Verb RunAs | Out-Null
    } catch { }
    exit 0
}

if(!$env:SOGOUAI_UNPACK -and !(Enter-SgSetup)){Show-SgExistingSetup;exit 0}
# ---- constants ----
$VER = '__VERSION__'
$isV11 = $VER -eq '11.0.0.4909'
$script:SgScriptHashes = __SCRIPT_HASHES__
$CN_TITLE = '搜狗输入法__LABEL___AI魔改精简版'

# ---- 默认安装目录：优先沿用系统里已装搜狗的位置，而不是死板地永远 C 盘 ----
# 探测顺序：本魔改版上次安装记录 → 官方版卸载记录/安装记录 → 正在运行的搜狗进程路径
#          → 组件框架记录 → 常见目录。全部落空才用 C 盘默认值。
# INSERT_INSTALL_SAFETY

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
                if ($p.InstallLocation -is [string] -and $p.InstallLocation -match '^[A-Za-z]:\\') {
                    $cands.Add($p.InstallLocation.TrimEnd('\'))
                }
                if ($p.UninstallString -is [string] -and $p.UninstallString -match '([A-Za-z]:\\[^"]*?SogouInput)') {
                    $cands.Add($Matches[1].TrimEnd('\'))
                }
            }
        }
    }
    # 正在运行的搜狗进程来自哪个目录（看进程，别猜固定路径）
    Get-Process -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -match '^(SGTool|SogouImeBroker|SogouExe|SogouSvc|SGMyInput|SogouCloud|userNetSchedule|SogouComMgr|SGWebRender|SogouWin10Setup)$'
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
        $leaf = Split-Path $c -Leaf
        if ($leaf -ne 'SogouInput') { continue }
        # 必须真实存在且里面有版本目录（11.* 或 16.*），才认它是「已安装的搜狗」
        if ((Test-Path $c) -and (Get-ChildItem $c -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -like '11.*' -or $_.Name -like '16.*' })) { return $c }
    }
    return 'C:\Program Files (x86)\SogouInput'
}
$DefDest = Find-ExistingSogouDir

# ---- 编译期变体（变体脚本会在生成 lite 版时把这一行改掉）----
#   full : 可选组件（云同步按版本设置默认值 / 颜文字富输入可选）
#   lite : 什么都不加，只让用户选安装目录（没有任何可添加的组件，限制联网）
$BuildVariant = 'full'
$IsFull = ($BuildVariant -eq 'full')
$procs = 'SGTool','SGMyInput','SogouCloud','userNetSchedule','SogouImeBroker','SogouImeRepair',
         'SGKaomoji','SogouExe','SogouSvc','PinyinUp','SGDownload','crashrpt','SogouComMgr',
         'SGSmartAssistant','SGWebRender','screencapture','SogouToolkits'
# 防火墙不用固定名单：安装时扫描安装目录 + 系统 IME 目录，把每一个 exe 都封出站

# ---- locate payload: embedded (7z appended to this exe) or folder next to this exe ----
$exePath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$Embedded = $false
$fs = [IO.File]::OpenRead($exePath)
if ($fs.Length -gt 16) {
    [void]$fs.Seek(-16, [IO.SeekOrigin]::End)
    $tr = New-Object byte[] 16; [void]$fs.Read($tr, 0, 16)
    $mk = [Text.Encoding]::ASCII.GetString($tr, 8, 8)
    if ($mk -eq 'SGPKGAX1' -or $mk -eq 'SGPKGAI1') { $Embedded = $true }
}
$fs.Close()
# 载荷布局：[exe][payload.7z][int64 len][8B 'SGPKGAI1'][7zr.exe][int64 len][8B 'SGPKGAX1']
function Read-Blob([IO.FileStream]$fs, [long]$offset, [long]$length, [string]$outFile) {
    if($offset -lt 0 -or $length -le 0 -or $offset -gt $fs.Length -or $length -gt ($fs.Length-$offset)){
        throw '安装包数据范围不正确。'
    }
    [void]$fs.Seek($offset, [IO.SeekOrigin]::Begin)
    $out = [IO.File]::Open((Assert-SgLocalFile $outFile),'CreateNew','Write','None')
    try {
        $buf = New-Object byte[] 1048576
        while($length -gt 0){
            $n = [int][Math]::Min([long]$buf.Length, $length)
            $read = $fs.Read($buf, 0, $n)
            if ($read -le 0) { throw '安装包被截断。' }
            $out.Write($buf, 0, $read)
            $length -= $read
        }
    } finally { $out.Dispose() }
}

function Extract-Payload([string]$target,[bool]$SkipCef=$false) {
    $ErrorActionPreference='Stop'
    if(!$target){$target=Join-Path $env:TEMP ('SogouAI__MAJOR___pkg_'+[guid]::NewGuid().ToString('N'))}
    $target=Assert-SgLocalFile $target
    if($target.Length -le 3){throw '请指定独立的空解包目录。'}
    [void][IO.Directory]::CreateDirectory($target)
    if([IO.Directory]::GetFileSystemEntries($target).Length){throw '解包目录非空，已保留原文件。'}
    $arcTmp=Join-Path $target 'payload.7z'
    $tar=Join-Path $env:SystemRoot 'System32\tar.exe'
    $sevenR=$null
    $issues=@()
    $fs=[IO.File]::OpenRead($exePath)
    try{
        $end=$fs.Length
        foreach($expected in 'SGPKGAX1','SGPKGAI1'){
            if($end -le 16){throw '安装包尾部不完整。'}
            [void]$fs.Seek($end-16,[IO.SeekOrigin]::Begin)
            $tr=New-Object byte[] 16
            if($fs.Read($tr,0,16) -ne 16){throw '安装包尾部读取失败。'}
            $tag=[Text.Encoding]::ASCII.GetString($tr,8,8)
            if($expected -eq 'SGPKGAX1' -and $tag -eq 'SGPKGAI1'){continue}
            $length=[BitConverter]::ToInt64($tr,0)
            if($tag -ne $expected -or $length -le 0 -or $length -ge ($end-16)){throw '安装包标记或数据长度异常。'}
            $end=$end-16-$length
            if($expected -eq 'SGPKGAI1'){Read-Blob $fs $end $length $arcTmp}
            else{
                $toolPath=Join-Path $target '7zr.exe'
                try{
                    Read-Blob $fs $end $length $toolPath
                    $sevenR=$toolPath
                }catch{$issues+="内置 7zr.exe 写入失败：$($_.Exception.Message)"}
            }
        }
    }finally{$fs.Dispose()}
    $done=$false
    foreach($engine in '7zr.exe','tar.exe'){
        $builtin=$engine -eq '7zr.exe'
        $tool=if($builtin){$sevenR}else{$tar}
        if(!$tool -or ![IO.File]::Exists($tool)){$issues+="找不到 $engine";continue}
        $scratch=Assert-SgLocalFile (Join-Path $target ([guid]::NewGuid().ToString('N')))
        [void][IO.Directory]::CreateDirectory($scratch)
        if([IO.Directory]::GetFileSystemEntries($scratch).Length){throw '临时解包目录非空。'}
        $omit=@()
        try{
            if($builtin){
                if($SkipCef){$omit+='-x!pkg\CEFRuntime'}
                $handle=[IO.File]::Open((Assert-SgLocalFile $tool),'Open','Read','Read')
                try{
                    $digest=[Security.Cryptography.SHA256]::Create()
                    try{$actual=[BitConverter]::ToString($digest.ComputeHash($handle)).Replace('-','')}finally{$digest.Dispose()}
                    if($actual -ne '__SEVENHASH__'){throw '内置工具校验失败，未执行。'}
                    $err=& $tool x $arcTmp ('-o'+$scratch) -y -bso0 -bsp0 @omit 2>&1
                }finally{$handle.Dispose()}
            }else{
                if($SkipCef){$omit+='--exclude=pkg/CEFRuntime'}
                $err=& $tool -xf $arcTmp @omit -C $scratch 2>&1
            }
            if($LASTEXITCODE -ne 0){throw "退出码 $LASTEXITCODE $($err -join ' ')"}
            $candidate=Assert-SgLocalFile (Join-Path $scratch 'pkg')
            if(![IO.File]::Exists((Assert-SgLocalFile (Join-Path $candidate 'install.ps1')))){throw '未找到完整的 pkg 目录。'}
        }catch{$issues+="$engine 解包失败：$($_.Exception.Message)";continue}
        [IO.Directory]::Move($candidate,(Assert-SgLocalFile (Join-Path $target 'pkg')))
        [IO.Directory]::Delete($scratch,$false)
        $done=$true
        break
    }
    if(!$done){throw ('解包失败，请核对下载文件和临时目录。'+($issues -join ' | '))}
    [IO.File]::Delete($arcTmp)
    $pkg=Assert-SgLocalFile (Join-Path $target 'pkg')
    if(![IO.Directory]::Exists($pkg)){throw '未找到安装包的 pkg 目录。'}
    return $pkg
}
if ($env:SOGOUAI_UNPACK) {
    if (-not $Embedded) { exit 2 }
    [void](Extract-Payload $env:SOGOUAI_UNPACK)
    exit 0
}
$Root = $null
if (-not $Embedded) {
    $Root = Split-Path -Parent $exePath
    if (-not (Test-Path (Join-Path $Root ('ProgramFiles\' + $VER)))) {
            [System.Windows.Forms.MessageBox]::Show(
                "未在本程序旁边找到安装文件（ProgramFiles 文件夹）。`n`n请把本程序放在解压后的安装包目录里再运行。",
                $CN_TITLE, 'OK', 'Error') | Out-Null
            exit 1
    }
}

# ---- 安装目录解析（界面预览与实际安装共用同一套规则）----
function Resolve-DestPath([string]$raw) {
    $d = $raw.Trim().TrimEnd('\')
    if ($d -match '^[A-Za-z]:\\') {
        try { $d=[IO.Path]::GetFullPath($d).TrimEnd('\') }
        catch {return @{ok=$false;why='路径无效，请重新选择文件夹。'}}
    }
    if (-not $d -or $d -match '^[A-Za-z]:$') {
        return @{ ok = $false; why = "不能装到磁盘根目录。`n`n请填一个专门放程序的文件夹，例如：`r`nC:\Program Files (x86)\SogouInput" }
    }
    $forbidden = @(
        $env:SystemRoot, "$env:SystemRoot\System32", "$env:SystemRoot\SysWOW64",
        "$env:SystemRoot\System32\drivers", "$env:SystemRoot\System32\IME",
        $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData,
        $env:USERPROFILE, "$env:USERPROFILE\Desktop", "$env:USERPROFILE\Documents",
        "$env:USERPROFILE\Downloads", "$env:windir\Fonts")
    if ($forbidden -contains $d) {
        return @{ ok = $false; why = "这是系统目录，不能装到这儿（装进去会覆盖系统文件）。`n`n请换一个普通目录，例如：C:\Program Files (x86)\SogouInput" }
    }
    if ((Split-Path $d -Leaf) -ne 'SogouInput') { $d = $d + '\SogouInput' }
    if ($d -notmatch '^[A-Za-z]:\\' -or $d -match '[*?\[\]]') {
        return @{ ok = $false; why = "请填写完整路径（以盘符开头），例如：D:\搜狗输入法" }
    }
    $drive = $d.Substring(0, 2) + '\'
    if (-not (Test-Path $drive)) {
        return @{ ok = $false; why = "找不到磁盘 $drive`n`n请换一个这台电脑上存在的盘（例如 D:\搜狗输入法）。" }
    }
    $missing = -not (Test-Path $d)
    return @{ ok = $true; dest = $d; willCreate = $missing }
}

# ---- build form ----
$f=New-Object Windows.Forms.Form
$f.Text='搜狗拼音 __LABEL__ AI魔改版  ·  2026 圣诞版  ·  安装与维护 · R4'
$f.Font=[Drawing.Font]::new('Microsoft YaHei UI',9)
$f.StartPosition='CenterScreen'
$f.FormBorderStyle='FixedSingle'
$f.MaximizeBox=$false
$f.AutoScaleMode='None'
$f.AutoScroll=$true
$f.BackColor=[Drawing.ColorTranslator]::FromHtml('#__BACKGROUND__')
$f.ClientSize=[Drawing.Size]::new(740,782)
$f.MinimumSize=[Drawing.Size]::new(600,480)
$f.Height=[math]::Min($f.Height,[Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height-4)
try {$f.Icon=[Drawing.Icon]::ExtractAssociatedIcon($exePath)} catch {}
# 圣诞小图标（按钮左侧角标，白描边，深浅底都看得清）
$xmasMotif=@{'开始安装'='gift';'重新安装'='gift';'卸载'='candy';'一键修复'='tree';'恢复中断'='hat';'重启电脑'='star';'安装说明'='ribbon';'更改目录'='ribbon';'重新检测'='flake';'输入法设置'='bell';'登录云同步'='ball';'皮肤官网'='holly';'打开手写'='man';'导入 .ssf'='holly';'本地皮肤目录'='flake';'断网并清理'='flake';'恢复联网'='star';'查看日志'='ball'}
$script:xmasIcons=@{}
foreach($kv in (__ICONS__).GetEnumerator()){
    try{$script:xmasIcons[$kv.Key]=[Drawing.Image]::FromStream([IO.MemoryStream]::new([Convert]::FromBase64String($kv.Value)))}catch{}
}
function Ink($hex){return [Drawing.ColorTranslator]::FromHtml('#'+$hex)}
function Part($parent,$kind,$x,$y,$w,$h,$title='',$sz=9,$color='193246',$bold=$false){
    $c=New-Object ('Windows.Forms.'+$kind)
    $c.SetBounds($x,$y,$w,$h)
    $c.ForeColor=Ink $color
    $sty=if($bold){[Drawing.FontStyle]::Bold}else{[Drawing.FontStyle]::Regular}
    $c.Font=[Drawing.Font]::new('Microsoft YaHei UI',[single]([math]::Max([double]$sz,9.4)*1.3333),$sty,[Drawing.GraphicsUnit]::Pixel)
    $c.Text=$title
    if ($kind -eq 'Label') { $c.TextAlign='MiddleLeft'; $c.BackColor=[Drawing.Color]::Transparent; $c.UseMnemonic=$false }
    if ($kind -eq 'Panel') { $c.BackColor=[Drawing.Color]::White }
    $parent.Controls.Add($c)
    return $c
}
function ActionButton($parent,$x,$y,$w,$h,$text,$style='plain'){
    $b=Part $parent Button $x $y $w $h $text 9.5 '264860' $true
    $b.FlatStyle='Flat';$b.FlatAppearance.BorderSize=0
    $b.Cursor=[Windows.Forms.Cursors]::Hand
    $b.BackColor=Ink 'E9EFF6';$b.ForeColor=Ink '203958'
    $b.FlatAppearance.MouseOverBackColor=Ink 'D7E4F2'
    if($style -in 'primary','danger','verified','log'){
        $tone=switch($style){'danger'{'B3142C'}'verified'{'0B6B46'}'log'{'2A3854'}default{'9E2233'}}
        $b.BackColor=Ink $tone;$b.ForeColor=[Drawing.Color]::White
        $b.FlatAppearance.MouseOverBackColor=[Windows.Forms.ControlPaint]::Dark($b.BackColor,0.13)
    }elseif($style -eq 'green'){$b.BackColor=Ink 'DCF2E4';$b.ForeColor=Ink '0A5C36'}
    $b.UseVisualStyleBackColor=$false
    $path=New-Object Drawing.Drawing2D.GraphicsPath
    $path.AddArc(0,0,14,14,180,90);$path.AddArc(($w-14),0,14,14,270,90)
    $path.AddArc(($w-14),($h-14),14,14,0,90);$path.AddArc(0,($h-14),14,14,90,90)
    $path.CloseFigure();$b.Region=[Drawing.Region]::new($path);$path.Dispose()
    $motif=$xmasMotif[$text]
    if($motif -and $script:xmasIcons.ContainsKey($motif)){
        $b.Tag=$motif
        $b.Add_Paint({
            param($sender,$e)
            $img=$script:xmasIcons[$sender.Tag]
            if($img){
                $sz=[int][Math]::Max(12,[Math]::Min(16,$sender.Height*0.44))
                $e.Graphics.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $e.Graphics.DrawImage($img,5,[int](($sender.Height-$sz)/2),$sz,$sz)
            }
        })
    }
    return $b
}
function InputLine($parent,$x,$y,$w,$h,$sz){
    $frame=Part $parent Panel $x $y $w $h
    $frame.BackColor=Ink 'D3DFE6'
    $inner=Part $frame Panel 1 1 ($w-2) ($h-2)
    $tb=Part $inner TextBox 12 8 ($w-26) ($h-14) '' $sz
    $tb.BorderStyle='None'
    $tb.Add_Enter({$this.Parent.Parent.BackColor=Ink '__FOCUS__'})
    $tb.Add_Leave({$this.Parent.Parent.BackColor=Ink 'D3DFE6'})
    return $tb
}
$artWidth=__WIDTH__
$accent='__COLOR__'
$creditText='__CREDIT__'
$creditURL='__URL__'
$screen=[Windows.Forms.Screen]::FromPoint([Windows.Forms.Cursor]::Position).WorkingArea
$artWidth=[Math]::Max(236,[Math]::Min([int]$artWidth,($screen.Width-774)))
$left=$artWidth+14
$f.ClientSize=[Drawing.Size]::new(($artWidth+728),776)
$f.Height=[math]::Min($f.Height,($screen.Height-6))
$f.Width=[math]::Min(($f.Width+$(if($f.ClientSize.Height -lt 776){20}else{0})),($screen.Width-6))
$f.AutoScrollMinSize=[Drawing.Size]::new(($artWidth+728),776)
$f.BackColor=Ink 'EFF3F7'
$edition=if($IsFull){'可加组件版'}else{'无组件版'}
$banner=Part $f Panel $left 8 700 56
$bannerStream=[IO.MemoryStream]::new([Convert]::FromBase64String('__BANNER__'))
$banner.BackgroundImage=[Drawing.Bitmap]::new($bannerStream)
$banner.BackgroundImageLayout='Zoom'
$banner.BackColor=Ink 'FDF9F5'
$banner.AccessibleName='Merry Christmas 2026 · 搜狗输入法圣诞限定界面'
$art=Part $f Panel 0 0 $artWidth 776
$artStream=[IO.MemoryStream]::new([Convert]::FromBase64String('__ART__'))
$art.BackgroundImage=[Drawing.Bitmap]::new($artStream)
$art.BackgroundImageLayout='Zoom'
$art.BackColor=Ink $accent
$art.AccessibleName="搜狗拼音 $VER AI魔改版 $edition  祝大家2026圣诞快乐🎄"
$credit=Part $art LinkLabel 20 718 ($artWidth-36) 42 ("背景图出处  ·  "+$creditText+"  ↗") 9
$credit.BackColor=[Drawing.Color]::Transparent
$credit.LinkColor=[Drawing.Color]::White
$credit.TextAlign='MiddleLeft';$credit.LinkBehavior='HoverUnderline'
$credit.Add_LinkClicked({try{Start-Process -FilePath $creditURL -ErrorAction Stop}catch{$status.Text=$_.Exception.Message}})
$top=Part $f Panel $left 68 700 154
[void](Part $top Label 18 7 216 31 '01   安装位置与组件' 11 '163649' $true)
$state=Part $top Label 236 8 195 30 '' 9.5 $accent $true
$state.TextAlign='MiddleRight'

$btnPlan=ActionButton $top 569 7 113 30 '安装说明' quiet
$tbDest=InputLine $top 18 46 541 36 10
$tbDest.Text=$DefDest
$btnBr=ActionButton $top 574 46 108 36 '更改目录'
$btnBr.Add_Click({
    $d=New-Object Windows.Forms.FolderBrowserDialog
    $d.SelectedPath=$tbDest.Text
    if ($d.ShowDialog($f) -eq 'OK') { $tbDest.Text=$d.SelectedPath }
    $d.Dispose()
})
$chkCloud=$null;$chkOpt=$null;$chkHand=$null
if($IsFull){
    $chkCloud=Part $top CheckBox 19 94 112 26 '云同步' 9.5
    $chkCloud.Checked=$isV11
    $chkHand=Part $top CheckBox 145 94 126 26 '手写输入' 9.5
    $chkOpt=Part $top CheckBox 278 94 164 26 '颜文字与富输入' 9.5
    $cloudHint=if($isV11){'含词库同步。4 个程序按系统策略联网，云候选可能上传输入。'}else{'5 个程序可按系统策略联网。同步未确认，云候选可能上传输入。'}
    $defaultHint=if($isV11){$cloudHint}else{'默认限制联网。勾选云同步后，5 个程序按系统策略联网。'}
    $optionHint=Part $top Label 18 119 421 23 $defaultHint 8.5 '526C7D'
    $chkCloud.Add_CheckedChanged({
        $optionHint.Text=if($chkCloud.Checked){$cloudHint}else{'限制已知搜狗程序联网。手写和颜文字可单独使用。'}
    })
}else{
    [void](Part $top Label 18 95 418 25 '本地拼音与默认皮肤' 10 '26485C' $true)
    [void](Part $top Label 18 119 421 22 '不安装云同步、手写和颜文字扩展。' 8.5 '526C7D')
}
$btnGo=ActionButton $top 449 90 131 33 '开始安装' primary
$btnRemove=ActionButton $top 596 90 86 33 '卸载' danger
$chkPurge=Part $top CheckBox 449 124 235 26 '删除个人本地词库等所有数据' 9.5 'A4172F'
$chkPurge.Checked=$false
$chkPurge.Enabled=$false
$chkPurge.Cursor=[Windows.Forms.Cursors]::Hand
$tools=Part $f Panel $left 348 700 81
$btnOpenCloud=$null
if ($IsFull) {
    $btnOpenSet=ActionButton $tools 18 12 148 36 '输入法设置'
    $btnOpenCloud=ActionButton $tools 190 12 148 36 '登录云同步'
    $btnSkins=ActionButton $tools 362 12 148 36 '皮肤官网'
    $btnHand=ActionButton $tools 534 12 148 36 '打开手写'
}else{
    $btnOpenSet=ActionButton $tools 18 12 320 36 '输入法设置'
    $btnSkins=ActionButton $tools 362 12 320 36 '导入 .ssf'
    $btnHand=$null
}
$trial=Part $f Panel $left 438 700 134
[void](Part $trial Label 18 10 120 31 '03   试试打字' 11 '163649' $true)
$btnDict=ActionButton $trial 354 9 150 31 '导入词库' quiet
function Start-SgDictionary($entry,[string]$path){
    if(!$entry -or ![IO.File]::Exists($entry.tool)){throw '未找到搜狗工具，请先安装或修复。'}
    if(![IO.File]::Exists($path) -or !([IO.FileInfo]$path).Length){throw '请选择非空词库文件。'}
    $ext=[IO.Path]::GetExtension($path).ToLowerInvariant()
    if($ext -eq '.bin'){
        if([Windows.Forms.MessageBox]::Show($f,'将搜狗 BIN 备份合并到当前个人词库，是否继续？','合并词库','YesNo','Question') -ne 'Yes'){return}
        Start-SgEntry $entry $entry.tool ('--appid=userdict --import "'+$path+'"')
    }else{
        if($ext -in '.txt','.dic'){
            if([Windows.Forms.MessageBox]::Show($f,'搜狗会将 TXT 或 Google DIC 转为细胞词库，原文件不变。词频与排序可能变化。若要合并个人词库，请取消并选择搜狗 BIN。继续转换吗？','转换为细胞词库','YesNo','Question','Button2') -ne 'Yes'){return}
            $ll=Join-Path $env:USERPROFILE 'AppData\LocalLow'
            $dirs=@((Join-Path $ll 'SogouPY'))
            $dirs+=@(Get-ChildItem -LiteralPath (Join-Path $ll 'SogouPY.users') -Directory -ErrorAction SilentlyContinue | Where-Object {!($_.Attributes -band [IO.FileAttributes]::ReparsePoint)} | ForEach-Object FullName)
            $name=[IO.Path]::GetFileNameWithoutExtension($path)+'.scel'
            $targets=@($dirs|ForEach-Object {Join-Path $_ ('scd\tmp\'+$name)})
            $old=@{}
            foreach($t in $targets){if([IO.File]::Exists($t)){$old[$t]=[IO.File]::GetLastWriteTimeUtc($t)}}
            $arg='--appid=scdmaker -usr "'+$path+'" -s'
            if($ext -eq '.dic'){$arg+=' -g'}
            $p=Start-SgEntry $entry $entry.tool $arg -PassThru
            $status.Text='正在转换词库，请稍候…'
            $btnDict.Enabled=$false
            try{
                while(!$p.WaitForExit(80)){[Windows.Forms.Application]::DoEvents();if($f.IsDisposed){return}}
                $new=@($targets|Where-Object {[IO.File]::Exists($_) -and [IO.File]::GetLastWriteTimeUtc($_) -ne $old[$_] -and ([IO.FileInfo]$_).Length -gt 9768})
                if($p.ExitCode -ne 0 -or $new.Count -ne 1){throw '没有得到有效的新词库。请检查 TXT 词条格式或 Google DIC 文件，也可从属性设置的词库页导入。'}
                $path=$new[0]
            }finally{$p.Dispose();if(!$f.IsDisposed){$btnDict.Enabled=$true}}
        }elseif($ext -ne '.scel'){throw '仅支持 SCEL、TXT、Google DIC 和搜狗 BIN。'}
        Start-SgEntry $entry $entry.tool ('--appid=scdreg -add "'+$path+'"')
    }
    $status.Text='已请求导入，请以搜狗提示为准。重复词库可选「否」保留。'
}
$btnDict.Add_Click({
    if($script:busy){return}
    $picker=[Windows.Forms.OpenFileDialog]::new()
    try{
        $picker.Title='导入搜狗词库'
        $picker.Filter='支持的词库 (*.scel;*.txt;*.dic;*.bin)|*.scel;*.txt;*.dic;*.bin|细胞词库 (*.scel)|*.scel|文本转细胞词库 (*.txt)|*.txt|Google 转细胞词库 (*.dic)|*.dic|合并个人词库 (*.bin)|*.bin'
        $picker.RestoreDirectory=$true
        if($picker.ShowDialog($f) -ne 'OK'){return}
        Start-SgDictionary (Get-EntryPaths -Refresh) $picker.FileName
    }catch{[void][Windows.Forms.MessageBox]::Show($f,$_.Exception.Message,'导入词库','OK','Warning')}
    finally{$picker.Dispose()}
})
$localSkin=ActionButton $trial 524 9 158 31 '本地皮肤目录' quiet
$localSkin.Add_Click({
    try{
        $dir=Get-SgSkinLocation $env:USERPROFILE
        if(![IO.Directory]::Exists($dir)){throw '还没有本地皮肤目录，请先安装一款 .ssf 皮肤后重试。'}
        Start-Process -FilePath "$env:WINDIR\explorer.exe" -ArgumentList ('"'+$dir+'"') -ErrorAction Stop
        $status.Text=if((Split-Path $dir -Leaf) -eq 'AllSkin'){'已打开本地皮肤目录。'}else{'检测到多个目录，请进入对应账号的 AllSkin。'}
    }catch{[void][Windows.Forms.MessageBox]::Show($f,$_.Exception.Message,'本地皮肤目录','OK','Warning')}
})
$testBox=InputLine $trial 18 45 664 39 15
$testBox.Name='TypingTest'
$testBox.ImeMode='On'
$testHint=Part $trial Label 18 85 337 47 '在框中输入 nihao，按空格选「你好」。只能输入英文时，先关闭大写锁定。' 9 '4B6779'
$editorNote=Part $trial Label 358 84 324 19 '有兴趣做皮肤的朋友可以试试我改的皮肤编辑器' 9.4 '584D77'
$editorNote.TextAlign='MiddleRight'
$editorLink=ActionButton $trial 444 104 238 26 '搜狗输入法皮肤编辑器现代UI版' quiet
$editorLink.BackColor=Ink 'EEE9FF'
$editorLink.ForeColor=Ink '55379A'
$editorLink.FlatAppearance.MouseOverBackColor=Ink 'DED5FF'
$editorLink.Add_Click({
    try{Start-Process -FilePath 'https://github.com/splanternQAQ/SogouImeSkinEditorModernUIVersion' -ErrorAction Stop}
    catch{[void][Windows.Forms.MessageBox]::Show($f,$_.Exception.Message,'打开皮肤编辑器仓库','OK','Warning')}
})
$testBox.Add_TextChanged({
    if($testBox.Text -match '[\u3400-\u9fff]'){$testHint.Text='本框已有中文。关闭安装器后，请在记事本用 Win + 空格切走再切回，复测候选。'; $testHint.ForeColor=Ink '007162'}
    elseif($testBox.Text.Length){$testHint.Text='若直接出现字母，请关闭 Caps Lock，按 Win + 空格选搜狗，再轻按 Shift。';$testHint.ForeColor=Ink '875306'}
    else{$testHint.Text='输入 nihao，按空格选「你好」。安装器不会将试打内容写入日志。';$testHint.ForeColor=Ink '4B6779'}
})
$foot=Part $f Panel $left 578 700 146
[void](Part $foot Label 18 11 156 36 '04   联网与修复' 11 '163649' $true)
$btnNetwork=$null
if($IsFull){$btnNetwork=ActionButton $foot 372 11 164 36 '恢复联网' quiet}
$btnLog=ActionButton $foot 560 11 122 36 '查看日志' log
$status=Part $foot Label 18 49 668 41 '打字没反应、缺少输入法或候选栏不显示时，可先修复，再回到上方试打。' 9 '4B6779'
$status.AutoEllipsis=$true
$btnUndo=ActionButton $foot 18 94 114 38 '恢复中断' quiet
$chkAsk=Part $foot CheckBox 148 96 181 33 '逐步确认安装' 9 '506C7D'
$btnRepair=ActionButton $foot 358 94 150 38 '一键修复' primary
$btnReboot=ActionButton $foot 532 94 150 38 '重启电脑'
$btnReboot.Add_Click({
    if([Windows.Forms.MessageBox]::Show($f,'请先保存工作。确定要在 30 秒后重启电脑吗？可用 shutdown /a 取消。','重启电脑','YesNo','Warning','Button2') -eq 'Yes'){
        & "$env:SystemRoot\System32\shutdown.exe" /r /t 30
    }
})
$tipEntry=New-Object Windows.Forms.ToolTip
$log=New-Object Windows.Forms.TextBox
$txPlan=New-Object Windows.Forms.TextBox
$log.MaxLength=0
$log.Multiline=$true;$txPlan.Multiline=$true
function Show-Details([string]$title,[string]$content) {
    $dlg=[Windows.Forms.Form]::new()
    $dlg.Text=$title;$dlg.StartPosition='CenterParent';$dlg.ClientSize=[Drawing.Size]::new(648,421)
    $dlg.Font=$f.Font;$dlg.Padding=[Windows.Forms.Padding]::new(16);$dlg.BackColor=[Drawing.Color]::White
    $dlg.Icon=$f.Icon
    $dlg.MinimumSize=[Drawing.Size]::new(380,280)
    $txt=Part $dlg TextBox 0 0 648 421
    $txt.Dock='Fill';$txt.Multiline=$true;$txt.ReadOnly=$true;$txt.ScrollBars='Vertical';$txt.BackColor=[Drawing.Color]::White
    $txt.BorderStyle='None';$txt.Font=[Drawing.Font]::new('Microsoft YaHei UI',10);$txt.Text=$content;$txt.Select(0,0)
    [void]$dlg.ShowDialog($f);$dlg.Dispose()
}
function Show-SgGuide {
    $original=Get-PlanText ''
    $lines=$original -split '\r?\n'
    $guide=[Windows.Forms.Form]::new()
    $guide.Text='安装说明'
    $guide.Icon=$f.Icon
    $guide.StartPosition='CenterParent'
    $guide.FormBorderStyle='FixedDialog'
    $guide.ControlBox=$false
    $guide.ShowInTaskbar=$false
    $guide.AutoScaleMode='None'
    $guide.BackColor=Ink 'F2F5FA'
    $screen=[Windows.Forms.Screen]::FromControl($f).WorkingArea
    $gw=[Math]::Min(848,$screen.Width-36)
    $gh=[Math]::Min(780,$screen.Height-72)
    $guide.ClientSize=[Drawing.Size]::new($gw,$gh)
    $guide.Tag=$false
    $guide.Add_FormClosing({
        param($sender,$eventArgs)
        if(!$sender.Tag -and $eventArgs.CloseReason -ne 'WindowsShutDown'){
            $eventArgs.Cancel=$true
        }
    })
    $head=Part $guide Panel 0 0 $gw 107
    $head.BackColor=Ink '172F46'
    $headline=Part $head Label 25 8 ($gw-50) 44 $lines[0] 16 'FFFFFF' $true
    $headline.UseMnemonic=$false
    $nav=@()
    $colors=@('126658','285DA3','965510','674799')
    $pale=@('E2F6F0','E8F1FF','FFF2D7','F0E9FC')
    $titles=@('无组件版','可加组件版','注意事项','常见问题')
    $nw=[int][Math]::Floor(($gw-78)/4)
    for($i=0;$i -lt 4;$i++){
        $navBtn=ActionButton $head (24+($nw+10)*$i) 57 $nw 34 $titles[$i] quiet
        $navBtn.BackColor=Ink $pale[$i]
        $navBtn.ForeColor=Ink $colors[$i]
        $navBtn.FlatAppearance.MouseOverBackColor=Ink 'FFFFFF'
        $nav+=$navBtn
    }
    $bottom=Part $guide Panel 0 ($gh-65) $gw 65
    $copy=ActionButton $bottom 24 13 119 38 '复制原文' quiet
    $copy.Add_Click({
        try{[Windows.Forms.Clipboard]::SetText($original);$this.Text='已复制'}
        catch{$this.Text='复制失败，重试'}
    })
    $dismiss=ActionButton $bottom ($gw-156) 13 132 38 '关闭' primary
    $dismiss.Add_Click({$guide.Tag=$true;$guide.Close()})
    $viewport=Part $guide Panel 0 107 $gw ($gh-172)
    $viewport.BackColor=$guide.BackColor
    $viewport.AutoScroll=$true
    $viewport.TabStop=$true
    $viewport.SuspendLayout()
    $cw=$gw-48-[Windows.Forms.SystemInformation]::VerticalScrollBarWidth
    $tw=$cw-48
    $y=12
    $section=-1
    $flags=[Windows.Forms.TextFormatFlags]'WordBreak,NoPrefix,TextBoxControl'
    foreach($line in $lines[1..($lines.Length-1)]){
        if($line -match '^-{8,}$'){
            if($section -ge 0){$card.Height=$cy+14;$y+=$card.Height+12}
            $section++
            $nav[$section].Tag=$y-12
            $card=Part $viewport Panel 24 $y $cw 2000
            $stripe=Part $card Panel 0 0 5 1
            $stripe.Dock='Left'
            $stripe.BackColor=Ink $colors[$section]
            $sep=Part $card Label 23 0 $tw 10 $line 9 'DAE3EC'
            $sep.Font=[Drawing.Font]::new('Consolas',7,[Drawing.GraphicsUnit]::Pixel)
            $sep.TextAlign='MiddleCenter'
            $cy=13
            continue
        }
        if(!$line.Length){continue}
        $pieces=@($line)
        $bar=$line.IndexOf('/')
        if($section -eq 3 -and $bar -gt 0){$pieces=@($line.Substring(0,$bar+1),$line.Substring($bar+1))}
        foreach($piece in $pieces){
            $size=11.4;$inkColor='2B4156';$strong=$false;$pad=0;$bg='';$gap=10
            if($piece -match '^(无组件版用户|可加组件版用户|\(#)'){
                $size=14.3;$inkColor=$colors[$section];$strong=$true
            }elseif($piece -match '^※|^（注意'){
                $bg=if($section -eq 0){'FDEBE9'}else{$pale[$section]}
                $inkColor=if($section -eq 0){'9A2D35'}else{$colors[$section]}
                $strong=$true;$pad=10
            }elseif($piece -match '^[①②]|^默认切换'){
                $strong=$true;$inkColor=$colors[$section]
            }elseif($piece -match '^不对，你忘了'){
                $inkColor='955516';$size=10.4
            }elseif($section -eq 3 -and $piece.EndsWith('/')){
                $strong=$true;$inkColor=$colors[3];$gap=3
            }elseif($piece -match '^by春灯笼|^2026\.'){
                $inkColor='61798D';$size=10;$gap=1
            }
            $label=Part $card Label 24 $cy $tw 30 $piece $size $inkColor $strong
            $label.TextAlign='TopLeft'
            $label.UseCompatibleTextRendering=$false
            if($bg){$label.BackColor=Ink $bg;$label.Padding=[Windows.Forms.Padding]::new($pad)}
            if($piece -match '^by春灯笼|^2026\.'){$label.TextAlign='MiddleRight'}
            $limit=[Drawing.Size]::new(($tw-2*$pad-8),3000)
            $extent=[Windows.Forms.TextRenderer]::MeasureText($piece,$label.Font,$limit,$flags)
            $label.Height=$extent.Height+2*$pad+4
            $cy+=$label.Height+$gap
        }
    }
    $card.Height=$cy+14
    $viewport.AutoScrollMinSize=[Drawing.Size]::new(0,($y+$card.Height+14))
    $viewport.ResumeLayout($true)
    foreach($navBtn in $nav){
        $navBtn.Add_Click({
            $viewport.AutoScrollPosition=[Drawing.Point]::new(0,[int]$this.Tag)
            [void]$viewport.Focus()
        })
    }
    $guide.Add_Shown({[void]$viewport.Focus()})
    try{[void]$guide.ShowDialog($f)}finally{$guide.Dispose()}
}
$btnPlan.Add_Click({Show-SgGuide})
$btnLog.Add_Click({
    $text=$log.Text
    if(!$text){$path=Join-Path $env:ProgramData 'SGAIInstall\install___MAJOR__.log'
        if(Test-Path -LiteralPath $path){$text=(Get-Content -LiteralPath $path -Encoding UTF8 -Tail 120) -join [Environment]::NewLine}else{$text='本次还没有安装或修复记录。'}}
    Show-Details '安装与修复日志' $text
})
$script:busy=$false
function Set-Working([bool]$on){
    $script:busy=$on
    foreach($c in @($top,$tools,$trial,$btnRepair,$btnReboot,$btnUndo,$chkAsk,$btnLog,$btnNetwork,$btnRestrict,$btnRemove,$credit,$repo)){if($c){$c.Enabled=!$on}}
    $f.UseWaitCursor=$on
    if(!$on){$script:sgProbe=$null;Update-EntryButtons}
}
$f.Add_FormClosing({if($script:busy){$_.Cancel=$true}})

function Get-EntryPaths([switch]$Refresh) {
    $d=Resolve-DestPath $tbDest.Text
    $root=if($d.ok){$d.dest}else{$DefDest}
    $seen=$script:sgProbe
    if($Refresh -or !$seen){$seen=Get-SgInstallState $root $VER}
    if(!$seen.Version -or !$seen.Dir){return $null}
    try{
        $dest=Get-SgKnownDirectory $seen.Dir
        $dir=Assert-SgPlainPath (Join-Path $dest $seen.Version)
        if(![IO.Directory]::Exists($dir)){return $null}
        return @{dir=$dir;dest=$dest;version=$seen.Version;kind=$seen.Kind
            sg=(Join-Path $dir 'SGMyInput.exe');tool=(Join-Path $dir 'SGTool.exe')
            hand=(Join-Path $dest 'Components\HandInput\1.1.0.3449\handinput.exe')
            hasCloud=[IO.File]::Exists((Join-Path $dir 'PersonalCenter.cupf'))}
    }catch{return $null}
}
function Start-SgEntry($Entry,[string]$File,[string]$Arguments,[switch]$PassThru){
    if(!$Entry){throw '未找到搜狗程序。请先安装或重新检测。'}
    $path=Assert-SgPlainPath $File
    if($path -notin @($Entry.tool,$Entry.sg,$Entry.hand) -or ![IO.File]::Exists($path)){throw "缺少程序 $path，请核对当前安装的组件。"}
    $version=if($path -eq $Entry.hand){([Diagnostics.FileVersionInfo]::GetVersionInfo($path).FileVersion -replace '\s','' -replace ',','.')}else{$Entry.version}
    if(!(Test-SgSignedCore $path $version)){throw "无法核实程序的搜狗签名及版本。$path"}
    $opt=@{FilePath=$path;WorkingDirectory=[IO.Path]::GetDirectoryName($path);ErrorAction='Stop'}
    if($Arguments){$opt.ArgumentList=$Arguments}
    if($PassThru){$opt.PassThru=$true}
    Start-Process @opt
}
function Show-SgCurrentSettings {
    $entry=Get-EntryPaths -Refresh
    if(!$entry){throw '未找到正在使用的搜狗安装目录，请先重新检测。'}
    if(!('SgPageCheck' -as [type])){
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
public static class SgPageCheck {
 delegate bool Callback(IntPtr hwnd,IntPtr param);
 [DllImport("user32.dll")] static extern bool EnumWindows(Callback callback,IntPtr param);
 [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd,StringBuilder s,int max);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd,out int pid);
 public static bool Visible(string tool,string ui){
  bool found=false;
  EnumWindows(delegate(IntPtr hwnd,IntPtr param){
   if(!IsWindowVisible(hwnd)) return true;
   var s=new StringBuilder(256);
   if(GetWindowText(hwnd,s,256)==0) return true;
   string title=s.ToString();
   if(!(title.Contains("设置") || title.Contains("我的输入法") || title.Contains("属性"))) return true;
   int pid; GetWindowThreadProcessId(hwnd,out pid);
   try{using(var p=Process.GetProcessById(pid)){
    string file=p.MainModule.FileName;
    found=String.Equals(file,tool,StringComparison.OrdinalIgnoreCase) || String.Equals(file,ui,StringComparison.OrdinalIgnoreCase);
   }} catch {}
   return !found;
  },IntPtr.Zero);
  return found;
 }
}
'@
    }
    $fail=@()
    $nativeFirst=($entry.version -eq '16.11.0.6387' -and (![IO.File]::Exists((Join-Path $env:ProgramData 'SGAIAssistant\Browser\libcef.dll')) -or ![IO.File]::Exists((Join-Path $entry.dir 'SGWebRender.exe'))))
    $order=if($nativeFirst){@($entry.tool,$entry.sg)}else{@($entry.sg,$entry.tool)}
    foreach($exe in $order){
        if(![IO.File]::Exists($exe)){$fail+=('未安装 '+[IO.Path]::GetFileName($exe));continue}
        $arg=if($exe -eq $entry.tool){'--appid=config'}else{'-page=confignormal'}
        try{
            Start-SgEntry $entry $exe $arg
            for($i=0;$i -lt 25;$i++){
                if([SgPageCheck]::Visible($exe,$exe)){$status.Text="已打开 $($entry.version) 设置。";return}
                [Windows.Forms.Application]::DoEvents()
                Start-Sleep -Milliseconds 160
            }
            $fail+=([IO.Path]::GetFileName($exe)+' 未检测到可见设置窗口。')
        }catch{$fail+=$_.Exception.Message}
    }
    throw ($fail -join [Environment]::NewLine)
}
# Shared by the two x64 installers. Any version mismatch must be decided before writing files.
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
function Assert-SgPlainPath([string]$Path) {
    if($Path -notmatch '^[A-Za-z]:\\' -or $Path.Substring(2) -match '[:*?\[\]]|(?:^|\\)\.\.?(?:\\|$)|[ .](?:\\|$)'){throw '需要普通的本地目录，不能含通配符或父路径。'}
    $p=[IO.Path]::GetFullPath($Path).TrimEnd('\')
    if($p.Length -le 3){throw '不能使用磁盘根目录。'}
    $node=$p
    while($node -and $node.Length -gt 3){
        try{
            $attr=[IO.File]::GetAttributes($node)
            if($attr -band [IO.FileAttributes]::ReparsePoint){throw "发现目录链接或重解析点，已停止处理 $node"}
        }catch [IO.FileNotFoundException]{}catch [IO.DirectoryNotFoundException]{}
        $node=[IO.Path]::GetDirectoryName($node)
    }
    return $p
}
function Get-SgKnownDirectory([string]$Path){
    $p=Assert-SgPlainPath $Path
    if([IO.Path]::GetFileName($p) -ne 'SogouInput'){throw '请使用已登记的 SogouInput 专用目录。'}
    foreach($ban in @($env:SystemRoot,$env:ProgramData,(Join-Path $env:USERPROFILE 'AppData'))){
        if($p.StartsWith(($ban.TrimEnd('\')+'\'),[StringComparison]::OrdinalIgnoreCase)){throw '程序目录位于系统或用户配置区，不能自动精简。'}
    }
    return $p
}
function Test-SgSignedCore([string]$File,[string]$Version){
    if(![IO.File]::Exists($File)){return $false}
    $meta=[Diagnostics.FileVersionInfo]::GetVersionInfo($File)
    if(($meta.FileVersion -replace '\s','' -replace ',','.') -ne $Version){return $false}
    $sig=Get-AuthenticodeSignature -LiteralPath $File -ErrorAction Stop
    return ($sig.Status -eq 'Valid' -and $sig.SignerCertificate.Subject -match '(?:^|, )CN="?(?:Beijing Sogou Technology Development Co\., Ltd\.|北京搜狗科技发展有限公司)"?(?:,|$)')
}
function Get-SgInstallState([string]$Target,[string]$Version) {
    $state=[pscustomobject]@{Kind='None';Dir=$Target;Version='';Reason='未发现搜狗安装记录。'}
    $ErrorActionPreference='Stop'
    try {
        $dir=Get-SgKnownDirectory $Target
        $state.Dir=$dir
        $versions=@()
        $dirs=@()
        $mod=$false
        $trace=$false
        $project=$false
        $officialUninstall=$false
        foreach($base in 'HKLM:\SOFTWARE\WOW6432Node','HKLM:\SOFTWARE'){
            $prod=Get-ItemProperty -LiteralPath ($base+'\SogouInput') -ErrorAction SilentlyContinue
            $un=Get-ItemProperty -LiteralPath ($base+'\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input') -ErrorAction SilentlyContinue
            if($prod -or $un){$trace=$true}
            foreach($d in @($prod.'(default)',$un.InstallLocation)){
                if($d){$dirs+=Get-SgKnownDirectory ([string]$d).Trim().Trim('"').TrimEnd('\')}
            }
            foreach($v in @($prod.Version,$un.DisplayVersion)){
                if($v -match '^(\d+\.\d+\.\d+\.\d+)(?:-AI)?$'){$versions+=$Matches[1]}
            }
            if($un.Publisher -match 'AI Modded Build' -and $un.UninstallString -match '\\uninstall\.ps1"?$'){$project=$true}
            if($un.DisplayName -match '(?:魔改|精简版)' -or $un.Publisher -match 'AI Modded Build' -or $un.UninstallString -match 'uninstall\.ps1'){$mod=$true}
            if($un.UninstallString -match '(?i)\\uninstall\.exe(?:["\s]|$)'){$officialUninstall=$true}
        }
        $dirs=@($dirs|Sort-Object -Unique)
        $versions=@($versions|Sort-Object -Unique)
        if($dirs.Count -gt 1 -or $versions.Count -gt 1){throw '搜狗的安装记录互相冲突，请先核对原目录和版本。'}
        if($dirs.Count){$state.Dir=$dirs[0]}
        if($versions.Count){$state.Version=$versions[0]}
        if($dirs.Count -and $versions.Count){
            $baseDir=Assert-SgPlainPath (Join-Path $state.Dir $state.Version)
            $core=Assert-SgPlainPath (Join-Path $baseDir 'SGTool.exe')
            if($mod){
                $record=Assert-SgPlainPath (Join-Path $state.Dir 'SGAI-files.json')
                if(!$project -and ![IO.File]::Exists($record)){throw '检测到第三方修改记录，无法确认来自本项目。请用系统卸载页核对。'}
                if([IO.File]::Exists($record)){
                    $data=[IO.File]::ReadAllText($record)|ConvertFrom-Json -ErrorAction Stop
                    if(!$data.Items -or $data.Version -ne $state.Version -or $data.Location -ne $state.Dir){throw '检测到精简版记录，版本或目录与清单不符，请核对。'}
                }
                if($state.Version -eq $Version){$state.Kind='Same';$state.Reason='已安装本版本，可调整组件或修复。'}
                else{$state.Kind='OtherMod';$state.Reason='当前精简版与安装包版本不同。可换装，换装后请重启。'}
                return $state
            }
            if([IO.File]::Exists($core)){
                $up=Assert-SgPlainPath (Join-Path $baseDir 'PinyinUp.exe')
                $ui=Assert-SgPlainPath (Join-Path $baseDir 'SGMyInput.exe')
                if((Test-SgSignedCore $core $state.Version) -and ((Test-SgSignedCore $up $state.Version) -or ($officialUninstall -and (Test-SgSignedCore $ui $state.Version)))){
                    $state.Kind='Official'
                    $state.Reason='检测到官方版 '+$state.Version+'。将保留个人词库和皮肤，并切换到安装器内置版本。'
                    return $state
                }
                throw '原安装的版本或搜狗数字签名未能核实，请检查安装来源。'
            }
        }
        foreach($location in @($dir,$state.Dir,(Join-Path $env:ProgramFiles 'SogouInput'),(Join-Path ${env:ProgramFiles(x86)} 'SogouInput'))|Sort-Object -Unique){
            if(![IO.Directory]::Exists($location)){continue}
            [void](Get-SgKnownDirectory $location)
            foreach($folder in Get-ChildItem -LiteralPath $location -Directory){
                if($folder.Name -notmatch '^\d+\.\d+\.\d+\.\d+$'){continue}
                [void](Assert-SgPlainPath $folder.FullName)
                if([IO.File]::Exists((Join-Path $folder.FullName 'SGTool.exe'))){
                    $state.Dir=$location;$state.Version=$folder.Name
                    throw '发现搜狗程序文件，但登记信息不完整。先核实原安装，避免覆盖其他版本。'
                }
            }
        }
        foreach($piece in @("$env:SystemRoot\System32\SogouPY.ime","$env:SystemRoot\System32\SogouTSF.ime","$env:SystemRoot\SysWOW64\SogouPY.ime","$env:SystemRoot\SysWOW64\SogouTSF.ime","$env:SystemRoot\System32\IME\SogouPY\SogouImeBroker.exe","$env:USERPROFILE\AppData\LocalLow\SogouPY","$env:USERPROFILE\AppData\LocalLow\SogouPY.users","$env:ProgramData\SogouInput","$env:ProgramData\SGAIAssistant\Browser",'HKCU:\SOFTWARE\SogouInput','HKCU:\SOFTWARE\SogouPY','HKLM:\SYSTEM\CurrentControlSet\Services\SogouSvc','HKLM:\SOFTWARE\Microsoft\CTF\TIP\{E7EA138E-69F8-11D7-A6EA-00065B844310}')){
            if(Test-Path -LiteralPath $piece -ErrorAction SilentlyContinue){$trace=$true;break}
        }
        if($trace){$state.Kind='Trace';$state.Reason='发现先前的使用记录或残留组件，保留原有用户数据。'}
    }catch{$state.Kind='Ambiguous';$state.Reason=$_.Exception.Message}
    return $state
}
# Use the image size mapped in this session. FileVersionInfo can describe the
# replacement on disk even when an application still has the old file open.
function Get-SgLoadedConflict([string]$Version,$Modules) {
    $sizes=@{
        '11.0.0.4909'=@{'SogouPy.ime'=@(9617408,6901760);'SogouTSF.ime'=@(2138112,1593344)}
        '16.11.0.6387'=@{'SogouPy.ime'=@(29237248,15908864);'SogouTSF.ime'=@(5791744,4943872)}
    }
    if(!$sizes.ContainsKey($Version)){return ''}
    foreach($mod in $Modules){
        $path=[string]$mod.FileName
        if($path -match '\\SogouInput\\(\d+\.\d+\.\d+\.\d+)\\(?:Resource|ZipLib64|ZipLib|UIPlugin)\.dll$'){
            if($Matches[1] -ne $Version){return $Matches[1]}
        }elseif($path -match '\\(?:System32|SysWOW64)\\(Sogou(?:Py|TSF)\.ime)(?:\.removed|\.sgai_old(?:_[a-z0-9]+)?)?$'){
            $file=$Matches[1]
            if($mod.ModuleMemorySize -gt 0 -and $sizes[$Version][$file] -notcontains $mod.ModuleMemorySize){
                foreach($v in $sizes.Keys){if($sizes[$v][$file] -contains $mod.ModuleMemorySize){return $v}}
                return '其他版本'
            }
        }
    }
    return ''
}
function Get-SgRuntimeNotice([string]$Version){
    # Inspect only input-related modules in a few common hosts in this session.
    $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
    $names=@('explorer','ChatGPT','ctfmon','notepad','TextInputHost','Code','msedge','chrome')
    $targets=@([Diagnostics.Process]::GetCurrentProcess())
    $targets+=@(Get-Process -Name $names -ErrorAction SilentlyContinue | Where-Object {$_.SessionId -eq $session -and ($_.ProcessName -in 'ctfmon','explorer','ChatGPT' -or $_.MainWindowHandle -ne 0)})
    foreach($app in $targets){
        try{
            $old=Get-SgLoadedConflict $Version $app.Modules
            if($old){return "$($app.ProcessName) 仍加载搜狗 $old。请保存工作并重启 Windows，再切换输入法。"}
        }catch{continue}
    }
    # Only a non-empty pending destination means a replacement. A queued
    # deletion of .removed or a backup is not an active engine.
    $key=Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -ErrorAction SilentlyContinue
    foreach($field in 'PendingFileRenameOperations','PendingFileRenameOperations2'){
        $queue=@($key.$field)
        for($i=1;$i -lt $queue.Count;$i+=2){
            if($queue[$i] -match '\\(?:System32|SysWOW64)\\Sogou(?:PY|TSF)\.ime$'){
                return 'Windows 正等待替换搜狗引擎。请保存工作并重启电脑，再试打。'
            }
        }
    }
    return ''
}
function Update-SgRuntimeNotice {
        $live=(Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\SogouInput' -ErrorAction SilentlyContinue).Version
    if(!$live){$live=$VER}
    $script:runtimeWarning=Get-SgRuntimeNotice $live
    if($script:phase -eq 'reboot' -and !$script:runtimeWarning){$script:runtimeWarning='本次安装需要重启。请先保存工作，重启 Windows 后再试打。'}
}
function Test-SgSessionCtf {
    $session=[Diagnostics.Process]::GetCurrentProcess().SessionId
    return [bool](Get-Process ctfmon -ErrorAction SilentlyContinue | Where-Object SessionId -eq $session)
}
$script:runtimeWarning=''
Update-SgRuntimeNotice
# --- migration files ---
function Get-SgFileDigest([string]$File){
    $h=[Security.Cryptography.SHA256]::Create()
    $stream=[IO.File]::OpenRead($File)
    try{return [BitConverter]::ToString($h.ComputeHash($stream)).Replace('-','')}
    finally{$stream.Dispose();$h.Dispose()}
}
function Test-SgExtraFile([string]$Rel,[string]$OldVersion,[bool]$Replacing) {
    if($Rel -match '^(?:SogouExe\\(?:SogouSvc\.exe|HWSignatureEx\.dll)|(?:Components\\)?(?:SogouComMgr|SGDownload|PinyinUp|SGBizLauncher|SGSmartAssistant)\.exe|Components\\(?:SkinBox\.ico|crashrpt\.exe|shiply\.dll))$'){return $true}
    if($Rel -match '^Components\\AppBox\\(?:recommend\.ini|sa_pandora_list\.ini|sa_pandora_icon\\[\w.-]+\.(?:ico|svg))$'){return $true}
    if($Rel -match '^Components\\(?:biz_center|biz_pdf|isgpet|game_center|systembeautify|SogouFlash|PicFace|SGRender|IChat|SogouComMgr|SGSmartAssistant|SkinBox|HandInput|aivoice_input|large_model_aipic)\\(?:\d+\.\d+\.\d+\.\d+\\)?(?:[\w.-]+\\)*[\w.()-]+\.(?:exe|dll|cupf|scpf|xnet|pak|dat|onnx|model|gguf|bin)$'){return $true}
    if($Rel -match '^Components\\(?:Packages\\)?(?:biz_center|biz_pdf|isgpet|game_center|systembeautify|SogouFlash|PicFace|SGRender|IChat|HandInput)_\d+\.\d+\.\d+\.\d+\.scpf$'){return $true}
    if(!$Rel.StartsWith(($OldVersion+'\'),[StringComparison]::OrdinalIgnoreCase)){return $false}
    $sub=$Rel.Substring($OldVersion.Length+1)
    if($sub -match '^(?:Data\\)?(?:sysmodel\.bin|model\.legacy\.xnet|xnet_(?:enc|dec)_model\.xnet|resort_model\.xnet|lanmodel\.xnet|model\.lm\.xnet|sgim_xnet_lm_wm\.bin|sgim_xgb_name_model\.bin|sgim_gd_umodel\.bin|sgim_gd_bigram\.bin)$'){return $true}
    if($sub -match '^(?:(?:SogouCloud_1|Install_ARM|Install64_ARM|SGBizLauncher|SGDownload|PinyinUp|SogouComMgr|SGSmartAssistant|SogouSmartAssistant|SGWizard|SGIGuideHelper|sgfeedbackhelper|SogouToolkits|screencapture|crashrpt|SGMedalLoader|SkinBox|SGKaomoji|SogouCloud|userNetSchedule|SGWebRender|SGMyInput)\.exe|(?:networkbase_1|Resource_ARM|SearchCand_ARM|SearchCand64_ARM|ZipLib_ARM|ZipLib64_ARM|shiply|sogou_torrent|SGDeviceModule|SogouToolkitsCore|SGSpeechManage|SGSpeechSSR|SGSpeechTranslate|beacon_sdk(?:64)?|qimei(?:64)?|tab_sdk|SGMiniBrowserHelperHost|networkbase|SGCurlHelper|UserExportDll(?:64)?)\.dll|(?:SmartInfo|pandorabox|screencapture|skin_recommend|skin_btn_tips|PersonalCenter|SGKaomoji|richinput)\.cupf|(?:Data\\)?PersonalCenter\.ini|ThirdPassport\.ini|ThirdPassportIcon\\(?:QQ|renren|sina|weixin)\.png|kaomoji_sugg\.bin|RichInput\\richinputconfig\.ini|sgim_gd_cloud_ca_convert\.bin|sgim_gd_smartInfo\.bin|sgim_urlGuide\.bin|UrlSignatureV\.dat|bugly\\(?:(?:x64|x86)\\(?:bugly_extra_handler\.dll|bugly_logger\.dll|client_extension\.dll|crashpad_handler_extension\.exe|crashpad_handler\.exe)|crashpad_handler\.exe))$'){return $true}
    if(!$Replacing){return $false}
    return ($sub -match '^(?:(?:SGTool|SGMyInput|SogouImeRepair|Install64|Uninstall\\Uninstall)\.exe|(?:ImeFunc|SogouTSF|UIPlugin|Resource|SearchCand(?:64)?|sgutil|ImageMagik|HWSignature|Sogoulog(?:64)?|ZipLib(?:64)?)\.dll|SogouPY7\.ime|(?:Trendy)?Skin(?:Dark)?\.dat|(?:Data\\)?sgim_(?!usr|user)[a-z0-9_]+\.bin(?:\.\d+)?|(?:Config|Default|default_repair|Wizard|SetupUi|SoftKeyBoard|RightPopmenu)\.cupf|FlashSkinPreview\.ini|FlashPreview\\[^\\]+\.(?:png|gif|svg))$')
}
function Test-SgSharedExtra([string]$Rel){
    return ($Rel -match '^ShiplyUpdate\\(?:[\w-]+\\)*(?:large_model_aipic|aivoice_input|promotion_mobile_config|suggestion_promotion|systoast_[\w-]+|biz_center|isgpet|game_center|systembeautify|ichat|biz_pdf|sgsmartassistant|sysmodel|ai_model|local_model)(?:[_.-][\w.-]+)?\\(?:[\w.-]+\\)*[\w.()-]+\.(?:exe|bin|xnet|onnx|gguf|dll|model|zip|7z|scpf|pak|dat|cupf)$' -or $Rel -match '^ShiplyUpdate\\(?:[\w.-]+\\)*(?:sysmodel\.bin|model\.legacy\.xnet|SGDownload\.exe|PinyinUp\.exe|SGSmartAssistant\.exe|SGBizLauncher\.exe|shiply\.dll)$')
}
function Resolve-SgBackupPath([string]$Backup){
    $dir=Assert-SgPlainPath $Backup
    $parent=Assert-SgPlainPath (Join-Path (Get-SgStateRoot) 'Migration')
    if([IO.Path]::GetDirectoryName($dir) -ne $parent -or [IO.Path]::GetFileName($dir) -notmatch '^[0-9a-f]{32}$'){throw '迁移备份目录应为 Program Files\SogouAI.InstallState\Migration 下独立的 32 位编号。'}
    return $dir
}
function Undo-SgOfficialExtras([string]$Backup){
    $ErrorActionPreference='Stop'
    $base=Resolve-SgBackupPath $Backup
    $manifest=Assert-SgPlainPath (Join-Path $base 'manifest.json')
    $plan=[IO.File]::ReadAllText($manifest)|ConvertFrom-Json
    $target=Get-SgKnownDirectory $plan.Directory
    if($plan.OldVersion -notmatch '^\d+\.\d+\.\d+\.\d+$'){throw '无法核对备份的原版本。'}
    $shared=Assert-SgPlainPath (Join-Path $env:ProgramData 'SogouInput')
    $restored=0;$skipped=0
    foreach($item in $plan.Items){
        $rel=[string]$item.Path
        if($rel -match '(^\\|[:/]|(?:^|\\)\.\.?(?:\\|$))'){throw '备份清单路径异常。'}
        if($item.Area -eq 'App' -and (Test-SgExtraFile $rel $plan.OldVersion $true)){$parent=$target}
        elseif($item.Area -eq 'Shared' -and (Test-SgSharedExtra $rel)){$parent=$shared}
        else{throw '备份清单包含未识别的项目。'}
        $file=Assert-SgPlainPath (Join-Path $base $item.Id)
        if($item.Id -notmatch '^\d{5,9}\.bak$' -or [IO.Path]::GetDirectoryName($file) -ne $base){throw '备份编号异常。'}
        $dst=Assert-SgPlainPath (Join-Path $parent $rel)
        if(!$dst.StartsWith(($parent+'\'),[StringComparison]::OrdinalIgnoreCase)){throw '恢复目标超出登记目录。'}
        if([IO.File]::Exists($dst)){if((Get-SgFileDigest $dst) -ne $item.Hash){$skipped++};continue}
        if((Get-SgFileDigest $file) -ne $item.Hash){throw ('备份内容校验失败 '+$rel)}
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
        [IO.File]::Copy($file,$dst,$false)
        if((Get-SgFileDigest $dst) -ne $item.Hash){throw ('还原校验失败 '+$rel)}
        $restored++
    }
    return [pscustomobject]@{Restored=$restored;Conflicts=$skipped;Backup=$base}
}
function Move-SgOfficialExtras([string]$Target,[string]$Version,[string]$OldVersion,[string]$Package,[bool]$Cloud,[bool]$Opt,[bool]$Hand,[string]$Backup){
    $ErrorActionPreference='Stop'
    $target=Get-SgKnownDirectory $Target
    $status=Get-SgInstallState $target $Version
    if($status.Kind -notin 'Same','Official','OtherMod' -or $status.Dir -ne $target -or $status.Version -ne $OldVersion){throw '搜狗的安装目录或版本已变化，未精简原文件。'}
    if($OldVersion -notmatch '^\d+\.\d+\.\d+\.\d+$' -or $Version -notin '11.0.0.4909','16.11.0.6387'){throw '版本信息异常。'}
    $base=Resolve-SgBackupPath $Backup
    if([IO.Directory]::Exists($base) -or [IO.File]::Exists($base)){throw '请指定新的迁移备份编号。'}
    $package=Assert-SgPlainPath $Package
    $app=Join-Path $package 'ProgramFiles'
    if(![IO.File]::Exists((Join-Path $app "$Version\SGTool.exe"))){throw '本包的安装文件不完整，原文件未改动。'}
    $keep=New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $sources=@{ProgramFiles=''}
    if($Cloud){$sources['Cloud']=$Version+'\'}
    if($Opt){$sources['Optional']=$Version+'\'}
    if($Hand){$sources['HandInput']='Components\HandInput\'}
    foreach($src in $sources.Keys){
        $top=Join-Path $package $src
        if(![IO.Directory]::Exists($top)){throw "缺少所选组件 $src"}
        foreach($file in Get-SgPlainFiles $top){[void]$keep.Add($sources[$src]+(Get-SgRelative $top $file.FullName))}
    }
    $shared=Assert-SgPlainPath (Join-Path $env:ProgramData 'SogouInput')
    $items=New-Object System.Collections.ArrayList
    $bytes=0L
    foreach($part in @($OldVersion,'SogouExe','Components','ShiplyUpdate','Root')){
        $area='App';$folder=$target
        if($part -eq 'ShiplyUpdate'){$area='Shared';$folder=$shared}
        if($part -eq 'Root'){$files=@(Get-ChildItem -LiteralPath $target -File -Force)}
        else{$files=@(Get-SgPlainFiles (Join-Path $folder $part))}
        foreach($file in $files){
            if($file.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
            $rel=Get-SgRelative $folder $file.FullName
            if($area -eq 'App'){
                if((($part -ne $OldVersion -or $OldVersion -eq $Version) -and $keep.Contains($rel)) -or !(Test-SgExtraFile $rel $OldVersion ($OldVersion -ne $Version))){continue}
                if($file.Length -eq 0 -and $file.Name -in 'SogouSvc.exe','PinyinUp.exe','SGDownload.exe','HWSignatureEx.dll'){continue}
            }elseif(!(Test-SgSharedExtra $rel)){continue}
            [void](Assert-SgPlainPath $file.FullName)
            $id='{0:00000}.bak' -f $items.Count
            [void]$items.Add([pscustomobject]@{Id=$id;Area=$area;Path=$rel;Hash=(Get-SgFileDigest $file.FullName)})
            $bytes+=$file.Length
        }
    }
    [void][IO.Directory]::CreateDirectory($base)
    $plan=[pscustomobject]@{Directory=$target;OldVersion=$OldVersion;Version=$Version;Items=@($items)}
    $tmp=Join-Path $base 'manifest.tmp'
    [IO.File]::WriteAllText($tmp,($plan|ConvertTo-Json -Depth 4),[Text.UTF8Encoding]::new($true))
    [IO.File]::Move($tmp,(Join-Path $base 'manifest.json'))
    foreach($item in $items){
        $parent=if($item.Area -eq 'App'){$target}else{$shared}
        $src=Assert-SgPlainPath (Join-Path $parent $item.Path)
        $out=Join-Path $base $item.Id
        [IO.File]::Copy($src,$out,$false)
        if((Get-SgFileDigest $out) -ne $item.Hash){throw ('备份校验失败，原文件未改动 '+$item.Path)}
    }
    try{
        foreach($item in $items){
            $parent=if($item.Area -eq 'App'){$target}else{$shared}
            $src=Assert-SgPlainPath (Join-Path $parent $item.Path)
            if(!$src.StartsWith(($parent+'\'),[StringComparison]::OrdinalIgnoreCase)){throw '隔离路径超出登记目录。'}
            if((Get-SgFileDigest $src) -ne $item.Hash){throw ('文件正在变化 '+$item.Path)}
            $ro=$false
            try{
                $info=Get-Item -LiteralPath $src -Force
                if($info.IsReadOnly){
                    $copy=Assert-SgPlainPath (Join-Path $base $item.Id)
                    if((Get-SgFileDigest $copy) -ne $item.Hash){throw '备份已变化，保留原文件。'}
                    $info.IsReadOnly=$false
                    $ro=$true
                }
                [IO.File]::Delete($src)
            }catch{
                $problem=$_
                $note=''
                if($ro){
                    try{
                        [void](Assert-SgPlainPath $src)
                        if((Get-SgFileDigest $src) -ne $item.Hash){throw '文件已变化'}
                        $info.IsReadOnly=$true
                    }catch{$note=' 请核对原文件的只读属性。'}
                }
                throw ((Format-SgFailure $problem "[迁移旧文件] $src")+$note)
            }
        }
    }catch{
        $why=$_.Exception.Message
        try{$res=Undo-SgOfficialExtras $base}catch{throw "精简中断，无法完整恢复。备份位于 $base。$why"}
        throw "精简中断，已还原 $($res.Restored) 项，保留 $($res.Conflicts) 项变更。备份位于 $base。$why"
    }
    return [pscustomobject]@{Count=$items.Count;Bytes=$bytes;Backup=$base}
}
$short=($VER.Split('.')[0..1] -join '.')

$tipEntry.ShowAlways=$true
$tipEntry.InitialDelay=260
$tipEntry.ReshowDelay=80
$tipEntry.AutoPopDelay=14000
$script:helpMap=@{}
$script:disabledMap=@{}
function Set-SgHelp($Control,[string]$Text){
    if(!$Control){return}
    $script:helpMap[$Control]=$Text
    $tipEntry.SetToolTip($Control,$Text)
    $Control.AccessibleDescription=$Text
}
function Set-SgAction($Control,[string]$Why=''){
    if(!$Control){return}
    if(!$script:disabledMap.ContainsKey($Control)){
        $shade=Part $Control.Parent Label $Control.Left $Control.Top $Control.Width $Control.Height $Control.Text 9 '747E8C'
        $shade.BackColor=Ink 'E1E5EB';$shade.ForeColor=Ink '646D79';if($Control.Region){$shade.Region=$Control.Region.Clone()}
        $shade.TextAlign='MiddleCenter';$shade.Cursor=[Windows.Forms.Cursors]::Help
        $shade.Visible=$false
        $shade.Add_Click({$status.Text=$this.AccessibleDescription;$tipEntry.Show($this.AccessibleDescription,$this,0,$this.Height,6500)})
        $script:disabledMap[$Control]=$shade
    }
    $shade=$script:disabledMap[$Control]
    $shade.Text=$Control.Text
    $tipEntry.SetToolTip($Control,$script:helpMap[$Control])
    $Control.Enabled=![bool]$Why
    $Control.Visible=![bool]$Why
    $shade.Visible=[bool]$Why
    if($Why){
        $shade.BringToFront()
        $shade.AccessibleDescription=$Why
        $tipEntry.SetToolTip($shade,($script:helpMap[$Control]+[Environment]::NewLine+'暂不可用 · '+$Why))
        $Control.AccessibleDescription=$Why
    }else{$Control.AccessibleDescription=$script:helpMap[$Control]}
}
$flow=Part $f Panel $left 231 700 108
$planTitle=Part $flow Label 18 6 410 26 '02   核对安装计划' 10.5 '183649' $true
$stepInfo=Part $flow Label 435 6 245 26 '等待确认' 9 $accent $true
$stepInfo.TextAlign='MiddleRight'
$summary=Part $flow Label 18 33 666 24 '' 9 '354D63'
$summary.AutoEllipsis=$true
$progress=Part $flow ProgressBar 18 62 664 6
$progress.Minimum=0;$progress.Maximum=12
# 圣诞绿进度条：关掉系统主题后自绘颜色
try{
    if(-not ('Xmas.Native' -as [type])){
        Add-Type -Namespace Xmas -Name Native -MemberDefinition '[DllImport("uxtheme.dll",CharSet=CharSet.Unicode)] public static extern int SetWindowTheme(IntPtr h,string a,string b);[DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h,int m,IntPtr w,IntPtr l);'
    }
    [void][Xmas.Native]::SetWindowTheme($progress.Handle,' ',' ')
    [void][Xmas.Native]::SendMessage($progress.Handle,0x410,[IntPtr]0,[IntPtr]0x1E7A4B)
}catch{}
$lastLine=Part $flow Label 18 72 664 32 '备份原文件  →  精简程序  →  注册输入法  →  配置联网  →  试打验收' 9 '4C6479'
$lastLine.AutoEllipsis=$true
$toolsHint=Part $tools Label 18 49 665 26 '' 8.5 '536B7B'
$modCheck=ActionButton $f ($left+342) 731 142 31 '检查魔改版更新' quiet
$modCheck.ForeColor=Ink $accent
$modApi='https://api.github.com/repos/splanternQAQ/SogouInputMethod_16.11.0.6387_AI_Mod_Ultimate_Lite_Edition'
$modLatest='https://github.com/splanternQAQ/SogouInputMethod_16.11.0.6387_AI_Mod_Ultimate_Lite_Edition/releases/latest'
$modTimer=[Windows.Forms.Timer]::new()
$modTimer.Interval=150
$script:modClient=$null
$script:modRequest=$null
function Get-ModReleaseState($release){
    if(!$release.tag_name -or !$release.published_at -or $release.draft -or $release.prerelease){throw 'invalid release'}
    foreach($label in @($release.tag_name,$release.name)){
        if($label -match '(?i)(?<![a-z0-9])R(\d{1,6})(?![a-z0-9])'){
            if([int]$Matches[1] -gt 4){return 'new'}
            return 'current'
        }
    }
    if([DateTimeOffset]::Parse($release.published_at) -gt [DateTimeOffset]::Parse('2026-12-28T13:07:49Z')){return 'new'}
    return 'current'
}
function Show-ModResult($kind){
    $title='检查魔改版更新'
    switch($kind){
        'new' {
            if([Windows.Forms.MessageBox]::Show($f,'魔改版有更新了，是否前往 GitHub 查看最新 Release？',$title,'YesNo','Information') -eq 'Yes'){
                try{Start-Process -FilePath $modLatest -ErrorAction Stop}
                catch{[void][Windows.Forms.MessageBox]::Show($f,("浏览器未能打开，请手动访问 "+$modLatest),$title)}
            }
            return
        }
        'current' {$msg='当前已是最新版本。'}
        'gone' {$msg='仓库被删了。。。跑路了兄弟跑路了，实在想找最新版可以去b站搜春灯笼，翻到我最老的几个视频就是魔改版的介绍视频，可以在评论区底下疯狂@我，预测未来这一块。'}
        'empty' {$msg='仓库还没有正式发布的版本。'}
        'limit' {$msg='GitHub 暂时限制了访问，请稍后重试。'}
        default {$msg='暂时无法检查更新，请检查网络或稍后重试。'}
    }
    [void][Windows.Forms.MessageBox]::Show($f,$msg,$title,'OK','Information')
}
function Stop-ModRequest {
    $modTimer.Stop()
    if($script:modClient){$script:modClient.Dispose();$script:modClient=$null}
    $script:modRequest=$null
    if(!$modCheck.IsDisposed){$modCheck.Text='检查魔改版更新';$modCheck.Enabled=!$script:busy}
}
$modCheck.Add_Click({
    if($script:busy -or $script:modRequest){return}
    $modCheck.Enabled=$false
    $modCheck.Text='正在检查…'
    try{
        Add-Type -AssemblyName System.Net.Http -ErrorAction Stop
        $script:modClient=[Net.Http.HttpClient]::new()
        $script:modClient.Timeout=[TimeSpan]::FromSeconds(12)
        $script:modClient.MaxResponseContentBufferSize=2097152
        $script:modClient.DefaultRequestHeaders.UserAgent.ParseAdd('SogouLite-Installer/R4')
        $script:modRepoProbe=$false
        $script:modRequest=$script:modClient.GetAsync($modApi+'/releases/latest')
        $modTimer.Start()
    }catch{Stop-ModRequest;Show-ModResult 'error'}
})
$modTimer.Add_Tick({
    if(!$script:modRequest -or !$script:modRequest.IsCompleted){return}
    $modTimer.Stop()
    $response=$null
    $kind='error'
    try{
        $response=$script:modRequest.GetAwaiter().GetResult()
        $code=[int]$response.StatusCode
        if($code -in 404,410){
            $data=$response.Content.ReadAsStringAsync().GetAwaiter().GetResult()|ConvertFrom-Json -ErrorAction Stop
            if(!$data.message){throw 'invalid response'}
            if(!$script:modRepoProbe){
                $script:modRepoProbe=$true
                $script:modRequest=$script:modClient.GetAsync($modApi)
                $modTimer.Start()
                return
            }
            $kind='gone'
        }elseif($code -in 403,429){$kind='limit'}
        elseif($code -eq 200){
            $data=$response.Content.ReadAsStringAsync().GetAwaiter().GetResult()|ConvertFrom-Json -ErrorAction Stop
            if($script:modRepoProbe){if($data.full_name){$kind='empty'}}
            else{$kind=Get-ModReleaseState $data}
        }
    }catch{$kind='error'}
    finally{if($response){$response.Dispose()}}
    Stop-ModRequest
    Show-ModResult $kind
})
$f.Add_FormClosed({Stop-ModRequest;$modTimer.Dispose()})
$repo=Part $f LinkLabel ($left+489) 733 198 26 'GitHub 仓库 · 源码与说明  ↗' 9
$repo.TextAlign='MiddleRight';$repo.LinkColor=Ink $accent;$repo.LinkBehavior='HoverUnderline'
$repo.Add_LinkClicked({
    try{Start-Process -FilePath 'https://github.com/splanternQAQ/SogouInputMethod_16.11.0.6387_AI_Mod_Ultimate_Lite_Edition' -ErrorAction Stop}
    catch{$status.Text='未能打开浏览器，请检查默认浏览器设置。'}
})
$why=Part $f Label ($left+10) 733 330 26 '非官方精简版 · x64 · 圣诞快乐 · 悬停灰键看原因' 8.5 '53677A'
$btnDetect=ActionButton $top 447 7 108 30 '重新检测' quiet
$btnRestrict=ActionButton $foot 184 11 164 36 '断网并清理' green
$script:sgProbe=$null
$script:runStage=0
$script:phase='idle'
Set-SgHelp $chkPurge '仅用于卸载，默认保留资料。勾选后会再弹出红字警告，确认后才会删除本地词库、皮肤、设置和缓存。'
Set-SgHelp $btnRemove '卸载当前安装的精简版，保留个人词库和皮肤。官方版或来源待核实时，打开 Windows 已安装的应用。'
Set-SgHelp $btnPlan '查看安装流程与断网指南。版本差异请看 README。'
Set-SgHelp $btnDetect '重新检查这台电脑上的搜狗版本、安装位置和可用组件。'
Set-SgHelp $tbDest '输入程序目录，自动补齐 SogouInput。请使用专用目录，重装时沿用原位置。'
Set-SgHelp $btnBr '浏览文件夹。可选其他磁盘，不能选择磁盘根目录或系统目录。'
Set-SgHelp $btnGo '核对本次选择并开始安装。重装会移除未勾选的可选组件，个人词库和皮肤保留。'
$cloudCaveat=if($isV11){'账号皮肤可能持续加载。'}else{'16.11 词库同步尚未确认可用。'}
Set-SgHelp $chkCloud ('云相关程序沿用系统出站规则，目标地址不限于登录服务。云候选可能发送输入内容。'+$cloudCaveat)
Set-SgHelp $chkHand '安装离线手写输入，完成后可从这里或开始菜单打开。'
Set-SgHelp $chkOpt '安装原生组件和离线富输入页，从开始菜单搜索「搜狗富输入」。点击复制，无需导入。'
Set-SgHelp $btnOpenSet '打开当前输入法的属性设置。优先使用当前版本的个人中心，缺少组件或打不开时改用原生属性设置。'
Set-SgHelp $btnOpenCloud '打开搜狗原生账号中心。登录后可在设置里核对同步状态。'
Set-SgHelp $btnSkins $(if($IsFull){'在浏览器打开官方图库，支持分类、搜索和翻页。下载后双击 .ssf。'}else{'选择并应用电脑上已有的 .ssf 皮肤文件。'})
Set-SgHelp $btnHand '打开已安装的手写输入面板。'
Set-SgHelp $editorLink '在默认浏览器中打开皮肤编辑器的 GitHub 仓库。'
Set-SgHelp $btnDict '安装 SCEL，转换 TXT 或 Google DIC，合并搜狗 BIN 个人词库。'
Set-SgHelp $localSkin '打开本地 AllSkin 文件夹。多个账号时请进入对应账号目录。'
Set-SgHelp $testBox '输入 nihao，先看候选，再按空格。试打内容不会写入安装日志。'
Set-SgHelp $btnUndo '仅撤销上次未完成的安装。已完成的安装请使用卸载功能。'
Set-SgHelp $chkAsk '在写入前逐项确认程序文件、Windows 输入服务、注册表和联网设置。'
Set-SgHelp $btnNetwork '从同版安装器补回联网组件，核验后恢复云联网。无需重装或另外下载，目标不限于账号服务。'
Set-SgHelp $btnRestrict '先确认词库和皮肤已同步。点击查看可释放的空间，确认后阻断搜狗联网、删除联网组件和缓存。'
Set-SgHelp $btnLog '查看本次运行的详细步骤和错误。没有新日志时显示上次安装记录。'
Set-SgHelp $btnRepair '修复输入无反应、只能打英文、候选缺失或输入法未挂载。只使用安装器内置文件。'
Set-SgHelp $btnReboot '保存工作后再确认重启。倒计时 30 秒内可用 shutdown /a 取消。'
Set-SgHelp $modCheck '仅在点击时访问 GitHub 检查魔改版更新，不自动下载或安装。'
Set-SgHelp $repo '打开项目的 GitHub 仓库，查看说明、源码和反馈入口。'
Set-SgHelp $progress '按实际步骤推进，最后一步是安装自检。'
function Show-SgStep([string]$Line){
    if($Line -match '^\[(\d+)[a-z]?/11\]'){
        $script:installStep=$Line.Trim()
        $n=[int]$Matches[1]
        $script:runStage=$n
        $progress.Value=[math]::Min(11,$n)
        $stepInfo.Text=if($n){"正在执行  $n / 11"}else{'正在准备'}
        $planTitle.Text='02   安装进度'
    }
    if($Line.Trim()){
        $lastLine.Text=$Line.Trim()
        $tipEntry.SetToolTip($lastLine,$lastLine.Text)
    }
}
function Get-SgPolicyHint {
    # A quick clue for the next action. The worker checks the active rules.
    try{
        $h=[IO.File]::ReadAllText("$env:SystemRoot\System32\drivers\etc\hosts")
        $part=[regex]::Match($h,'(?s)# --- Sogou__MAJOR__AI offline guard BEGIN ---(.*?)# --- Sogou__MAJOR__AI offline guard END ---')
        if(!$part.Success){return 'Unknown'}
        if($part.Value -match '(?m)^127\.0\.0\.1 account\.sogou\.com\r?$'){return 'Restricted'}
        return 'Cloud'
    }catch{return 'Unknown'}
}
$script:policyHint=Get-SgPolicyHint
if($chkCloud -and $script:policyHint -eq 'Restricted'){$chkCloud.Checked=$false}
$f.Add_Activated({
    if(!$script:busy){
        $script:sgProbe=$null
        Update-EntryButtons
    }
})
function Update-SgOverview {
    if(!$summary -or $script:busy){return}
    $names=@('拼音双引擎','设置与皮肤')
    if($chkCloud -and $chkCloud.Checked){$names+='云同步'}
    if($chkHand -and $chkHand.Checked){$names+='手写输入'}
    if($chkOpt -and $chkOpt.Checked){$names+='颜文字与富输入'}
    $summary.Text="本次安装  $short    "+($names -join '  ·  ')
    $tipEntry.SetToolTip($summary,$summary.Text)
    if($script:phase -eq 'idle' -and !$log.TextLength){
        $lastLine.Text=if($script:sgProbe.Kind -eq 'Same' -and $script:policyHint -eq 'Restricted'){'检测到限制配置，尚需核验。要移除联网组件和缓存，点击「断网并清理」。'}
            elseif($script:sgProbe.Kind -eq 'Same' -and $script:policyHint -eq 'Cloud'){'登录云同步  →  试打自己的词、检查皮肤  →  关闭设置  →  断网并清理'}
            elseif($chkCloud -and $chkCloud.Checked){'开始安装  →  登录云同步  →  确认资料已下载  →  断网并清理'}
            else{'安装或转换  →  按提示重启  →  试打「你好」。未选择云同步，安装时将尝试限制联网。'}
    }
}
function Update-EntryButtons {
    if($script:busy){return}
    $d=Resolve-DestPath $tbDest.Text
    if($d.ok -and (!$script:sgProbe -or ($script:sgProbe.Kind -in 'None','Trace','Ambiguous' -and $d.dest -ne $script:sgProbe.Dir))){$script:sgProbe=Get-SgInstallState $d.dest $VER}
    $seen=$script:sgProbe
    $e=Get-EntryPaths
    $kind=$seen.Kind
    $seenShort=if($seen.Version){($seen.Version.Split('.')[0..1] -join '.')}else{''}
    $block=''
    if(!$d.ok){$block=$d.why}
    elseif($kind -eq 'OtherMod' -and $seen.Version -notin '11.0.0.4909','16.11.0.6387'){$block='该版本未验证，请先用原版卸载程序卸载。'}
    elseif($kind -eq 'Ambiguous'){$block=$seen.Reason}
    elseif($kind -in 'Same','Official','OtherMod' -and $d.dest -ne $seen.Dir){$block='请点击「重新检测」回到已登记的安装位置。'}
    $stale=if($kind -in 'Same','Trace','None' -and $script:runtimeWarning){$script:runtimeWarning}else{''}
    if(!$block -and $stale -and $script:phase -eq 'reboot'){$block=$stale}
    $state.Text=switch($kind){
        'Official' {"已装官方版  $seenShort"}
        'Same' {"已装精简版  $seenShort"}
        'OtherMod' {"已装精简版  $seenShort"}
        'Ambiguous' {"来源待核实  $seenShort"}
        'Trace' {'仅检测到历史记录'}
        default {if($e){"已找到  $short"}else{"尚未安装  $short"}}
    }
    $btnGo.Text=if($kind -eq 'Official'){"转为 $short 精简版"}elseif($kind -eq 'Same'){'重新安装'}elseif($kind -eq 'OtherMod'){"安装 $short"}else{'开始安装'}
    $tipEntry.SetToolTip($state,($state.Text+'  '+$seen.Version+[Environment]::NewLine+$seen.Dir+[Environment]::NewLine+$seen.Reason))
    $need=if($block){$block}elseif(!$e){"需要先安装 $short，或选择已有的 SogouInput 目录。"}else{''}
    $cloudReason=if($need){$need}elseif(!$e.hasCloud -or ![IO.File]::Exists($e.sg)){'本机尚无登录组件，请先使用同版可加组件安装器点「恢复联网」。'}else{''}
    $handReason=if($need){$need}elseif(!(Test-Path -LiteralPath $e.hand -PathType Leaf)){'没有安装手写。请勾选「手写输入」并重新安装。'}else{''}
    $repairWhy=if($kind -eq 'OtherMod'){"当前 $seenShort 的修复文件在同版本安装器内。"}elseif($kind -eq 'Official'){'当前为官方版，请先用上方按钮转为精简版。'}else{$need}
    Set-SgAction $btnGo $block
    $entryWhy=if($e){''}else{'尚未找到安装目录。请先安装或点「重新检测」。'}
    Set-SgAction $btnOpenSet $entryWhy
    Set-SgAction $btnOpenCloud $entryWhy
    Set-SgAction $btnHand $entryWhy
    Set-SgAction $btnDict $entryWhy
    $testBox.Enabled=!$stale
    Set-SgAction $localSkin $stale
    if($stale){
        $testHint.Text=$stale
        $testHint.ForeColor=Ink '9A4008'
    }elseif($script:wasStale){
        $testHint.Text='在这里和新开的记事本中分别切换搜狗，输入 nihao，按空格选「你好」。'
        $testHint.ForeColor=Ink '4B6779'
    }
    $script:wasStale=[bool]$stale
    Set-SgAction $btnRestrict $(if($kind -in 'Same','OtherMod' -and $e -and $seen.Version -in '11.0.0.4909','16.11.0.6387'){''}else{'请先确认本机安装的是本项目精简版。'})
    Set-SgAction $btnRepair $repairWhy
    Set-SgAction $btnNetwork $(if($kind -eq 'OtherMod'){"请用 $seenShort 可加组件版恢复联网。"}elseif($kind -ne 'Same' -or !$e){'请先安装本版精简版。'}else{''})
    $purgeTarget=$seen.Version+'|'+$seen.Dir
    $canPurge=($kind -in 'Same','OtherMod' -and $e -and $seen.Version -in '11.0.0.4909','16.11.0.6387' -and [IO.File]::Exists((Join-Path $seen.Dir 'SGAI-files.json')))
    if(!$canPurge -or $script:lastPurgeTarget -ne $purgeTarget){$chkPurge.Checked=$false}
    $script:lastPurgeTarget=$purgeTarget
    $chkPurge.Enabled=[bool]$canPurge
    Set-SgAction $btnRemove $(if($kind -in 'Same','Official','OtherMod','Ambiguous'){''}else{'未找到可卸载的搜狗版本。'})
    $pendingInstall=[IO.File]::Exists((Join-Path (Get-SgStateRoot) 'active.json'))
    Set-SgAction $btnUndo $(if(!$pendingInstall){'未发现中断的安装。'})
    Set-SgAction $btnSkins $(if($IsFull){''}else{$entryWhy})
    $toolsHint.Text=if($block){$block}elseif($kind -eq 'Official'){"已识别官方版。转换时会隔离推广、升级器和已知模型，保留用户数据。"}elseif(!$e){'安装后可打开设置和试打。灰色项目可点击查看启用方法。'}elseif($IsFull -and ($handReason -or $cloudReason)){'云组件可点「恢复联网」补回。添加手写请勾选后重新安装。'}else{'可打开设置检查候选和外观，或在下方直接试打。'}
    if(!$block -and $kind -eq 'Same' -and $script:policyHint -eq 'Restricted'){$toolsHint.Text='检测到限制配置，实际效果以规则核验为准。点「恢复联网」补回云组件，再点「登录云同步」。'
        if(!$IsFull){$toolsHint.Text='已阻止搜狗联网。可导入 .ssf，恢复联网请使用同版可加组件安装器。'} }
    elseif(!$block -and $kind -eq 'Same' -and $script:policyHint -eq 'Cloud'){$toolsHint.Text='已检测到云联网配置。登录、核对词库并下载皮肤后，请关闭设置并点「断网并清理」。'}
    if(!$block -and $kind -eq 'OtherMod'){$toolsHint.Text="当前 $seenShort 精简版。设置和卸载针对当前版本，换装 $short 后请重启。"}
    $tipEntry.SetToolTip($toolsHint,$toolsHint.Text)
    if($block){$status.Text=$block;$tipEntry.SetToolTip($status,$block)}
    elseif($script:phase -eq 'idle' -and !$log.TextLength){$status.Text=if($kind -eq 'Same'){'打字异常时，请点「一键修复」。修复只使用本安装器内置文件。'}else{'首次使用请点上方安装按钮。若安装失败，点「查看日志」核对步骤和文件路径。'}}
    if($stale -and $kind -eq 'Same'){$toolsHint.Text='请先重启电脑再试打或修复。仍可查看日志或断网并清理。';$tipEntry.SetToolTip($toolsHint,$toolsHint.Text)}
    Update-SgOverview
}
$btnDetect.Add_Click({
    Update-SgRuntimeNotice
    $tbDest.Text=Find-ExistingSogouDir
    $script:sgProbe=$null
    $script:policyHint=Get-SgPolicyHint
    Update-EntryButtons
    Update-Plan
    if($script:sgProbe -and !$script:wasStale){$status.Text=$script:sgProbe.Version+'  '+$script:sgProbe.Reason}
})
$tbDest.Add_TextChanged({Update-EntryButtons})
if($chkCloud){$chkCloud.Add_CheckedChanged({Update-EntryButtons})}
if($btnHand){$btnHand.Add_Click({
    try{$e=Get-EntryPaths -Refresh;Start-SgEntry $e $e.hand ''}
    catch{[void][Windows.Forms.MessageBox]::Show($f,$_.Exception.Message,'打开手写','OK','Warning')}
})}
function Use-LocalSkin([string]$Path){
    $entry=Get-EntryPaths -Refresh
    if(!$entry -or [IO.Path]::GetExtension($Path) -ne '.ssf' -or !(Test-Path -LiteralPath $Path -PathType Leaf)){throw '请选择有效的 .ssf 文件。'}
    Start-SgEntry $entry $entry.tool ('--appid=skinreg -install "'+$Path+'" -q -nonotify')
    $status.Text='已发出换肤请求，请在试打框中检查效果。'
}
function Open-SogouGallery {
    Start-Process -FilePath 'https://pinyin.sogou.com/skins/' -ErrorAction Stop
    $status.Text='已打开官网。下载后双击 .ssf 换肤，无需恢复联网。'
    try{
        $hostsText=[IO.File]::ReadAllText("$env:SystemRoot\System32\drivers\etc\hosts")
        if($hostsText -match '(?ms)^# --- Sogou(?:11|16)AI offline guard BEGIN ---\r?\n(?:(?!^# ---).)*?^127\.0\.0\.1 pinyin\.sogou\.com\r?$'){
            $status.Text='检测到旧版域名限制。请用已安装版本的新版安装器点一次「断网并清理」，再刷新网页。'
        }
    }catch{}
}
$btnSkins.Add_Click({
    if($IsFull){
        try{Open-SogouGallery}
        catch{$status.Text=$_.Exception.Message}
        return
    }
    $pick=[Windows.Forms.OpenFileDialog]::new();$pick.Filter='搜狗皮肤 (*.ssf)|*.ssf'
    try{if($pick.ShowDialog($f) -eq 'OK'){Use-LocalSkin $pick.FileName}}catch{$status.Text=$_.Exception.Message}finally{$pick.Dispose()}
})
function Test-SogouCloudFiles($entry){
    if(!$entry -or !$entry.hasCloud){return $false}
    $required=@('SGTool.exe','SGMyInput.exe','SogouCloud.exe','userNetSchedule.exe','UserExportDll.dll')
    if($entry.version -eq '16.11.0.6387'){$required+=@('networkbase.dll','SGWebRender.exe','UserExportDll64.dll','Data\PersonalCenter.ini','SGCurlHelper.dll')}
    foreach($name in $required){
        if(!(Test-Path -LiteralPath (Join-Path $entry.dir $name) -PathType Leaf)){return $false}
    }
    return $true
}
function Clear-SgSetupTemp([string]$Path) {
    # Never follow links or remove a caller-selected folder.
    $base=Assert-SgPlainPath (Get-SgExpanded $Path)
    $parent=(Get-SgExpanded $env:TEMP).TrimEnd('\')
    if([IO.Path]::GetDirectoryName($base) -ne $parent -or [IO.Path]::GetFileName($base) -notmatch '^SogouAI__MAJOR___pkg_[0-9a-f]{32}$'){throw '已拒绝非本包临时目录。'}
    if(![IO.Directory]::Exists($base)){return}
    $todo=New-Object 'System.Collections.Generic.Stack[string]'
    $folders=New-Object 'System.Collections.Generic.Stack[string]'
    $todo.Push($base)
    while($todo.Count){
        $cur=Assert-SgPlainPath ($todo.Pop())
        $folders.Push($cur)
        foreach($item in Get-ChildItem -LiteralPath $cur -Force -ErrorAction Stop){
            if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
            $p=Assert-SgPlainPath $item.FullName
            if(!$p.StartsWith(($base+'\'),[StringComparison]::OrdinalIgnoreCase)){throw '临时文件越界，已停止。'}
            if($item.PSIsContainer){$todo.Push($p)}else{[IO.File]::Delete($p)}
        }
    }
    while($folders.Count){[IO.Directory]::Delete((Assert-SgPlainPath ($folders.Pop())),$false)}
}
function Invoke-SgNetworkWorker {
    param($Work,[string]$Target,[string]$VER,[bool]$Online,[string]$exePath,[bool]$Embedded,[string]$Root)
    $ErrorActionPreference='Stop'
    function Stage([int]$pct,[string]$label){
        $Work.Stage=[pscustomobject]@{Value=$pct;Text=$label}
    }
    try{
        Stage 3 '核对安装位置和版本'
        $seen=Get-SgInstallState $Target $VER
        if($seen.Kind -ne 'Same' -or $seen.Dir -ne $Target){throw '登记位置或版本已经改变，请重新检测。'}
        Stage 8 '核对文件版本，计算可释放的磁盘空间…'
        # INSERT_CLOUD_TOOLS
        Assert-SogouTarget $Target $VER
        $registered=Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\SogouInput' -ErrorAction Stop
        if($registered.Version -ne $VER -or !$registered.'(default)' -or $registered.'(default)'.TrimEnd('\') -ne $Target){throw '登记信息不完整，请先进行同版修复。'}
        $plan=Get-SgComponentPlan $Root $Target $VER $env:ProgramData $env:SystemRoot
        $Work.Prompt=Get-SgComponentQuestion $plan $Online $Work.CanRestore
        Stage 10 '请在弹窗中确认操作'
        while(!$Work.Answer){Start-Sleep -Milliseconds 100}
        if($Work.Answer -ne 'Yes'){$Work.Cancelled=$true;return}
        $Work.Prompt=$null
        $seen=Get-SgInstallState $Target $VER
        if($seen.Kind -ne 'Same' -or $seen.Dir -ne $Target){throw '登记位置或版本已经改变，请重新检测。'}
        Assert-SogouTarget $Target $VER
        $registered=Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\SogouInput' -ErrorAction Stop
        if($registered.Version -ne $VER -or !$registered.'(default)' -or $registered.'(default)'.TrimEnd('\') -ne $Target){throw '登记信息不完整，请先进行同版修复。'}
        if($Online){
            if(!$Work.CanRestore){throw '请用同版可加组件版恢复联网。'}
            Stage 12 '正在解包，补回云组件'
            if($Embedded -and (!$Root -or ![IO.Directory]::Exists($Root))){
                $temp=Join-Path $env:TEMP ('SogouAI__MAJOR___pkg_'+[guid]::NewGuid().ToString('N'))
                $Work.Temp=$temp
                $Root=Extract-Payload $temp (!$Online)
                if($Root -ne (Join-Path $temp 'pkg')){throw '解包未生成预期目录。'}
                $Work.Root=$Root
            }
            if($Embedded -and $VER -eq '16.11.0.6387' -and ![IO.File]::Exists((Join-Path $Root 'CEFRuntime\libcef.dll'))){
                $prior=[IO.Path]::GetDirectoryName($Root)
                $Root=Extract-Payload -SkipCef $false
                $Work.Root=$Root
                try{Clear-SgSetupTemp $prior}catch{Write-Warning $_.Exception.Message}
            }
            $plan=Get-SgComponentPlan $Root $Target $VER $env:ProgramData $env:SystemRoot
            if((Get-SgFileDigest (Join-Path $Target "$VER\SGTool.exe")) -ne (Get-SgFileDigest (Join-Path $Root "ProgramFiles\$VER\SGTool.exe"))){throw '主程序与本版不匹配，请用同版安装器修复。'}
            $Work.Components=Restore-SgCloudComponents $plan
            foreach($name in (Get-SogouPolicy $VER $true).Allowed){
                $ref=Join-Path $Root "Cloud\$name"
                if(![IO.File]::Exists($ref)){$ref=Join-Path $Root "ProgramFiles\$VER\$name"}
                if((Get-SgFileDigest (Join-Path $Target "$VER\$name")) -ne (Get-SgFileDigest $ref)){throw ('程序版本不一致，请重新安装以恢复原件。'+$name)}
            }
            Set-SgCloudLink $plan $true
        }
        Stage 15 '正在核对旧规则和程序路径'
        Stage 18 '正在核对防火墙生效状态'
        if(!$Online -and (Test-SogouNetworkPolicy $Target $VER $false)){
            $Work.Rules='已复核本机阻止规则，无需重复写入。'
        }else{
        $Work.RuleChange=$true
        $Work.Rules=Set-SogouNetwork $Target $VER $Online -OnProgress {
            param($done,$total)
            Stage (18+[int](46*$done/[math]::Max(1,$total))) "写入防火墙规则  $done / $total"
        }
        Stage 68 '核对防火墙与域名限制'
        if(!(Test-SogouNetworkPolicy $Target $VER $Online)){throw '规则已写入，未通过生效检查。请检查 Windows 防火墙后重试。'}
        }
        $Work.Verified=$true
        if($Online){
            $Work.Summary=$Work.Components+'已恢复联网。同步完毕后点「断网并清理」。'
        }else{
            Stage 84 '检查账号更新开关和升级程序'
            $warnings=@()
            try{$Work.Updates=Protect-SgUpdates $Target $VER}
            catch{$warnings+='更新开关未全部核对';$Work.Updates=$_.Exception.Message}
            Stage 86 '切换至本地设置，关闭本目录的云后台程序'
            try{Set-SgLegacySettings $Target $VER}catch{$warnings+='设置快捷方式未更新';$Work.Legacy=$_.Exception.Message}
            try{
                $next=Get-SgComponentPlan $Root $Target $VER $env:ProgramData $env:SystemRoot
                if(@($next.Files|Where-Object {$_.Have -and $_.Path -notin @($plan.Files|Where-Object Have|ForEach-Object Path)}).Count){throw '确认后组件发生变化，请重新操作。'}
                if($next.Skipped.Count){$warnings+='个别文件已保留';$Work.Skips=$next.Skipped -join [Environment]::NewLine}
                Stop-SgCloudTasks $next
                Stage 89 '校验并移除联网组件，保留本地词库和皮肤'
                $Work.Components=Remove-SgCloudComponents $next
                $Work.Details=(@($next.Files | Where-Object Have | ForEach-Object {$_.Key}) -join '、')
                Set-SgCloudLink $next $false
            }catch{$warnings+='组件或快捷方式清理未完成';$Work.Failure=$_.Exception.Message}
            Stage 92 '比对并清理可重新下载的网页缓存和缩略图'
            $cacheText=''
            try{
                $c=Clear-SgNetworkCache -Profile $env:USERPROFILE -Shared $env:ProgramData -Target $Target -Confirm:$false
                $cacheText=('清理 {0} 项，释放 {1:N1} MiB。' -f $c.Count,($c.Bytes/1MB))
                if($c.Skipped){$warnings+=('跳过 '+$c.Skipped+' 项，请关闭搜狗设置后重试')}
                $Work.Cache=$cacheText
            }catch{$warnings+='缓存清理未完成';$Work.Cache=$_.Exception.Message}
            Stage 97 '复核本体和联网组件'
            $after=Get-SgComponentPlan $Root $Target $VER $env:ProgramData $env:SystemRoot
            if(@($after.Files|Where-Object Have).Count){$warnings+='仍有联网组件，请关闭相关窗口后重试'}
            $Work.Summary='已阻止已知搜狗程序联网。'+$Work.Components+('本体现占 {0:N2} MB。' -f ($after.Current/1MB))+$cacheText
            if($warnings.Count){$Work.Partial=$true;$Work.Summary+=($warnings -join '，')+'。详见日志。'}
        }
        Stage 100 $Work.Summary
    }catch{
        $Work.Error=$_.Exception.Message
        if($Online -and $Work.RuleChange -and !$Work.Verified){
            try{
                [void](Set-SogouNetwork $Target $VER $false)
                if(!(Test-SogouNetworkPolicy $Target $VER $false)){throw '阻止规则未通过检查'}
                $Work.Error+=' 已恢复断网规则。'
            }catch{$Work.Error+=' 联网状态未确认，请重试断网并清理。'}
        }
        if($Work.Temp -and !$Work.Root -and [IO.Path]::GetDirectoryName($Work.Temp) -eq $env:TEMP.TrimEnd('\') -and [IO.Path]::GetFileName($Work.Temp) -match '^SogouAI__MAJOR___pkg_[a-f0-9]{32}$'){
            try{Clear-SgSetupTemp $Work.Temp}catch{Write-Warning $_.Exception.Message}
        }
    }
}
function Start-SgNetworkJob([bool]$Online){
    if([IO.File]::Exists((Join-Path (Get-SgStateRoot) 'active.json'))){$status.Text='请先恢复上次中断的安装。';return}
    if($script:busy -or $script:netJob){return}
    $entry=Get-EntryPaths -Refresh
    if($entry -and ($entry.kind -notin 'Same','OtherMod' -or ($Online -and $entry.version -ne $VER))){$status.Text='请重新核对版本和联网组件。';return}
    if(!$entry){$status.Text='请重新检测安装位置。';return}
    if($Online -and !$IsFull){$status.Text='请使用同版可加组件版恢复联网。';return}
    $caption=if($Online){'恢复联网'}else{'断网并清理'}
    $pipe=$null
    try{
        Set-Working $true
        $planTitle.Text="02   $caption"
        $stepInfo.Text='正在准备'
        $progress.Value=0;$progress.Maximum=100;$progress.Style='Marquee'
        $summary.Text='操作期间可移动窗口，请等待检查完成。'
        Log ('正在'+$caption+'…')
        $work=[hashtable]::Synchronized(@{Online=$Online;Label=$caption;Verified=$false;Partial=$false;CanRestore=($IsFull -and $VER -eq $entry.version)})
        $pipe=[PowerShell]::Create()
        $code=''
        foreach($name in 'Assert-SgLocalFile','Assert-SgPlainPath','Get-SgKnownDirectory','Test-SgSignedCore','Get-SgInstallState','Get-SgFileDigest','Read-Blob','Extract-Payload','Get-SgExpanded','Clear-SgSetupTemp','Invoke-SgNetworkWorker'){
            $code+='function '+$name+' {'+[Environment]::NewLine+(Get-Command $name -CommandType Function -ErrorAction Stop).Definition+[Environment]::NewLine+'}'+[Environment]::NewLine
        }
        [void]$pipe.AddScript($code).AddStatement().AddCommand('Invoke-SgNetworkWorker').AddArgument($work).AddArgument($entry.dest).AddArgument($entry.version).AddArgument($Online).AddArgument($exePath).AddArgument($Embedded).AddArgument($script:Root)
        $future=$pipe.BeginInvoke()
        $script:netJob=@{Pipe=$pipe;Future=$future;Work=$work}
        $script:netTimer.Start()
    }catch{
        if($pipe){$pipe.Dispose()};$script:netJob=$null
        $progress.Style='Continuous';$progress.Value=0;$progress.Maximum=12
        Set-Working $false;$stepInfo.Text='操作未开始';Log ('操作未开始。'+$_.Exception.Message)
    }
}
function Update-SgNetworkJob {
    $job=$script:netJob
    if(!$job){return}
    $w=$job.Work;$s=$w.Stage
    if($s){
        $stepInfo.Text=("{0}%" -f $s.Value)
        $lastLine.Text=$s.Text
        $status.Text=$s.Text
        if($s.Value -ge 18){$progress.Style='Continuous';$progress.Value=$s.Value}
    }
    if($w.Prompt -and !$w.Asked -and !$job.Future.IsCompleted){
        $w.Asked=$true
        $script:netTimer.Stop()
        $f.UseWaitCursor=$false
        $progress.Style='Continuous';$progress.Value=10
        try{$w.Answer=[string][Windows.Forms.MessageBox]::Show($f,$w.Prompt,$w.Label,'YesNo','Question','Button2')}
        finally{if(!$w.Answer){$w.Answer='No'};$f.UseWaitCursor=$true;$progress.Style='Marquee';$script:netTimer.Start()}
    }
    if(!$job.Future.IsCompleted){return}
    $script:netTimer.Stop()
    try{[void]$job.Pipe.EndInvoke($job.Future)}
    catch{$w.Error=$_.Exception.Message}
    finally{$job.Pipe.Dispose();$script:netJob=$null}
    if($w.Root){$script:Root=$w.Root}
    $progress.Style='Continuous';$progress.Value=0;$progress.Maximum=12
    if($w.Verified){$script:policyHint=if($w.Online){'Cloud'}else{'Restricted'};$progress.Value=12;if($chkCloud){$chkCloud.Checked=$w.Online}}
    $msg=if($w.Cancelled){'已取消。未更改网络规则和组件。'}elseif($w.Error){$w.Label+'未完成。'+$w.Error}elseif(!$w.Verified){'未能核对联网规则，请重试。'}else{$w.Summary}
    try{
        foreach($note in $w.Rules,$w.Updates,$w.Legacy,$w.Components,$w.Details,$w.Skips,$w.Failure,$w.Cache){if($note){Log ([string]$note)}}
        Log $msg
    }finally{
        Set-Working $false
        $stepInfo.Text=if($w.Cancelled){'已取消'}elseif($w.Error -or !$w.Verified){'未完成'}elseif($w.Partial){'部分完成 · 查看日志'}else{'完成 100%'}
        $lastLine.Text=$msg;$status.Text=$msg;$summary.Text='具体操作条目和结果请点「查看日志」。'
        $tipEntry.SetToolTip($status,$msg);$tipEntry.SetToolTip($lastLine,$msg)
        $planTitle.Text="02   $($w.Label)"
        if($w.Error -or $w.Partial){[void][Windows.Forms.MessageBox]::Show($f,($msg+[Environment]::NewLine+$w.Failure),$w.Label,'OK','Warning')}
    }
}
$script:netJob=$null
$script:netTimer=New-Object Windows.Forms.Timer
$script:netTimer.Interval=130
$script:netTimer.Add_Tick({Update-SgNetworkJob})
if($btnNetwork){$btnNetwork.Add_Click({Start-SgNetworkJob $true})}
$btnRestrict.Add_Click({Start-SgNetworkJob $false})
function Get-SetupRoot([bool]$IncludeCef=$false) {
    if($Embedded -and (!$script:Root -or !(Test-Path -LiteralPath $script:Root))){
        $script:Root=Extract-Payload -SkipCef (!$IncludeCef)
    }elseif($Embedded -and $IncludeCef -and $VER -eq '16.11.0.6387' -and ![IO.File]::Exists((Join-Path $script:Root 'CEFRuntime\libcef.dll'))){
        $prior=[IO.Path]::GetDirectoryName($script:Root)
        $script:Root=Extract-Payload -SkipCef $false
        try{Clear-SgSetupTemp $prior}catch{Write-Warning $_.Exception.Message}
    }
    $script:Root=Get-SgExpanded $script:Root
    return $script:Root
}
$btnRepair.Add_Click({
    if($script:busy){return}
    $d=Resolve-DestPath $tbDest.Text
    if(!$d.ok){$status.Text=$d.why;return}
    if(!(Test-Path -LiteralPath (Join-Path $d.dest $VER))){$status.Text='未找到 __LABEL__，请选择原安装位置或先点击「开始安装」。';return}
    if([Windows.Forms.MessageBox]::Show($f,("核对并恢复 __LABEL__ 核心文件、系统输入服务和简体中文键盘。"+[Environment]::NewLine+$d.dest+[Environment]::NewLine+[Environment]::NewLine+$(if($isV11){'使用内置文件。保留个人词库和组件。继续吗？'}else{'使用内置文件。两份 SogouPY.ime 使用内置原生菜单版，原厂签名失效。保留个人词库和组件。修复后请重启。继续吗？'})),'一键修复','YesNo','Question') -ne 'Yes'){return}
    Set-Working $true
    $okRepair=$false
    try {
        $ErrorActionPreference='Stop'
        Log '正在核对安装包和输入法文件…'
        $pkg=Get-SetupRoot
        foreach($name in 'ime_support.ps1','repair___MAJOR__.ps1'){
            . ([scriptblock]::Create((Read-SgPackageScript $pkg $name)))
        }
        Invoke-SogouRepair $pkg $d.dest -NetworkConsent {
            param($why)
            [void](Log ('[修复] 联网限制未确认。'+$why))
            return ([Windows.Forms.MessageBox]::Show($f,($why+[Environment]::NewLine+'搜狗可能联网。是否仅继续修复输入功能？不会开启防火墙或更改联网模式。'),'联网限制未确认','YesNo','Warning','Button2') -eq 'Yes')
        }
        Update-SgRuntimeNotice
        $okRepair=!$script:runtimeWarning
        if($okRepair -and $isV11){Log '文件和注册检查完成。请在本窗口与记事本各切换两次并试打。'}
        elseif($okRepair){Log '修复完成。重启电脑后请右键状态栏测试「全局设置」，再到记事本试打。'}
        else{Log $script:runtimeWarning}
    }catch{
        Log ('修复未完成　'+$_.Exception.Message)
        [void][Windows.Forms.MessageBox]::Show($f,$_.Exception.Message,'修复未完成','OK','Warning')
    }finally{Set-Working $false;Update-EntryButtons}
    $lastLine.Text='修复条目与处理结果请点「查看日志」。'
})
Update-EntryButtons

$btnOpenSet.Add_Click({
    if($script:busy){return}
    try{Set-Working $true;Show-SgCurrentSettings}
    catch{[void][Windows.Forms.MessageBox]::Show($f,$_.Exception.Message,'打开设置页失败','OK','Warning')}
    finally{Set-Working $false}
})
if($btnOpenCloud){
    $btnOpenCloud.Add_Click({
        try{$e=Get-EntryPaths -Refresh
            if($e -and $e.kind -in 'Same','OtherMod' -and (!$e.hasCloud -or ![IO.File]::Exists($e.sg))){
                if($IsFull -and $e.version -eq $VER){Start-SgNetworkJob $true;return}
                throw ('请先用 '+$e.version+' 可加组件版点击「恢复联网」。')
            }
            Start-SgEntry $e $e.sg '-page=personcenter -click -from=statusmenu -login=0 -logonfrom 4'}
        catch{[void][Windows.Forms.MessageBox]::Show($f,$_.Exception.Message,'登录云同步','OK','Warning')}
    })
}

function Log($t) {
    Show-SgStep $t
    if($t.Trim()){$status.Text=$t.Trim()}
    $tipEntry.SetToolTip($status,$status.Text)
    $log.AppendText($t + "`r`n")
    [System.Windows.Forms.Application]::DoEvents()
    # 落盘留档：界面关掉后仍可排查（含计划任务创建结果等关键步骤）
    try {
        if (-not $script:LogFile) {
            $ld = Join-Path $env:ProgramData 'SGAIInstall'
            if (-not (Test-Path -LiteralPath $ld)) { New-Item -ItemType Directory -Path $ld -Force -ErrorAction Stop | Out-Null }
            $script:LogFile = Join-Path $ld 'install___MAJOR__.log'
        }
        Add-Content -LiteralPath $script:LogFile -ErrorAction Stop -Encoding UTF8 -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $t)
    } catch {
        if(!$script:LogFallback){
            $script:LogFallback=$true
            $log.AppendText("无法写入公共日志，关闭安装器前可点「查看日志」查看本次记录。"+[Environment]::NewLine)
        }
    }
}

# ---- 计划文本（界面实时更新）----
function Get-PlanText([string]$raw) {
 return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('77u/5pCc54uX6L6T5YWl5rOVQUnprZTmlLnnsr7nroDniYjlronoo4Xor7TmmI7vvJoNCi0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0NCuaXoOe7hOS7tueJiOeUqOaItw0KDQrigLvlhYjkv53lrZjkuIDkuIvlvZPliY3nmoTlt6XkvZzov5vluqbvvIznhLblkI7miormkJzni5flrpjmlrnljbjovb3lubbkuJTph43lkK/ov4flkI7lho3lvIDlp4vlronoo4XvvIjmnoHlhbbmnoHlhbbmnInlv4XopoHvvIkNCueEtuWQjuOAguOAguOAgueEtuWQjuWwsee7k+adn+S6hu+8jOaXoOe7hOS7tueJiOebtOaOpeW8gOWni+eUqOWwseWlveS6hvCfmIrihpPkuIvpnaLmmK/mg7PopoHkupHkuIrnmoTor43lupPlkoznmq7ogqTnmoTlj6/liqDnu4Tku7bniYjnlKjmiLfpnIDopoHnmoTjgIINCg0K5LiN5a+577yM5L2g5b+Y5LqG57uZ5oiR54K5c3RhcuS6hu+8jOW/q+WOu2dpdGh1YuS4iuW4ruW/meeCuXN0YXLirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZDirZANCi0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0NCuWPr+WKoOe7hOS7tueJiOeUqOaItw0KDQrigLvku47mkJzni5fpgqPph4zojrflj5boh6rlt7HnmoTor43lupPlkoznmq7ogqQNCg0KKuaDs+imgeS4jeeisOWumOaWuemAlOW+hOWwseaLv+WIsOS6keacjeWKoeS4iueahOivjeW6k+WSjOearuiCpOaYr+S4jeWPr+iDveeahO+8jOi/memHjOWIhuS4uuS4pOS4quaDheWGte+8mg0KDQrikaDmiJHku6XliY3noa7lrp7lnKjmnKzmnLrkuIrkuIvov4fmkJzni5flrpjmlrnvvIzkuI3ku4XlnKjmnKzlnLDnlZnkuIvkuobor43lupPvvIzkuZ/kuIvovb3kuoblpb3lh6DkuKrnmq7ogqTvvIzmsqHmnInnurDmvI8NCg0K5Y246L295a6Y54mI77yI6K6w5b6X5L+d55WZ6Ieq5bex55qE5pWw5o2u77yM5LiN6KaB54K55riF6Zmk5pWw5o2u77yJ5bm25LiU6YeN5ZCv5ZCO5YaN5byA5aeL5a6J6KOF77ya55u05o6l54K55a6J6KOF77yM5a6J6KOF5aW95ZCO5L2g5YaN54K5W+mZkOWItuiBlOe9kV3vvIzohJrmnKzkvJroh6rliqjkuIrpmLLngavlopnpmZDliLboh6rliqjmm7TmlrDlkozoh6rlt7HlkI7lj7DkuIvovb3kubHkuIPlhavns5/nmoTkuJzopb/jgILvvIjlhbblrp7mnIDlkI7pg73mmK/nprvnur/niYjvvIzlsLHnnIvkvaDopoHkuI3opoHor43lupPlkoznmq7ogqTkuobvvIkNCg0K4pGh5oiR5piv55yL5Yiw6L+Z5Liq6a2U5pS554mI5rKh5bm/5ZGK5omN5oOz552A5LiL5Zue5p2l55qE77yM5pys5py65LuO5pyq5pyJ5oiR55qE55qu6IKk5ZKM6K+N5bqTDQoNCuebtOaOpeWuieijhemtlOaUueeJiOS5n+ayoemXrumimO+8jOS9huaYr+mcgOimgeS9oOWFiOeCueWHu+S6keacjeWKoei/m+ihjOWuieijhe+8jOW5tuS4lOWuieijheWlveWQjui/mOW+l+WFiOetieWQjOatpe+8iOWFtuWunui/meS4gOWwj+auteaXtumXtOWumOeJiOaQnOeLl+WwseS8muW8gOWni+S5seS4i+S4nOilv+S6hu+8jOS9huaYr+mtlOaUueeJiOeahOWuieijheWZqOS8mumZkOWItu+8iQ0K562J5Yiw6K+N5bqT5ZCM5q2l5a6M5oiQ5ZKM5L2g5LiL6L295aW95LqR56uv55qE55qu6IKk77yM5L2g5YaN54K55Ye7W+mZkOWItuiBlOe9kV3vvIzov5nmoLflsLHlvbvlupXmiormkJzni5fkuIvovb3lkozmm7TmlrDlsIHmrbvkuobjgIINCi0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0NCu+8iOazqOaEj+KYou+4j++8muS6keerr+earuiCpOacieS6m+aXtuWAmeWKoOi9veS4jeWHuuadpeaXoOmdnuS4pOenjeWPr+iDve+8muimgeS5iOWumOaWuee9keermWh0dHBzOi8vcGlueWluLnNvZ291LmNvbS9za2lucy/pobXpnaLlnY/kuobvvIzopoHkuYjmnKzlnLDpmLLngavlopnpmLvmraLkuobjgILlkI7pnaLkuIDnp43mg4XlhrXprZTmlLnniYjnmoTlronoo4Xlmajlj6/ku6XmgaLlpI3ogZTnvZHvvIkNCg0K6buY6K6k5YiH5o2i6L6T5YWl5rOV55qE5b+r5o236ZSu5pivV0lOK+epuuagvO+8jOW9k+eEtuS9oOWPr+S7peWcqOi+k+WFpeazleiuvue9rumHjOS7peWPiuezu+e7n+eahOi+k+WFpeazleiuvue9rumHjOiHquihjOabtOaUueOAgg0KLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLQ0KKCNgT+KAsinlt7Lnn6XnmoTlj6/og73lh7rnjrDnmoTpl67popjvvJoNCg0K5paH5Lu26KKr5Y2g55SoL+i/meenjeaDheWGteW+l+WNuOi9veWumOeJiOWGjemHjeWQr+WGjeWuieijhe+8jOi+k+WFpeazleWunumZheaYr+azqOWFpeS9oOiDveaJk+Wtl+eahOavj+S4queql+WPo+adpeaYvuekuuWAmemAieagj+eahCrmiYDku6XkvaDkuI3ljbjovb3kuI3ph43lkK/vvIzms6jlhaXlsLHkvJrmrovnlZnvvIzogIzkuJTlkK/nlKjmlrDnmoTms6jlhaXkuZ/mmK/ku6Xlho3mrKHnmbvlvZXkuLrliY3mj5DnmoTjgILph43lkK/op6PljYPmhIF+DQoNCuWboOS4uueUqOaIt+WQjeiiq+ezu+e7n+e8qeWGmeS6hu+8jOWvvOiHtOWuieijheWZqOayoeazleWuieijheWIsOato+ehrueahOS9jee9ri/ov5nkuKrlupTor6Xlt7Lnu4/ooqvkv67lpI3kuobvvIzkvYbmmK/op6blj5Hljp/lm6DmnInngrnmgKrvvIzluIzmnJvkvaDkuI3opoHpgYfliLANCg0K57uG6IOe6K+N5bqT5rKh5rOV5a+85YWlL+W3suS/ruWkje+8jOeOsOWcqOWPjOWHu3NjZWzmlofku7blupTor6Xpg73kvJrlvLnnqpfnhLblkI7nm7TmjqXngrnmmK/lsLHooYzkuobjgIINCg0K5omT5a2X5Y+q5pyJ6Iux5paH77yM5rKh5rOV5YiH5Lit5paHL+i/meS4quinpuWPkeadoeS7tuS5n+W+iOivoeW8gu+8jOmaj+acuuS8muWNoeWHuuadpe+8jOWlveWcqOS9oOWPquimgeWkmuWIh+WHoOasoei+k+WFpeazleWwseWkp+amgueOh+iDveino+WGs+OAgg0KDQrmiZPmuLjmiI/mg7PmiZPlrZflj5HnjrDovpPlhaXms5XlnKjpl6rng4HvvIznnIvotbfmnaXkuIDljaHkuIDljaHnmoQv6Z2e5bi457uP5YW455qE6L6T5YWl5rOV5YCZ6YCJ5qCP6Lef5ri45oiP56qX5Y+j5oqi572u6aG26Zeu6aKY77yM5peg6K665paw6ICB5ri45oiP6YO95pyJ5Y+v6IO96Kem5Y+R77yMTUPnmoTor53kvaDlj6/ku6XkuIvkuIDkuKrovpPlhaXms5Xkv67lpI3vvIzkuIDpg6jliIbmg4XlhrXkuIvlj6/ku6XpgJrov4forqnlhajlsY/nmoTmuLjmiI/lj5jmiJDnqpflj6PljJbop6PlhrPvvIzkvYbmmK/op6PlhrPkuI3kuobpgqPlsLHnnJ/msqHlip7ms5XkuobvvIzov5nkuKrmmK/ovpPlhaXms5XlkozmuLjmiI/nmoTpgILphY3pl67popjjgIINCg0K55qu6IKk55qE5ZCE56eN6ZSZ6K+v5Yqg6L29L+WcqOehruS/neearuiCpOaWh+S7tuWujOaVtOaXtui/mOWPkeeUn+i/meenjeaDheWGteeahOivneWwseW7uuiurumHjeijhei+k+WFpeazleacrOS9k+S6hu+8jOWQjOagt+W7uuiuruWNuOi9veW5suWHgOWFiO+8jOaIkeS7peWJjeinpuWPkei/h++8jOS9huaYr+S4uuS6huaQnumtlOaUueeJiOWkmuasoeWNuOi9vSvph43lkK/lsLHmsqHlho3lh7rnjrDov4fkuobjgIINCg0KYnnmmKXnga/nrLwNCjIwMjYuMTIuMjgNCg0KDQoNCg0KDQoNCg==')).TrimStart([char]0xFEFF)
}
function Update-Plan { $txPlan.Text = Get-PlanText $tbDest.Text;Update-SgOverview }

# ---- 关键步骤确认 ----
function Confirm-Step([string]$title, [string]$text) {
    if (-not $chkAsk.Checked) { return $true }
    $r = [System.Windows.Forms.MessageBox]::Show($text, $title, 'YesNo', 'Warning')
    return ($r -eq 'Yes')
}

$tbDest.Add_TextChanged({ Update-Plan })
foreach ($c in @($chkCloud, $chkOpt, $chkHand)) {
    if ($c) { $c.Add_CheckedChanged({ Update-Plan }) }
}
Update-Plan

function Get-SgRemoveScript([string]$Root,[string]$Version){
    if($Version -notin '11.0.0.4909','16.11.0.6387'){throw '未支持该版本，请核对安装器。'}
    $file=if($Version -eq $VER){'uninstall.ps1'}else{'uninstall_other.ps1'}
    return Read-SgPackageScript $Root $file
}
function Assert-SgRemoveTarget([string]$Dir,[string]$Version){
    $seen=Get-SgInstallState $Dir $Version
    if($seen.Kind -ne 'Same' -or $seen.Dir -ne $Dir -or $seen.Version -ne $Version){throw '请点「重新检测」，核对当前精简版的版本和目录。'}
    $reg=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input' -ErrorAction Stop
    if(!$reg.InstallLocation -or $reg.InstallLocation.TrimEnd('\') -ne $Dir -or $reg.UninstallString -notmatch '\\uninstall\.ps1"?$'){throw '找不到匹配的精简版卸载记录，已停止。'}
}
function Confirm-SgRemoval([string]$Version,[string]$Dir,[bool]$Purge) {
    $dlg=New-Object Windows.Forms.Form
    try{
        $dlg.Text=if($Purge){'确认卸载并删除数据'}else{'确认卸载'}
        $dlg.FormBorderStyle='FixedDialog'
        $dlg.StartPosition='CenterParent'
        $dlg.ShowInTaskbar=$false
        $dlg.MaximizeBox=$false
        $dlg.MinimizeBox=$false
        $dlg.AutoScaleMode='None'
        $dlg.BackColor=[Drawing.Color]::White
        $dlg.ClientSize=[Drawing.Size]::new(516,280)
        $tone=if($Purge){'B3142C'}else{'193246'}
        [void](Part $dlg Label 22 14 475 32 "本机现在安装的版本是：$Version" 12 $tone $true)
        $location=Part $dlg Label 22 46 473 27 $Dir 9.5 '566678'
        $location.AutoEllipsis=$true
        if($Purge){
            $warning='本次卸载将会完全卸载搜狗输入法以及相关的任何数据，你确定吗？'
            $detail='将删除当前用户的本地词库、设置、皮肤和缓存，以及本输入法的共享资料。历史皮肤备份将保留。此操作不可撤销。其他用户的个人目录、外部自存文件和云端数据不受影响。'
        }else{
            $warning='你确定要卸载吗？本次卸载不会删除个人本地词库和默认皮肤文件夹下的皮肤。'
            $detail='将关闭搜狗、移除本版程序、输入法登记和本项目的网络规则。请先保存工作，卸载后重启电脑。'
        }
        [void](Part $dlg Label 22 78 472 60 $warning 11 $tone $true)
        [void](Part $dlg Label 22 140 472 74 $detail 10 $tone)
        $no=ActionButton $dlg 232 224 100 38 '取消'
        $yes=ActionButton $dlg 342 224 152 38 $(if($Purge){'确认卸载并删除'}else{'确认卸载'}) danger
        $no.DialogResult='Cancel'
        $yes.DialogResult='Yes'
        $dlg.CancelButton=$no
        $dlg.AcceptButton=$no
        $dlg.ActiveControl=$no
        return ($dlg.ShowDialog($f) -eq 'Yes')
    }finally{$dlg.Dispose()}
}
function Invoke-SgRemoveInstalled {
    if($script:busy){return}
    $ErrorActionPreference='Stop'
    $started=$false
    $worker=$null
    $message=''
    $title='卸载未完成'
    try{
        $current=Get-SgInstallState (Find-ExistingSogouDir) $VER
        if($current.Kind -notin 'Same','OtherMod' -or $current.Version -notin '11.0.0.4909','16.11.0.6387'){
            if($current.Kind -in 'Official','Ambiguous','OtherMod'){
                $status.Text="已请求打开系统卸载页，请选择搜狗输入法 $($current.Version) 并确认卸载。"
                Start-Process -FilePath 'ms-settings:appsfeatures' -ErrorAction Stop
                return
            }
            throw '未检测到可卸载的搜狗输入法。'
        }
        $target=@{dest=$current.Dir}
        $removeVersion=$current.Version
        Assert-SgRemoveTarget $target.dest $removeVersion
        $purge=[bool]($chkPurge.Enabled -and $chkPurge.Checked)
        $chkPurge.Checked=$false
        $confirmed=$removeVersion+'|'+$target.dest
        if($script:lastPurgeTarget -ne $confirmed){throw '当前卸载目标已改变，请重新检测。'}
        $confirmed+='|'+[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        if(!(Confirm-SgRemoval $removeVersion $target.dest $purge)){return}
        Assert-SgRemoveTarget $target.dest $removeVersion
        $started=$true
        Set-Working $true
        $progress.Style='Marquee'
        $planTitle.Text='卸载精简版'
        $stepInfo.Text='核对安装记录'
        Log ('准备卸载 '+$removeVersion+'  '+$target.dest)
        $code=Get-SgRemoveScript (Get-SetupRoot) $removeVersion
        Assert-SgRemoveTarget $target.dest $removeVersion
        $worker=[PowerShell]::Create()
        [void]$worker.AddScript($code).AddParameter('Dest',$target.dest).AddParameter('Quiet',$true).AddParameter('FromWizard',$true)
        if($purge){[void]$worker.AddParameter('PurgeData',$true).AddParameter('ConfirmedTarget',$confirmed)}
        $future=$worker.BeginInvoke()
        $cursor=0
        $issues=0
        do{
            $done=$future.IsCompleted
            while($cursor -lt $worker.Streams.Information.Count){
                $line=[string]$worker.Streams.Information[$cursor].MessageData
                $cursor++
                if(!$line.Trim()){continue}
                if($line -match '^\[(\d)/7\]'){
                    $progress.Style='Continuous'
                    $progress.Value=[int][Math]::Floor(([int]$Matches[1]-1)*$progress.Maximum/7)
                    $stepInfo.Text=$Matches[1]+' / 7'
                }
                if($line -match '失败|被占用|未移除'){$issues++}
                Log $line
            }
            if(!$done){[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 80}
        }while(!$done)
        try{[void]$worker.EndInvoke($future)}
        finally{
            foreach($note in $worker.Streams.Warning){Log ('提示  '+$note.Message);$issues++}
            foreach($err in $worker.Streams.Error){Log ('错误  '+$err.ToString());$issues++}
        }
        if($worker.InvocationStateInfo.State -ne 'Completed'){throw '卸载未正常结束。'}
        $after=Get-SgInstallState $target.dest $removeVersion
        if($after.Kind -in 'Same','Ambiguous','OtherMod','Official'){$issues++;Log ('仍有安装记录或文件，请核对。'+$after.Reason)}
        $script:phase='reboot'
        $script:runtimeWarning='卸载后请保存工作并重启电脑，再安装其他版本。'
        $script:policyHint=Get-SgPolicyHint
        $title=if($issues){'卸载有提示'}else{'卸载完成'}
        $message=$title+'。请点「查看日志」核对具体条目，保存工作后重启电脑并检查默认输入法。'
        $progress.Value=$progress.Maximum
    }catch{
        $message='卸载未完成。'+$_.Exception.Message+' 详情请点「查看日志」。'
    }finally{
        if($worker){$worker.Dispose()}
        if($started){
            $progress.Style='Continuous'
            Set-Working $false
            $stepInfo.Text=$title
        }
    }
    if($message){
        Log $message
        $lastLine.Text=$message
        $status.Text=$message
        $tipEntry.SetToolTip($lastLine,$message)
        $icon=if($title -eq '卸载完成'){'Information'}else{'Warning'}
        [void][Windows.Forms.MessageBox]::Show($f,$message,$title,'OK',$icon)
    }
}
$btnRemove.Add_Click({Invoke-SgRemoveInstalled})

$btnUndo.Add_Click({
    if($script:busy){return}
    if([Windows.Forms.MessageBox]::Show($f,'将按相反顺序撤销上次中断的安装。已被其他程序改动的文件会保留。请先关闭搜狗程序，是否继续？','恢复中断的安装','YesNo','Warning','Button2') -ne 'Yes'){return}
    try {
        Set-Working $true
        Resume-SgRollback
        $status.Text='安装记录已清理，请重新检测并核对输入法。'
    } catch {
        Log $_.Exception.Message
        $status.Text='恢复未完成，请查看日志并保留备份。'
    } finally {Set-Working $false;Update-EntryButtons}
})

function Get-SgSkinLocation([string]$Profile){
    $ll=Join-Path $Profile 'AppData\LocalLow'
    $profiles=Join-Path $ll 'SogouPY.users'
    $legacy=Join-Path $ll 'SogouPY\AllSkin'
    $found=@()
    if([IO.Directory]::Exists($profiles)){
        foreach($account in Get-ChildItem -LiteralPath $profiles -Directory -Force -ErrorAction Stop){
            if($account.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
            $path=Join-Path $account.FullName 'AllSkin'
            if([IO.Directory]::Exists($path)){$found+=$path}
        }
    }
    if([IO.Directory]::Exists($legacy)){
        if($found.Count){return $ll}
        return $legacy
    }
    if($found.Count -gt 1){return $profiles}
    if($found.Count -eq 1){return $found[0]}
    return (Join-Path $profiles '00000001\AllSkin')
}
function Assert-SgConversionTarget($Seen,[string]$Target,[string]$Version){
    $dir=Get-SgKnownDirectory $Target
    if($Seen.Kind -notin 'Same','Official','Trace','None','OtherMod'){throw $Seen.Reason}
    if($Seen.Dir -ne $dir -and $Seen.Kind -in 'Official','Same','OtherMod'){throw '检测到安装位置变化，请重新检测。'}
    if($Seen.Kind -eq 'OtherMod'){
        if($Seen.Version -notin '11.0.0.4909','16.11.0.6387'){throw '不支持直接替换此版本。'}
        Assert-SgRemoveTarget $dir $Seen.Version
        $record=Assert-SgPlainPath (Join-Path $dir 'SGAI-files.json')
        $data=[IO.File]::ReadAllText($record)|ConvertFrom-Json -ErrorAction Stop
        if(!$data.Items -or $data.Version -ne $Seen.Version -or $data.Location -ne $dir){throw '原版清单与登记信息不一致，请在系统中核对。'}
    }elseif($Seen.Kind -ne 'Official'){Assert-SogouTarget $dir $Version}
    if([IO.Directory]::Exists($dir)){
        foreach($entry in Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction Stop){
            if($entry.Name -notmatch '^\d+\.\d+\.\d+\.\d+$'){continue}
            if($entry.Name -notin @($Version,$Seen.Version) -and [IO.File]::Exists((Join-Path $entry.FullName 'SGTool.exe'))){throw '发现第三个版本，请先核对安装目录。'}
        }
    }
}
function Format-SgFailure($Problem,[string]$Context) {
    $ex=$Problem.Exception
    $baseError=$ex.GetBaseException()
    $code=$baseError.HResult -band 65535
    $hint=switch($code){
        5 {'访问被拒绝。请检查目录写入权限及安全软件的拦截记录。若涉及旧版 DLL，先切换其他输入法并重启后再试。'}
        32 {'文件正被其他程序使用。请切换到其他输入法，关闭相关窗口再重试。'}
        33 {'文件已被锁定，请关闭使用该文件的程序后重试。'}
        112 {'磁盘空间不足，请检查系统盘和目标盘剩余空间。'}
        206 {'路径过长，请改用较短的本地安装目录。'}
        2 {'找不到文件。请查看下方路径，核对解包结果。'}
        3 {'找不到目录。请核对安装目录和临时目录。'}
        default {''}
    }
    if($baseError -is [Management.Automation.PSSecurityException]){$hint='脚本执行被系统策略阻止，请核对脚本信任与组织策略。'}
    $detail=if($code -in 5,32,33){$baseError.Message}else{$ex.Message}
    if($hint){$detail="$hint [系统码 $code] "+$detail}
    return "$Context $detail"
}
function Stop-SgLocalPrograms([string]$Target){
    $service=$null
    if(Get-Service -Name 'SogouSvc' -ErrorAction SilentlyContinue){
        $key=Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\SogouSvc' -ErrorAction Stop
        $path=[Environment]::ExpandEnvironmentVariables([string]$key.ImagePath)
        if($path -notmatch ('^"?'+[regex]::Escape($Target+'\SogouExe\SogouSvc.exe')+'"?(?:\s|$)')){throw '发现其他目录的搜狗服务，请核对安装位置。'}
        $service=Get-Service -Name 'SogouSvc' -ErrorAction Stop
        if($service.Status -ne 'Stopped'){Stop-Service -InputObject $service -ErrorAction Stop}
    }
    $names=@($procs)+@('Install64','SogouWin10Setup','SGBizLauncher','SGWizard','handinput','SGFeedbackHelper','SGIGuideHelper')
    foreach($p in Get-Process -Name $names -ErrorAction SilentlyContinue){
        $path=$p.Path
        if(!$path -or $p.Id -eq $PID -or $p.SessionId -ne [Diagnostics.Process]::GetCurrentProcess().SessionId){continue}
        if($path.StartsWith(($Target+'\'),[StringComparison]::OrdinalIgnoreCase) -or
           ($path -in @("$env:SystemRoot\System32\IME\SogouPY\SogouImeBroker.exe","$env:SystemRoot\SysWOW64\IME\SogouPY\SogouImeBroker.exe"))){
            Stop-Process -InputObject $p -Force -ErrorAction SilentlyContinue
        }
    }
    Start-Sleep -Milliseconds 650
    return [bool]$service
}
function Start-SgConversion($Seen,[string]$Target,[string]$Version,[string]$Source,[bool]$Cloud,[bool]$Opt,[bool]$Hand,$Transaction){
    $ErrorActionPreference='Stop'
    Assert-SgConversionTarget $Seen $Target $Version
    $prepared=New-SgInstallPlan $Transaction $Source $Cloud $Opt $Hand
    if(![IO.File]::Exists((Join-Path $Source "ProgramFiles\$Version\SGTool.exe"))){throw '缺少输入法引擎。'}
    foreach($path in @("$Version\PinyinUp.exe","$Version\SGDownload.exe",'SogouExe\SogouSvc.exe','SogouExe\HWSignatureEx.dll','Skins')){
        [void](Assert-SgPlainPath (Join-Path $Target $path))
    }
    Log '[1/11] 核对安装位置，关闭本目录的搜狗程序…'
    $hadService=Stop-SgLocalPrograms $Target
    $backup=$null
    if($Seen.Kind -in 'Official','Same','OtherMod'){
        $where=Join-Path (Get-SgStateRoot) ('Migration\'+$Transaction.Info.Id)
        Add-SgRecord $Transaction @{Kind='Migration';Backup=$where}
        Log '正在备份已识别的推广、模型、旧引擎和未选择的组件…'
        $backup=Move-SgOfficialExtras $Target $Version $Seen.Version $Source $Cloud $Opt $Hand $where
        Log ("已隔离 $($backup.Count) 项。备份目录  "+$backup.Backup)
    }
    return [pscustomobject]@{Items=$prepared.Items;Plan=$prepared;Removed=$backup;Service=$hadService}
}
function Disable-SgOldStartup([string]$Target,[bool]$HadService){
    if($HadService){
        $result=& "$env:SystemRoot\System32\sc.exe" delete SogouSvc 2>&1
        if($LASTEXITCODE -notin 0,1060,1072){throw ('搜狗服务注销失败 '+($result -join ' '))}
        Log '已注销此目录的搜狗更新服务。'
    }
    $match='^"?'+[regex]::Escape($Target+'\')+'(?:[\w.-]+\\)*(?:SogouExe|SGDownload|SogouSvc|PinyinUp|SGBizLauncher|SogouComMgr|SGSmartAssistant)\.exe"?(?:\s|$)'
    foreach($root in 'HKLM:\SOFTWARE\WOW6432Node','HKLM:\SOFTWARE','HKCU:\SOFTWARE'){
        foreach($sub in 'Run','RunOnce'){
            $rk=$root+'\Microsoft\Windows\CurrentVersion\'+$sub
            $rp=Get-ItemProperty -LiteralPath $rk -ErrorAction SilentlyContinue
            if(!$rp){continue}
            foreach($prop in $rp.PSObject.Properties){
                if($prop.Name -notmatch '^PS' -and [string]$prop.Value -match $match){
                    Remove-ItemProperty -LiteralPath $rk -Name $prop.Name -ErrorAction Stop
                    Log ('已清理搜狗自启项 '+$prop.Name)
                }
            }
        }
    }
    foreach($task in Get-ScheduledTask -ErrorAction SilentlyContinue){
        if(@($task.Actions).Count -eq 1 -and $task.Actions[0].Execute -match $match){
            Unregister-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath -Confirm:$false -ErrorAction Stop
            Log ('已清理搜狗任务 '+$task.TaskName)
        }
    }
}
function Invoke-SgSelectedInstall {
    if($script:busy){return}
    $destR = Resolve-DestPath $tbDest.Text
    if (-not $destR.ok) {
        [System.Windows.Forms.MessageBox]::Show($destR.why, $CN_TITLE, 'OK', 'Error') | Out-Null; return
    }
    $dest = $destR.dest
    $script:sgProbe=Get-SgInstallState $dest $VER
    $sgBefore=$script:sgProbe
    $chkPurge.Checked=$false
    Update-SgRuntimeNotice
    Update-EntryButtons
    if(!$btnGo.Enabled){[void][Windows.Forms.MessageBox]::Show($f,$status.Text,'暂时无法安装','OK','Warning');return}
    Update-Plan
    $label=if($sgBefore.Kind -eq 'Official'){'官方版'}else{'精简版'}
    $prompt=if($sgBefore.Version){"本机已安装搜狗输入法 $($sgBefore.Version)（$label）。是否确定安装 $VER（$edition）？"}else{"是否确定安装搜狗输入法 $VER（$edition）？"}
    $review=$prompt+[Environment]::NewLine+[Environment]::NewLine+$summary.Text+[Environment]::NewLine+$dest+[Environment]::NewLine+[Environment]::NewLine+
        '将关闭搜狗进程，备份并替换系统输入文件，更新并核对防火墙和 hosts，再注册并设置默认输入法。未勾选的可选组件会被移除。'+[Environment]::NewLine
    $preflight=Get-SgNetworkNotice
    if($preflight){$review+='【联网预检】'+$preflight+' 安装器不会开启防火墙。限制失败时可选择继续，搜狗可能联网。'+[Environment]::NewLine}
    if(!$isV11){$review+='右键「全局设置」使用原生属性页。两份 SogouPY.ime 已修改，原厂签名失效，安装后请重启。'+[Environment]::NewLine}
    if($chkCloud -and $chkCloud.Checked){$review+='云相关程序按系统策略出站，目标不限于登录。云候选可能上传输入内容。'+[Environment]::NewLine}
    else{$review+='将尝试限制已知搜狗程序联网，重装会移除已装的云组件。'+[Environment]::NewLine}
    if($script:sgProbe.Kind -eq 'OtherMod'){$review+="将从 $($script:sgProbe.Version) 换成 $VER。会备份已识别的旧引擎文件，个人词库和皮肤保留。换装后请重启电脑。"+[Environment]::NewLine}
    if($script:sgProbe.Kind -eq 'Official'){$review+="已检测到官方 $($script:sgProbe.Version)，将备份并隔离已知推广、升级及模型文件，再安装 $VER。"+[Environment]::NewLine}
    if([Windows.Forms.MessageBox]::Show($f,($review+'已保存工作并确定继续吗？'),'确认本次安装','YesNo','Question','Button2') -ne 'Yes'){return}
        if (-not (Confirm-Step '第 1 步：复制程序文件' ("即将把程序文件复制到：`n" + $dest + "`n`n· 会更新本体并移除未选择的组件，请使用专用目录`n· 目标目录会被创建`n`n继续吗？"))) { return }
        if (-not (Confirm-Step '第 2 步：写入系统输入法文件' (
"即将往 Windows 目录里写输入法核心文件：`n" +
"  C:\Windows\System32\   SogouPY.ime / SogouTSF.ime`n" +
"  C:\Windows\SysWOW64\  SogouPY.ime / SogouTSF.ime`n" +
"  两处 IME\SogouPY\SogouImeBroker.exe`n`n" +
"· 会先停掉 ctfmon（这些文件可能被它加载着）`n" +
        "· 本次替换的文件先独立备份到 Program Files\SogouAI.InstallState"+[Environment]::NewLine +
        "· 逐个核对新旧文件，写入失败时按记录恢复"+[Environment]::NewLine +
        "· 文件仍被占用时停止安装，请重启后重试"+[Environment]::NewLine +
"继续吗？"))) { return }
    if (!(Confirm-Step '第 3 步：联网设置' '将先配置并核对防火墙与 hosts。限制未生效时可选择继续安装或撤销。继续吗？')){return}
        if (-not (Confirm-Step '第 4 步：写入注册表' (
"即将新增/覆盖这些注册表位置（搜狗输入法本体）：`n" +
"  HKLM\SOFTWARE\Microsoft\CTF\TIP\{E7EA138E-...}`n" +
"  HKLM\SOFTWARE\Classes\CLSID\{E7EA138E-...}（含 32 位视图）`n" +
"  HKLM\SOFTWARE\WOW6432Node\SogouInput`n`n" +
"· 不碰 HKCU 里你个人的输入习惯、皮肤、模糊音设置`n" +
"· 全部逐项直写并回读校验（不用 .reg 导入，避免被安全软件拦）`n`n" +
"继续吗？"))) { return }
    $crossVersion=($sgBefore.Version -and $sgBefore.Version -ne $VER)
    $change=$null
    $tx=$null
    $script:runStage=0
    $planTitle.Text='02   安装进度'
    $script:phase='running'
    $script:installStep='安装准备'
    $failureText=''
    $progress.Value=0
    $stepInfo.Text='正在准备'
    $lastLine.Text='核对内置文件和安装目录'
    Set-Working $true
    $btnGo.Enabled = $false; $tbDest.Enabled = $false; $btnBr.Enabled = $false
    foreach ($c in @($chkCloud, $chkOpt, $chkHand)) { if ($c) { $c.Enabled = $false } }
    $useCloud = ($null -ne $chkCloud -and $chkCloud.Checked)
    $useHand = ($IsFull -and $chkHand -and $chkHand.Checked)
    $useOpt = ($null -ne $chkOpt -and $chkOpt.Checked)
    $ok = $true
    $imeState = 'ok'
    $ErrorActionPreference = 'Stop'
    try {
        if ($Embedded) {
            Log '[0/11] 正在解包内置安装文件…'
            [void](Get-SetupRoot $useCloud)
            Log '      解包完成'
        }
        $ErrorActionPreference = 'Stop'
        . ([scriptblock]::Create((Read-SgPackageScript $Root 'ime_support.ps1')))
        Assert-SogouImeFiles $Root
        $current=Get-SgInstallState $dest $VER
        if($current.Kind -ne $sgBefore.Kind -or $current.Dir -ne $sgBefore.Dir -or $current.Version -ne $sgBefore.Version){throw '安装信息已改变，请重新检测。'}
        $tx=New-SgTransaction $dest $VER
        $tx.NetworkConsent={
            param($why)
            [void](Log ('[联网限制未通过] '+$why))
            $msg=$why+[Environment]::NewLine+[Environment]::NewLine+
                '搜狗可能访问网络，包括上传输入内容或下载资源。安装器不会开启防火墙，也不会强制覆盖冲突的 hosts。'+[Environment]::NewLine+
                '选「是」继续安装，保留已有防护，之后可用「断网并清理」重试。选「否」停止安装并尝试回滚。'
            return ([Windows.Forms.MessageBox]::Show($f,$msg,'联网限制未确认，仍要继续安装吗？','YesNo','Warning','Button2') -eq 'Yes')
        }
        $change=Start-SgConversion $current $dest $VER $Root $useCloud $useOpt $useHand $tx
        $verDir=Join-Path $dest $VER
        Log '[2/11] 正在写入并校验所选程序和组件…'
        Install-SgFiles $tx $change.Plan.AppPlan
        Install-SgFiles $tx $change.Plan.Runtime
        Assert-SgFiles $change.Items
        Log '[2c/11] 防更新占位...'
        $phDirs = @($verDir, (Join-Path $dest 'SogouExe'))
        foreach ($pd in $phDirs) { New-Item $pd -ItemType Directory -Force | Out-Null }
        # 注意：SogouExe.exe 是状态栏/候选栏 UI 宿主（随包安装），绝不能占位；
        # 只封纯更新链（PinyinUp/SGDownload）与纯守护（SogouSvc/HWSignatureEx）。
        foreach ($ph in @((Join-Path $verDir 'PinyinUp.exe'), (Join-Path $verDir 'SGDownload.exe'),
                          (Join-Path (Join-Path $dest 'SogouExe') 'SogouSvc.exe'),
                          (Join-Path (Join-Path $dest 'SogouExe') 'HWSignatureEx.dll'))) {
            try{New-SgPlaceholder $tx $ph}
            catch{throw (Format-SgFailure $_ "[更新程序占位] $ph")}
        }
        Log '      更新程序不安装，关键路径已留只读占位'



        $sgExtraNames=@("$VER\PinyinUp.exe","$VER\SGDownload.exe",'SogouExe\SogouSvc.exe','SogouExe\HWSignatureEx.dll')
        Log '[3/11] 写入已备份的系统文件并校验两个架构…'
        Install-SgSystem $tx $change.Plan
        if($crossVersion -or $script:runtimeWarning -or ($change.Plan.ImePlan | Where-Object Before)){$imeState='reboot'}
        Log '[4/11] 正在配置并核对防火墙与 hosts…'
        Log (Start-SgInstallPolicy $tx $dest $VER $useCloud)
        Invoke-SgRegistration $tx $Root $dest
        $tipOK = Test-Path 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\CTF\TIP\{E7EA138E-69F8-11D7-A6EA-00065B844310}\LanguageProfile\0x00000804\{E7EA138F-69F8-11D7-A6EA-00065B844311}'
        $productKey=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\SogouInput' -ErrorAction Stop
        if($productKey.Version -ne $VER -or $productKey.'(default)'.TrimEnd('\') -ne $dest -or !$tipOK){throw '注册信息与内置引擎不匹配，请查看日志后修复。'}
        try {
            $immSig = '[DllImport("imm32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr ImmInstallIME(string lpszIMEFileName, string lpszLayoutText);'
            $imm = Add-Type -MemberDefinition $immSig -Name 'SGAI__MAJOR__Imm' -Namespace 'Win32' -PassThru -ErrorAction Stop
            $hkl = $imm::ImmInstallIME('SogouPY.ime', '搜狗拼音输入法')
            if ($hkl -ne [IntPtr]::Zero) { Log '      经典输入法布局已注册（老程序兼容）' }
            else { Log '      [提示] 经典布局注册返回空（可能已注册过），不影响 TSF 主路径' }
        } catch { Log ('      [提示] 经典布局注册失败：' + $_.Exception.Message) }

        # 官方注册助手：写入「每用户」CTF 装配（HKCU Assemblies）。
        # 只写 HKLM TIP + 语言列表不够——TSF 按每用户装配枚举，缺了它装完不出现在列表。
        Log '[5/11] 正在运行注册助手并复查输入服务…'
        Invoke-SgInstallHelpers $tx $change.Plan $useCloud
        Log '[6/11] 准备皮肤目录...'
        try {
            $skinLib = Join-Path $dest 'Skins'
            New-Item -ItemType Directory -Force -Path $skinLib | Out-Null
            $skinBase=Get-SgSkinLocation $env:USERPROFILE
            [void](Assert-SgPlainPath $skinBase)
            New-Item -ItemType Directory -Force -Path $skinBase | Out-Null
            Log ('      皮肤目录已就绪：自己的皮肤放 ' + $skinLib + '，双击 .ssf 即可换肤')
            try {
                $wsSkin = New-Object -ComObject WScript.Shell
                $lnkSkin = $wsSkin.CreateShortcut((Join-Path $dest '皮肤目录（C盘皮肤列表）.lnk'))
                $lnkSkin.TargetPath = $skinBase
                $lnkSkin.Description = '本机皮肤目录。多账号请进入对应账号的 AllSkin 文件夹。'
                $lnkSkin.Save()
                $sgExtraNames+='皮肤目录（C盘皮肤列表）.lnk'
                Log '      安装目录里已建「皮肤目录（C盘皮肤列表）」快捷方式'
            } catch { Log ('      [提示] 皮肤目录快捷方式创建失败：' + $_.Exception.Message) }
        } catch { Log ('      [警告] 皮肤目录创建失败：' + $_.Exception.Message) }

        Log '[7/11] 复核本次安装的联网限制…'
        Assert-SgNetwork $dest $VER $useCloud $tx
        $script:policyHint=if($tx.NetworkWarning){'Unknown'}elseif($useCloud){'Cloud'}else{'Restricted'}
        $updateVerified=$false
        try{Log (Protect-SgUpdates $dest $VER);$updateVerified=$true}
        catch{Log ('更新保护未完整通过。'+$_.Exception.Message)}
        Log '[8/11] 已写入联网规则，稍后核对生效状态。'

        Log '[9/11] 建立开始菜单快捷方式...'
        $smDir = Join-Path ([Environment]::GetFolderPath('CommonStartMenu')) 'Programs\搜狗输入法'
        New-Item $smDir -ItemType Directory -Force | Out-Null
        $ws = New-Object -ComObject WScript.Shell
        $sgSet = Join-Path $verDir 'SGMyInput.exe'
        if (-not (Test-Path $sgSet)) { $sgSet = Join-Path $verDir 'SGTool.exe' }
        if (Test-Path $sgSet) {
            $lnk = $ws.CreateShortcut((Join-Path $smDir '设置.lnk'))
            if($isV11){$lnk.TargetPath=$sgSet}
            else{
                $lnk.TargetPath = Join-Path $verDir 'SGTool.exe'
                $lnk.Arguments='--appid=config'
            }
            $lnk.WorkingDirectory = $verDir
            $lnk.Description = '搜狗输入法原生设置面板（输入 / 皮肤等）'
            $lnk.Save()
            if ($useCloud -and (Test-Path (Join-Path $verDir 'PersonalCenter.cupf'))) {
                $lnkCloud = $ws.CreateShortcut((Join-Path $smDir '登录云同步.lnk'))
                $lnkCloud.TargetPath = $sgSet; $lnkCloud.WorkingDirectory = $verDir
                $lnkCloud.Arguments = '-page=personcenter -click -from=statusmenu -login=0 -logonfrom 4'
        $lnkCloud.Description = '搜狗账号登录与词库同步（原生面板里的账号中心）'
                $lnkCloud.Save()
            }
        }
        Set-SogouHandShortcut $smDir $dest $useHand
        Set-SgDailyShortcut $smDir $dest $VER $useOpt
        if($useOpt){Log '请从开始菜单打开「搜狗富输入 · 颜文字与符号」，搜索后点击复制。'}
        $cloudShortcut=Join-Path $smDir '登录云同步.lnk'
        if(!$useCloud -and (Test-Path -LiteralPath $cloudShortcut) -and $ws.CreateShortcut($cloudShortcut).TargetPath -eq (Join-Path $verDir 'SGMyInput.exe')){
            Remove-Item -LiteralPath $cloudShortcut -Force -ErrorAction SilentlyContinue
        }
        Log '      快捷方式完成'

        Log '[10/11] 登记当前用户的输入法和默认配置...'
        try {
            $tipStr = '0804:{E7EA138E-69F8-11D7-A6EA-00065B844310}{E7EA138F-69F8-11D7-A6EA-00065B844311}'
            $list = Get-WinUserLanguageList -ErrorAction Stop
            $zh = $list | Where-Object { $_.LanguageTag -in 'zh-CN','zh-Hans','zh-Hans-CN' } | Select-Object -First 1
            if(!$zh){$zh=(New-WinUserLanguageList 'zh-CN')[0]; [void]$list.Add($zh)}
            if ($zh -and -not ($zh.InputMethodTips -contains $tipStr)) {
                [void]$zh.InputMethodTips.Add($tipStr)
                Set-WinUserLanguageList $list -Force -ErrorAction Stop
                Log '      已把搜狗加入当前用户的输入法列表'
            } else { Log '      输入法列表已包含搜狗' }
            Set-WinDefaultInputMethodOverride -InputTip $tipStr -ErrorAction Stop
            Log '      已将搜狗设为当前用户默认输入法'
        } catch { Log ('      [提示] 更新输入法列表失败：' + $_.Exception.Message) }
        try {
            Get-Process ctfmon -ErrorAction SilentlyContinue | Where-Object SessionId -eq ([Diagnostics.Process]::GetCurrentProcess().SessionId) | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 800
            Start-Process "$env:SystemRoot\System32\ctfmon.exe" -WindowStyle Hidden -ErrorAction Stop
            if (Test-SgSessionCtf) { Log '      已刷新输入法框架（ctfmon），仍需在目标应用试打' }
            else { Start-Process "$env:SystemRoot\System32\ctfmon.exe" -ErrorAction SilentlyContinue; Log '      已重启输入法框架（ctfmon）' }
        } catch { Log ('      [提示] 刷新输入法框架失败：' + $_.Exception.Message) }

        Log '[11/11] 保存维护清单，不再复制安装器。'
        Save-SgFileRecord $dest $VER $change.Items $sgExtraNames -Transaction $tx
        Assert-SgRegistration
        Assert-SgFiles $change.Plan.System
        Complete-SgTransaction $tx
        if(!$isV11 -and !$useCloud){
            try{Log (Remove-SgCef $env:ProgramData)}
            catch{Log ('CEF 清理未完成。'+$_.Exception.Message+' 请关闭搜狗设置后再点断网并清理。')}
        }
        try{Disable-SgOldStartup $dest $change.Service}catch{Log ('旧启动项清理未完成 '+$_.Exception.Message)}
    } catch {
        $ok = $false
        $failureText=Format-SgFailure $_ $script:installStep
        Log ('[错误] ' + $failureText)
        if($tx){
            try{Undo-SgTransaction $tx;Log '已按记录撤销本次文件、注册值及联网策略更改。'}
            catch{$failureText+=' '+$_.Exception.Message;Log $failureText}
        }
    } finally {
        # 兜底：不管成败，都要把输入法框架（ctfmon）拉回来
        if ($script:runStage -ge 3 -and -not (Test-SgSessionCtf)) {
            try {
                Start-Process "$env:SystemRoot\System32\ctfmon.exe" -WindowStyle Hidden -ErrorAction Stop
                Log '      已把输入法框架（ctfmon）拉回来'
            } catch { }
        }
    }
    if ($ok) {
        Set-Working $true
        try {
        Log ''
        Log '---- 安装后自检 ----'
        # Avoid launching or force-closing a settings process in the elevated installer.
        Log '设置面板仅核对程序文件，请在重启或试打后手动打开设置验证。'
        $checks = @()
        if($useCloud){$checks += ,@('原生云组件齐全（未验证账号状态）',(Test-SogouCloudFiles (Get-EntryPaths -Refresh)))}
        $checks += ,@('所选组件与安装计划一致',(
            ((Test-Path -LiteralPath (Join-Path $verDir 'PersonalCenter.cupf')) -eq $useCloud) -and
            ((Test-Path -LiteralPath (Join-Path $verDir 'SGKaomoji.exe')) -eq $useOpt) -and
            ((Test-Path -LiteralPath (Join-Path $dest 'Components\HandInput\1.1.0.3449\handinput.exe')) -eq $useHand)))
        $left=@('shiply.dll','model.legacy.xnet','Data\sysmodel.bin','SGSmartAssistant.exe','SGDownload.exe','SGBizLauncher.exe','sgim_gd_bigram.bin','sgim_gd_umodel.bin')|Where-Object{
            $path=Join-Path $verDir $_
            [IO.File]::Exists($path) -and (Get-Item -LiteralPath $path).Length -gt 0
        }
        $checks += ,@('已知推广、升级器及模型未启用',(!$left))
            $checks += ,@('系统代理文件更新完成',$(try{Assert-SgFiles $change.Plan.System;$true}catch{$false}))
        $imeOk = $false
        try { Assert-SogouImeFiles $env:SystemRoot; $imeOk = $true }
        catch { Log ('      ' + $_.Exception.Message) }
        if($imeOk){
            foreach($arch in 'System32','SysWOW64'){
                foreach($n in 'SogouPY.ime','SogouTSF.ime'){
                    if((Get-SgFileDigest "$Root\$arch\$n") -ne (Get-SgFileDigest "$env:SystemRoot\$arch\$n")){$imeOk=$false}
                }
            }
        }
        $checks += ,@('系统输入法架构正确（x64 / x86）', $imeOk)
        $panel=if($isV11){'SGMyInput.exe'}else{'SGTool.exe'}
        $checks += ,@("本地属性设置 $panel", (Test-Path (Join-Path $verDir $panel)))
        $checks += ,@('界面模块 UIPlugin.dll', (Test-Path (Join-Path $verDir 'UIPlugin.dll')))
        $checks += ,@('官方默认皮肤 Skin.dat', (Test-Path (Join-Path $verDir 'Skin.dat')))
        $checks += ,@('本地 URL 词库 sgim_url.bin', (Test-Path (Join-Path $verDir 'sgim_url.bin')))
            $regOk=$false
            try{Assert-SgRegistration;$regOk=$true}catch{Log $_.Exception.Message}
        $checks += ,@('输入服务路径正确（x64 / x86）', $regOk)
        $asmOk = $false
        try {
            $tips = (Get-WinUserLanguageList -ErrorAction Stop).InputMethodTips
            $asmOk = [bool]($tipStr -and ($tips -contains $tipStr))
        } catch {}
        $checks += ,@('当前用户已启用搜狗拼音', $asmOk)
        if ($useHand) { $checks += ,@('手写输入快捷方式', (Test-Path (Join-Path $smDir '手写输入.lnk'))) }
        $uiHost = Join-Path (Join-Path $dest 'SogouExe') 'SogouExe.exe'
        $uiHostOk = (Test-Path $uiHost) -and ((Get-Item $uiHost -ErrorAction SilentlyContinue).Length -gt 0)
        $checks += ,@('配套程序 SogouExe.exe 已就位', $uiHostOk)
        $guardOk = $true
        foreach ($g in @((Join-Path (Join-Path $dest 'SogouExe') 'SogouSvc.exe'),
                         (Join-Path (Join-Path $dest 'SogouExe') 'HWSignatureEx.dll'))) {
            if ((Test-Path $g) -and ((Get-Item $g).Length -gt 0)) { $guardOk = $false }
        }
        $checks += ,@('官方守护服务已占位（0字节）', $guardOk)
        $checks += ,@('更新开关和升级程序占位已核对',$updateVerified)
        $networkOK=(!$tx.NetworkWarning -and (Test-SogouNetworkPolicy $dest $VER $useCloud))
        if(!$networkOK){$script:policyHint='Unknown';Log ('[警告] '+$tx.NetworkWarning+' 联网限制未确认，请核对后重试。')}
        $noUpd = $true
        foreach ($u in @('PinyinUp.exe', 'SGDownload.exe')) {
            $up = Join-Path $verDir $u
            if ((Test-Path $up) -and ((Get-Item $up).Length -gt 0)) { $noUpd = $false }
        }
        $checks += ,@('无更新程序（只读占位）', $noUpd)
        $checks += ,@('当前会话的输入法框架在运行', (Test-SgSessionCtf))
        $allOk = $true
        foreach ($c in $checks) {
            $mark = if ($c[1]) { '√' } else { '×' }
            if (-not $c[1]) { $allOk = $false }
            Log ('      ' + $mark + ' ' + $c[0])
        }
        Update-SgRuntimeNotice
        if($script:runtimeWarning){$imeState='reboot';Log $script:runtimeWarning}
        if($imeState -eq 'reboot' -and !$script:runtimeWarning){$script:runtimeWarning='输入引擎已变更，请保存工作并重启 Windows 后再切换、试打。'}
        Log ('      文件和配置自检：' + $(if (!$allOk) { '有项目未通过，见上面 × 行' } elseif ($imeState -eq 'reboot') { '等待重启，尚未验证输入' } else { '通过，仍需手动试打' }))
        Log ''
        if (!$networkOK -or -not $allOk -or $imeState -eq 'reboot') {
            $notice = if ($imeState -eq 'reboot') { $script:runtimeWarning } else { '' }
            if(!$networkOK){$notice='安装已完成，但联网限制未确认，搜狗可能联网。可在处理防火墙或 hosts 问题后点击「断网并清理」。'+$notice}
            if(!$allOk){$notice+=' 安装自检未全部通过，请查看日志中的 × 项。'}
            Log $notice
            [void][System.Windows.Forms.MessageBox]::Show($notice, '需要检查', 'OK', 'Warning')
        } else {
            if($useCloud){Log '配置完成。请点「登录云同步」，确认词库和皮肤后关闭设置，点「断网并清理」。'}
            else{Log '已限制联网。请在本窗口和记事本分别切回搜狗，输入 nihao 后按空格验证。'}
        }
        } catch { $ok=$false;Log ('自检未完成 '+$_.Exception.Message) }
    } else {
        [System.Windows.Forms.MessageBox]::Show(($failureText+[Environment]::NewLine+'请点「查看日志」核对文件路径与回滚结果。'), '安装未完成', 'OK', 'Warning') | Out-Null
    }
    $progress.Value=if($ok){12}else{$script:runStage}
    $script:phase=if(!$ok){'failed'}elseif(!$allOk -or !$networkOK){'check'}elseif($imeState -eq 'reboot'){'reboot'}else{'done'}
    $stepInfo.Text=switch($script:phase){'failed'{'安装中断'}'reboot'{'等待重启'}'done'{'配置通过 · 请试打'}default{'自检未通过'}}
    if($ok -and !$networkOK){$stepInfo.Text='已安装 · 联网限制未确认'}
    $lastLine.Text='具体操作条目和自检结果请点「查看日志」。'
    $script:sgProbe=$null
    $tbDest.Enabled=$true; $btnBr.Enabled=$true
    foreach($c in @($chkCloud,$chkOpt,$chkHand)){if($c){$c.Enabled=$true}}
    Set-Working $false
}
$btnGo.Add_Click({
    if($script:busy){return}
    try{Invoke-SgSelectedInstall}
    catch{
        $script:phase='failed';$stepInfo.Text='请查看日志'
        $detail=Format-SgFailure $_ '安装未完成'
        Log $detail
        [void][Windows.Forms.MessageBox]::Show($f,$detail,'安装未完成','OK','Warning')
    }finally{
        if($script:busy){
            $tbDest.Enabled=$true;$btnBr.Enabled=$true
            foreach($c in @($chkCloud,$chkOpt,$chkHand)){if($c){$c.Enabled=$true}}
            Set-Working $false
        }
    }
})

$f.Add_FormClosed({
    if($Embedded -and $script:Root){
        try{
            $tmpDir=Assert-SgPlainPath (Get-SgExpanded (Split-Path -Parent $script:Root))
            $tempParent=Get-SgExpanded $env:TEMP
        }catch{return}
        if((Split-Path $script:Root -Leaf) -eq 'pkg' -and (Split-Path $tmpDir -Leaf) -match '^SogouAI__MAJOR___pkg_[0-9a-f]{32}$' -and
           (Split-Path $tmpDir -Parent) -eq $tempParent.TrimEnd('\')){
            try{Clear-SgSetupTemp $tmpDir}catch{Write-Warning $_.Exception.Message}
        }
    }
})
try{[void]$f.ShowDialog()}
finally{
    $script:netTimer.Stop();$script:netTimer.Dispose()
    $art.BackgroundImage.Dispose();$artStream.Dispose()
    $f.Dispose()
    if($script:gate){$script:gate.Dispose()}
}
