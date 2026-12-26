# ============================================================
#  undo_install.ps1 — 撤销一次「搜狗输入法 16.11 AI魔改精简版」的安装
#
#  安装向导的「回退上次安装」按钮调它；也可以单独运行：
#    powershell -ExecutionPolicy Bypass -File .\undo_install.ps1
#
#  会做这些事（每一步都尽量可逆）：
#   1. 停掉搜狗相关进程与输入法框架
#   2. 把装进 System32 / SysWOW64 / IME 的搜狗文件用安装时的备份还原
#      （没有备份就改名隔离，不直接删）
#   3. 删除本包写入的注册项（CTF TIP / CLSID 两视图 / 产品键 / 卸载键 /
#      .ssf 关联 / 经典键盘布局引用）
#   4. hosts 还原（只移除本版本写入的断网块）
#   5. 删除本包创建的防火墙规则（Sogou16AI-*）
#   6. 按清单清理程序文件，保留用户资料与开始菜单快捷方式
#   7. 重启输入法框架（ctfmon）；个人词库、输入习惯原样保留
#
#  参数：-InstallDir 可选，需与登记目录相同
# ============================================================
#Requires -RunAsAdministrator
param([string]$InstallDir)
$ErrorActionPreference = 'Continue'
$currentVersion=(Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\SogouInput' -ErrorAction SilentlyContinue).Version
if($currentVersion -and $currentVersion -ne '16.11.0.6387'){throw '本机已切换版本，请使用当前版本的卸载程序。'}

Write-Host ''
Write-Host '=== 撤销搜狗输入法 16.11 AI魔改精简版的安装 ===' -ForegroundColor Cyan
Write-Host '（你的词库、输入习惯、皮肤设置都保留；只撤销本包做过的改动）' -ForegroundColor DarkGray
Write-Host ''

function Get-SgLocalPath([string]$Path){
    if($Path -notmatch '^[A-Za-z]:\\' -or $Path.Substring(2) -match '[:*?\[\]]|[. ](?:\\|$)'){throw '目录格式不受支持。'}
    $full=[IO.Path]::GetFullPath($Path).TrimEnd('\')
    if($full.Length -lt 4){throw '不能选择根目录。'}
    for($node=$full;$node -and $node.Length -gt 3;$node=[IO.Path]::GetDirectoryName($node)){
        try{if([IO.File]::GetAttributes($node) -band [IO.FileAttributes]::ReparsePoint){throw "目录包含链接，已保留原文件。$node"}}
        catch [IO.DirectoryNotFoundException]{}catch [IO.FileNotFoundException]{}
    }
    return $full
}
function Save-SgLocalSkins([string]$Target){
    $ErrorActionPreference='Stop'
    $src=Get-SgLocalPath (Join-Path $Target 'Skins')
    if(![IO.Directory]::Exists($src)){return}
    $out=Get-SgLocalPath (Join-Path $env:ProgramData ('SGAIInstall\Backup\Skins\'+[guid]::NewGuid().ToString('N')))
    $folders=New-Object 'System.Collections.Generic.Stack[string]'
    $folders.Push($src)
    while($folders.Count){
        $path=$folders.Pop()
        foreach($item in Get-ChildItem -LiteralPath $path -Force){
            if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){Write-Warning '已跳过链接并保留原内容。';continue}
            if($item.PSIsContainer){$folders.Push($item.FullName);continue}
            if($item.Extension -ne '.ssf'){continue}
            $dst=Get-SgLocalPath (Join-Path $out $item.FullName.Substring($src.Length+1))
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
            [IO.File]::Copy($item.FullName,$dst,$false)
            if((Get-FileHash -LiteralPath $item.FullName).Hash -ne (Get-FileHash -LiteralPath $dst).Hash){throw '皮肤校验失败，已停止，保留原文件。'}
        }
    }
    if([IO.Directory]::Exists($out)){return $out}
}
function Get-SgRemovalRoot([string]$Requested,[string]$Version){
    $ErrorActionPreference='Stop'
    $key=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\SogouInput'
    $un=Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input'
    $dir=Get-SgLocalPath $key.'(default)'
    if($key.Version -ne $Version -or $un.InstallLocation.TrimEnd('\') -ne $dir -or $un.UninstallString -notmatch '\\uninstall\.ps1"?$' -or [IO.Path]::GetFileName($dir) -ne 'SogouInput'){throw '未能核对当前精简版的登记信息，请重新检测。'}
    if($Requested -and (Get-SgLocalPath $Requested) -ne $dir){throw '指定目录与当前安装记录不一致。'}
    return $dir
}
function Remove-SgRecordedFiles([string]$Target,[string]$Version){
    $ErrorActionPreference='Stop'
    $dir=Get-SgLocalPath $Target
    $file=Get-SgLocalPath (Join-Path $dir 'SGAI-files.json')
    if(![IO.File]::Exists($file)){Write-Warning '没有找到文件清单，保留程序目录，请自行核对。';return}
    $record=[IO.File]::ReadAllText($file)|ConvertFrom-Json
    if($record.Version -ne $Version -or $record.Location -ne $dir -or !$record.Items){throw '清单与安装位置不匹配，保留原文件。'}
    $remove=@()
    $parents=New-Object 'System.Collections.Generic.HashSet[string]'
    foreach($it in $record.Items){
        $r=[string]$it.Name
        if(!$r -or $r -match '(^\\|[:/]|(?:^|\\)\.\.?(?:\\|$))' -or $it.Hash -notmatch '^[A-Fa-f0-9]{64}$'){throw '清单信息不完整。'}
        if($r -notin 'apply_reg.ps1','uninstall.ps1','undo_install.ps1','皮肤目录（C盘皮肤列表）.lnk',('Setup_'+($Version.Split('.')[0..1] -join '.')+'.exe') -and
            !$r.StartsWith(($Version+'\'),[StringComparison]::OrdinalIgnoreCase) -and $r -notmatch '^(?:Components\\HandInput\\1\.1\.0\.3449\\[^\\]+|SogouExe\\(?:SogouExe\.exe|SogouSvc\.exe|HWSignatureEx\.dll))$'){throw '清单超出本版目录，保留原文件。'}
        if($r -match '\.(ssf|scel|txt|bak)$' -or $r -match '\\(AllSkin|Skins|UserData)\\'){continue}
        $dst=Get-SgLocalPath (Join-Path $dir $r)
        if(!$dst.StartsWith(($dir+'\'),[StringComparison]::OrdinalIgnoreCase)){throw '文件不属于本目录。'}
        if([IO.File]::Exists($dst)){$remove+=[pscustomobject]@{Path=$dst;Hash=$it.Hash}}
    }
    $failed=0
    foreach($it in $remove){
        try{
            $path=Get-SgLocalPath $it.Path
            if((Get-FileHash -LiteralPath $path).Hash -ne $it.Hash){Write-Host ('保留已变更文件 '+$path);continue}
            if((Get-Item -LiteralPath $path -Force).IsReadOnly){Set-ItemProperty -LiteralPath $path -Name IsReadOnly -Value $false}
            [IO.File]::Delete($path)
            for($parent=[IO.Path]::GetDirectoryName($path);$parent -and $parent.Length -gt $dir.Length;$parent=[IO.Path]::GetDirectoryName($parent)){[void]$parents.Add($parent)}
        }catch{$failed++;Write-Warning ('未移除 '+$it.Path)}
    }
    if($failed){Write-Warning '部分程序仍被占用，保留清单。'}else{[IO.File]::Delete($file)}
    foreach($p in $parents|Sort-Object Length -Descending){try{[IO.Directory]::Delete($p,$false)}catch{}}
    try{[IO.Directory]::Delete($dir,$false)}catch{Write-Host '保留个人资料、变更项或未列入清单的文件。'}
}
function Remove-SgMenuLinks([string]$Target,[string]$Version){
    $sm=Join-Path ([Environment]::GetFolderPath('CommonStartMenu')) 'Programs\搜狗输入法'
    if(![IO.Directory]::Exists($sm)){return}
    $shell=New-Object -ComObject WScript.Shell
    foreach($name in '设置.lnk','登录云同步.lnk','手写输入.lnk'){
        $path=Get-SgLocalPath (Join-Path $sm $name)
        if(![IO.File]::Exists($path)){continue}
        $to=$shell.CreateShortcut($path).TargetPath
        if($to -in @("$Target\$Version\SGMyInput.exe","$Target\$Version\SGTool.exe","$Target\Components\HandInput\1.1.0.3449\handinput.exe")){[IO.File]::Delete($path)}
    }
    try{[IO.Directory]::Delete($sm,$false)}catch{}
}

$sgVersion='16.11.0.6387'
$sgDir=Get-SgRemovalRoot $InstallDir $sgVersion
$skinBackup=Save-SgLocalSkins $sgDir
if($skinBackup){Write-Host ('皮肤备份已核对 '+$skinBackup)}
$instDirs=@($sgDir)
$InstallDir=$sgDir

$procs = 'SGTool','SGMyInput','SogouCloud','userNetSchedule','SogouImeBroker','SogouImeRepair',
         'SGKaomoji','SogouExe','SogouSvc','PinyinUp','SGDownload','crashrpt','SogouComMgr',
         'SGSmartAssistant','SGWebRender','screencapture','SogouToolkits','ctfmon'
Write-Host '[1/7] 停止搜狗相关进程...'
$sgSession=[Diagnostics.Process]::GetCurrentProcess().SessionId
Get-Process -Name $procs -ErrorAction SilentlyContinue | Where-Object {
    $_.Path -and ($_.Path.StartsWith($sgDir+'\',[StringComparison]::OrdinalIgnoreCase) -or
    $_.Path -in @("$env:SystemRoot\System32\IME\SogouPY\SogouImeBroker.exe","$env:SystemRoot\SysWOW64\IME\SogouPY\SogouImeBroker.exe") -or
    ($_.Name -eq 'ctfmon' -and $_.SessionId -eq $sgSession))
} | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 1

# ---------- 3. 还原系统文件 ----------
Write-Host '[2/7] 还原 Windows 目录下的搜狗输入法文件...'
$bak = Join-Path $env:ProgramData 'SGAIInstall\Backup'
foreach ($p in @(
    @('System32', 'SogouPY.ime'), @('System32', 'SogouTSF.ime'),
    @('SysWOW64', 'SogouPY.ime'), @('SysWOW64', 'SogouTSF.ime'))) {
    $live = Join-Path (Join-Path $env:SystemRoot $p[0]) $p[1]
    $bk = Join-Path $bak ($p[0] + '_' + $p[1])
    if (-not (Test-Path $live)) { continue }
    if (Test-Path $bk) {
        try { Copy-Item $bk $live -Force -ErrorAction Stop; Write-Host ('      已从备份还原：' + $live) }
        catch { Write-Host ('      [提示] 还原失败（文件被占用，重启后再试）：' + $live) -ForegroundColor Yellow }
    } else {
        try {
            Rename-Item -Path $live -NewName ($p[1] + '.aiDisabled') -Force -ErrorAction Stop
            Write-Host ('      无备份，已改名隔离：' + $live)
        } catch { Write-Host ('      [提示] 隔离失败：' + $live) -ForegroundColor Yellow }
    }
}
foreach ($imeDir in @("$env:SystemRoot\System32\IME\SogouPY", "$env:SystemRoot\SysWOW64\IME\SogouPY")) {
    if (Test-Path $imeDir) {
        try { Rename-Item -Path $imeDir -NewName 'SogouPY.aiDisabled' -Force -ErrorAction Stop; Write-Host ('      已改名隔离：' + $imeDir) }
        catch { }
    }
}
# MoveFileEx 的待处理内容必须按源与目标成对保留。空目标代表删除。
function Get-SgPendingValue {
    $path='SYSTEM\CurrentControlSet\Control\Session Manager'
    $key=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($path,$false)
    if(!$key){throw '未能读取重启队列。'}
    try{
        $name='PendingFileRenameOperations'
        $list=$key.GetValue($name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        if($null -eq $list){return [pscustomobject]@{Present=$false;Values=[string[]]@()}}
        if($list -isnot [string[]] -or $key.GetValueKind($name) -ne [Microsoft.Win32.RegistryValueKind]::MultiString){throw '重启队列类型异常。'}
        return [pscustomobject]@{Present=$true;Values=$list}
    }finally{$key.Dispose()}
}
function Test-SgPendingEqual($Left,$Right){
    if($null -eq $Left -or $null -eq $Right -or $Left.Present -ne $Right.Present -or $Left.Values.Length -ne $Right.Values.Length){return $false}
    for($i=0;$i -lt $Left.Values.Length;$i++){
        if(![string]::Equals($Left.Values[$i],$Right.Values[$i],[StringComparison]::Ordinal)){return $false}
    }
    return $true
}
function Write-SgPendingValue($Before,$After){
    $key=[Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Control\Session Manager',$true)
    if(!$key){throw '未能打开重启队列。'}
    try{
        $name='PendingFileRenameOperations'
        if(!(Test-SgPendingEqual $Before (Get-SgPendingValue))){throw '重启队列发生变化，未写入。'}
        if($After.Present){$key.SetValue($name,$After.Values,[Microsoft.Win32.RegistryValueKind]::MultiString)}
        else{$key.DeleteValue($name,$true)}
    }finally{$key.Dispose()}
}
function ConvertFrom-SgPendingName([string]$Path){
    if($Path.StartsWith('\??\') -or $Path.StartsWith('\\?\')){return $Path.Substring(4)}
    return $Path
}
function Remove-SgPendingSource([string]$Path){
    $dir=[IO.Path]::GetDirectoryName($Path)
    if(![string]::Equals($dir,(Join-Path $env:ProgramData 'SGAIInstall\Pending'),[StringComparison]::OrdinalIgnoreCase) -or
        [IO.Path]::GetFileName($Path) -notmatch '^(System32|SysWOW64)_Sogou(PY|TSF)\.ime$'){throw '非本包的待替换源，保留原文件。'}
    if(![IO.File]::Exists($Path)){return}
    for($node=$Path; $node -and $node.Length -gt 3; $node=[IO.Path]::GetDirectoryName($node)){
        if([IO.File]::GetAttributes($node) -band [IO.FileAttributes]::ReparsePoint){throw '检测到目录链接，保留原文件。'}
    }
    [IO.File]::Delete($Path)
}
function Clear-SgPendingIme {
    $ErrorActionPreference='Stop'
    $result=[pscustomobject]@{Changed=$false;SafeToClean=$false;Removed=0;Reason=''}
    try{
        $before=Get-SgPendingValue
        if(!$before.Present -or !$before.Values.Length){return $result}
        if($before.Values.Length % 2){throw '重启队列未成对，保留原记录。'}
        $map=@{}
        foreach($arch in 'System32','SysWOW64'){
            foreach($ime in 'SogouPY.ime','SogouTSF.ime'){
                $source=Join-Path $env:ProgramData "SGAIInstall\Pending\$($arch)_$ime"
                $map[$source]=Join-Path $env:SystemRoot "$arch\$ime"
            }
        }
        $retained=New-Object 'System.Collections.Generic.List[string]'
        $matched=@{}
        $pairs=0
        for($i=0;$i -lt $before.Values.Length;$i+=2){
            $src=$before.Values[$i]
            $dst=$before.Values[$i+1]
            if([string]::IsNullOrEmpty($src) -or $null -eq $dst){throw '重启队列存在无效路径，保留原记录。'}
            $from=ConvertFrom-SgPendingName $src
            $to=if($dst.StartsWith('!')){ConvertFrom-SgPendingName $dst.Substring(1)}else{ConvertFrom-SgPendingName $dst}
            if($map.ContainsKey($from) -and [string]::Equals($map[$from],$to,[StringComparison]::OrdinalIgnoreCase)){
                $pairs++
                $matched[$from]=$true
            }else{$retained.Add($src);$retained.Add($dst)}
        }
        if(!$pairs){return $result}
        $after=[pscustomobject]@{Present=($retained.Count -gt 0);Values=$retained.ToArray()}
        # 队列中保留的其他操作也可能引用本包的同名源，遇到引用不删该文件。
        foreach($raw in $retained){
            $name=ConvertFrom-SgPendingName $raw.TrimStart('!')
            [void]$matched.Remove($name)
        }
        if(!(Test-SgPendingEqual $before (Get-SgPendingValue))){throw '重启队列发生变化，未写入。'}
        Write-SgPendingValue $before $after
        $result.Changed=$true
        if(!(Test-SgPendingEqual $after (Get-SgPendingValue))){throw '重启队列回读不符，保留待替换文件。'}
        $result.Removed=$pairs
        foreach($path in $matched.Keys){
            if(!(Test-SgPendingEqual $after (Get-SgPendingValue))){throw '重启队列发生变化，保留其余待替换文件。'}
            Remove-SgPendingSource $path
        }
        $result.SafeToClean=($matched.Count -gt 0)
    }catch{$result.Reason=$_.Exception.Message}
    return $result
}

$pendingResult=Clear-SgPendingIme
if($pendingResult.Reason){Write-Warning $pendingResult.Reason}
elseif($pendingResult.Removed){Write-Host ('已撤销本包待重启替换 '+$pendingResult.Removed+' 项。')}

# ---------- 4. 注册表 ----------
Write-Host '[3/7] 删除本包写入的注册项...'
$keys = @(
    'HKLM:\SOFTWARE\WOW6432Node\SogouInput',
    'HKLM:\SOFTWARE\SogouInput',
    'HKLM:\SOFTWARE\Microsoft\CTF\TIP\{E7EA138E-69F8-11D7-A6EA-00065B844310}',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\CTF\TIP\{E7EA138E-69F8-11D7-A6EA-00065B844310}',
    'HKLM:\SOFTWARE\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}',
    'HKLM:\SOFTWARE\Classes\WOW6432Node\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}',
    'HKLM:\SOFTWARE\WOW6432Node\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input')
foreach ($k in $keys) {
    if (Test-Path $k) { Remove-Item $k -Recurse -Force -ErrorAction SilentlyContinue }
}
# .ssf 关联：仅当仍指向本安装目录时才删
try {
    $ssfCmd = (Get-ItemProperty 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\SogouSkinFile\Shell\Open\Command' -ErrorAction SilentlyContinue).'(default)'
    if ($ssfCmd -and ($ssfCmd -match [regex]::Escape($InstallDir))) {
        Remove-Item 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\SogouSkinFile' -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\.ssf' -Force -ErrorAction SilentlyContinue
    }
} catch { }
# 经典键盘布局（ImmInstallIME 注册的）：按 ImeFile 匹配删 + 清 Preload/Substitutes 引用
try {
    $layoutsRoot = 'Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Keyboard Layouts'
    $ourLayouts = @()
    Get-ChildItem $layoutsRoot -ErrorAction SilentlyContinue | ForEach-Object {
        $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
        if ($p.'Ime File' -match '(?i)^SogouPY\.ime$' -or $p.'ImeFile' -match '(?i)^SogouPY\.ime$') {
            $ourLayouts += $_.PSChildName
            Remove-Item $_.PSPath -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    foreach ($lk in 'Registry::HKEY_CURRENT_USER\Keyboard Layout\Preload',
                    'Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Keyboard Layout\Preload') {
        $lp = Get-ItemProperty $lk -ErrorAction SilentlyContinue
        if ($lp) {
            $lp.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' -and ($ourLayouts -contains $_.Value) } | ForEach-Object {
                Remove-ItemProperty $lk -Name $_.Name -ErrorAction SilentlyContinue
            }
        }
    }
    $subKey = 'Registry::HKEY_CURRENT_USER\Keyboard Layout\Substitutes'
    $sp = Get-ItemProperty $subKey -ErrorAction SilentlyContinue
    if ($sp) {
        $sp.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' -and (($ourLayouts -contains $_.Name) -or ($ourLayouts -contains $_.Value)) } | ForEach-Object {
            Remove-ItemProperty $subKey -Name $_.Name -ErrorAction SilentlyContinue
        }
    }
} catch { }
# 从当前用户输入法列表移除
try {
    $list = Get-WinUserLanguageList -ErrorAction Stop
    $changed = $false
    foreach ($lg in $list) {
        $tips = $lg.InputMethodTips
        for ($i = $tips.Count - 1; $i -ge 0; $i--) {
            if ($tips[$i] -match 'E7EA138E') { $tips.Remove($tips[$i]); $changed = $true }
        }
    }
    if ($changed) { Set-WinUserLanguageList $list -Force -ErrorAction Stop }
} catch { }
Write-Host '      注册项已清理'

# ---------- 5. hosts ----------
Write-Host '[4/7] 还原 hosts...'
function Get-SogouHostsText([string]$Before,$Policy,[string]$OnlyRemove=''){
    $blockName=''
    $result=New-Object Text.StringBuilder
    foreach($line in [regex]::Split($Before,'(?<=\n)')){
        $v=$line.TrimEnd([char[]]"`r`n")
        if($v -match '^# --- (Sogou(?:11|16)AI) offline guard (BEGIN|END) ---$' -and (!$OnlyRemove -or $Matches[1] -eq $OnlyRemove)){
            if($Matches[2] -eq 'BEGIN'){
                if($blockName){throw 'hosts 中的搜狗标记重复，请检查原文件。'}
                $blockName=$Matches[1]
            }else{
                if($blockName -ne $Matches[1]){throw 'hosts 中的搜狗标记不匹配，已保留原文件。'}
                $blockName=''
            }
            continue
        }
        if($blockName -and $v -match '^127\.0\.0\.1 [a-z0-9.-]+\.(sogou\.com|sginput\.qq\.com)$'){continue}
        [void]$result.Append($line)
    }
    if($blockName){throw 'hosts 缺少搜狗结束标记，已保留原文件。'}
    if($Policy){
        if($result.Length -and $result[$result.Length-1] -ne [char]10){[void]$result.AppendLine()}
        [void]$result.AppendLine("# --- $($Policy.Prefix) offline guard BEGIN ---")
        foreach($domain in $Policy.Blocked){[void]$result.AppendLine("127.0.0.1 $domain")}
        [void]$result.AppendLine("# --- $($Policy.Prefix) offline guard END ---")
    }
    return $result.ToString()
}
function Set-SogouHosts([string]$File,$Policy,[string]$BackupFolder,[string]$OnlyRemove=''){
    $ErrorActionPreference='Stop'
    $raw=[IO.File]::ReadAllBytes($File)
    # Preserve all bytes outside the two managed sections, including BOM-less UTF-8 and ANSI.
    $enc=[Text.Encoding]::GetEncoding(28591)
    $skip=0
    if($raw.Length -ge 2 -and $raw[0] -eq 255 -and $raw[1] -eq 254){$enc=[Text.Encoding]::Unicode;$skip=2}
    elseif($raw.Length -ge 2 -and $raw[0] -eq 254 -and $raw[1] -eq 255){$enc=[Text.Encoding]::BigEndianUnicode;$skip=2}
    elseif($raw.Length -ge 3 -and $raw[0] -eq 239 -and $raw[1] -eq 187 -and $raw[2] -eq 191){$enc=[Text.UTF8Encoding]::new($true,$true);$skip=3}
    $before=$enc.GetString($raw,$skip,$raw.Length-$skip)
    $after=Get-SogouHostsText $before $Policy $OnlyRemove
    if($before -ceq $after){return}
    [void][IO.Directory]::CreateDirectory($BackupFolder)
    $id=[guid]::NewGuid().ToString('N')
    $temp=$File+'.'+$id+'.new'
    $backup=Join-Path $BackupFolder ('hosts.'+$id+'.bak')
    try{
        [IO.File]::WriteAllText($temp,$after,$enc)
        if(![Linq.Enumerable]::SequenceEqual([byte[]]$raw,[IO.File]::ReadAllBytes($File))){throw 'hosts 已被其他程序修改，请重试。'}
        [IO.File]::Replace($temp,$File,$backup)
    }finally{if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}

try {
    Set-SogouHosts "$env:SystemRoot\System32\drivers\etc\hosts" $null (Join-Path $env:ProgramData 'SGAIInstall') 'Sogou16AI'
    Clear-DnsClientCache -ErrorAction SilentlyContinue
    Write-Host '已清理本版本的 hosts 标记。'
} catch { Write-Host ('hosts 清理失败 '+$_.Exception.Message) -ForegroundColor Yellow }

# ---------- 6. 防火墙 ----------
Write-Host '[5/7] 删除防火墙规则...'
function Get-SogouKnownPrograms([string]$base){
    $known=@{}
    # A missing program at a fixed download/update path still gets a persistent
    # block. The policy never targets a filename globally or another browser.
    foreach($ver in '11.0.0.4909','16.11.0.6387'){
        $dir=Join-Path $base $ver
        foreach($n in 'SGTool','SGMyInput','SGWebRender','SogouCloud','userNetSchedule','SGKaomoji',
            'Install64','SogouImeRepair','PinyinUp','SGDownload','SGBizLauncher','SogouComMgr','SGSmartAssistant',
            'SogouSmartAssistant','SGMedalLoader','SogouToolkits','SGWizard','SGIGuideHelper','sgfeedbackhelper','crashrpt',
            'screencapture','Install_ARM','Install64_ARM','SogouCloud_1','SkinBox'){
            $known[(Join-Path $dir ($n+'.exe'))]=$n -in 'SGTool','SogouCloud','PinyinUp','SGDownload','SogouComMgr' -or
                ($ver -eq '16.11.0.6387' -and $n -in 'SGBizLauncher','SGMyInput','SGWebRender','userNetSchedule','SogouCloud_1','SGSmartAssistant')
        }
        foreach($arch in 'x64','x86'){
            foreach($n in 'crashpad_handler','crashpad_handler_extension'){$known[(Join-Path $dir "bugly\$arch\$n.exe")]=$false}
        }
    }
    foreach($rel in 'SogouExe\SogouExe.exe','SogouExe\SogouSvc.exe','Components\SogouComMgr.exe',
        'Components\SGDownload.exe','Components\PinyinUp.exe','Components\SGBizLauncher.exe','Components\SGSmartAssistant.exe',
        'Components\SGRender\1.1.0.2778\SGWebRender.exe'){
        $known[(Join-Path $base $rel)]=$true
    }
    foreach($rel in 'Components\HandInput\1.1.0.3449\handinput.exe','Components\crashrpt.exe',
        'SGDownload.exe','PinyinUp.exe','SogouComMgr.exe','SGBizLauncher.exe','SGSmartAssistant.exe',
        'Components\SGRender\1.1.0.2778\SGRender.exe','Components\isgpet\1.0.2.3454\isgpet.exe',
        'Components\isgpet\1.0.2.3463\isgpet.exe'){
        $known[(Join-Path $base $rel)]=$false
    }
    foreach($arch in 'System32','SysWOW64'){
        foreach($name in 'SogouImeBroker.exe','SogouWin10Setup.exe'){
            $p=Join-Path $env:SystemRoot "$arch\IME\SogouPY\$name"
            $known[$p]=$true
        }
    }
    return $known
}
function Get-SogouManagedNetworkRules($Plan,[string]$Store,[string]$OnlyPrefix=''){
    $ErrorActionPreference='Stop'
    $errors=@()
    $rules=@(Get-NetFirewallRule -PolicyStore $Store -DisplayName 'Sogou11AI-*','Sogou16AI-*' -ErrorAction SilentlyContinue -ErrorVariable errors)
    foreach($err in $errors){if($err.CategoryInfo.Category -ne 'ObjectNotFound'){throw $err}}
    foreach($r in $rules){
        if($r.PolicyStoreSourceType -and $r.PolicyStoreSourceType -ne 'Local'){continue}
        if($r.DisplayName -notmatch '^Sogou(11|16)AI-(Allow|Block|BlockIn|BlockOut)-([a-zA-Z0-9_]+)-[0-9]+$'){continue}
        $edition=$Matches[1];$kind=$Matches[2];$file=$Matches[3]+'.exe'
        if($OnlyPrefix -and $OnlyPrefix -ne ('Sogou'+$edition+'AI')){continue}
        $legacy=$kind -in 'Block','Allow'
        if($legacy){
            # 旧包没有分组。仅接受与旧版生成格式、动作、程序及作用域均吻合的本机规则。
            if($r.Group -or $r.Description -or $r.Name -notmatch '^\{[0-9a-f-]{36}\}$' -or
                $r.Direction -ne 'Outbound' -or $r.Action -ne $kind -or $r.Profile -ne 'Any'){continue}
            if($kind -eq 'Allow' -and $file -notin 'SGTool.exe','SGMyInput.exe','SogouCloud.exe','userNetSchedule.exe','SGWebRender.exe'){continue}
        }elseif($r.Group -ne 'SGAI.Managed.Network.v2' -or $r.Name -notmatch '^SGAI-v2-[0-9a-f]{32}$'){continue}
        $app=@(Get-NetFirewallApplicationFilter -AssociatedNetFirewallRule $r -ErrorAction Stop)
        if($app.Count -ne 1){continue}
        $p=[Environment]::ExpandEnvironmentVariables([string]$app[0].Program)
        if(!$Plan.Known.ContainsKey($p) -or [IO.Path]::GetFileName($p) -ne $file){continue}
        if($legacy -and $kind -eq 'Allow'){
            $v=if($edition -eq '11'){'11.0.0.4909'}else{'16.11.0.6387'}
            if([IO.Path]::GetFileName([IO.Path]::GetDirectoryName($p)) -ne $v -or
                ($edition -eq '11' -and $file -eq 'SGWebRender.exe')){continue}
        }
        [pscustomobject]@{Rule=$r;Path=$p;Legacy=$legacy}
    }
}
function Remove-SogouManagedNetworkRules([string]$Target,[string]$Prefix){
    $ErrorActionPreference='Stop'
    $known=Get-SogouKnownPrograms ([IO.Path]::GetFullPath($Target).TrimEnd('\'))
    $rows=@(Get-SogouManagedNetworkRules ([pscustomobject]@{Known=$known}) 'PersistentStore' $Prefix)
    foreach($entry in $rows){Remove-NetFirewallRule -InputObject $entry.Rule -ErrorAction Stop}
    return $rows.Count
}
try{
    $removedRules=Remove-SogouManagedNetworkRules $InstallDir 'Sogou16AI'
    Write-Host ("已清理本版本绑定的防火墙规则 {0} 条，保留其他规则。" -f $removedRules)
}catch{
    Write-Warning ('未能完成本包防火墙规则清理，请核对系统防火墙。'+$_.Exception.Message)
}
Write-Host '      已清理'

Write-Host '按清单移除本版本程序，保留词库、皮肤和其他文件。'
Remove-SgMenuLinks $sgDir $sgVersion
Remove-SgRecordedFiles $sgDir $sgVersion

# ---------- 8. 把输入法框架拉回来 ----------
Write-Host '[7/7] 重启输入法框架（ctfmon）...'
try {
    & schtasks.exe /Create /TN SogouAI16_Ctfmon /TR "$env:SystemRoot\System32\ctfmon.exe" /SC ONCE /ST 00:00 /RL LIMITED /F 2>&1 | Out-Null
    & schtasks.exe /Run /TN SogouAI16_Ctfmon 2>&1 | Out-Null
    Start-Sleep -Seconds 2
    & schtasks.exe /Delete /TN SogouAI16_Ctfmon /F 2>&1 | Out-Null
    if (-not (Get-Process ctfmon -ErrorAction SilentlyContinue)) { Start-Process "$env:SystemRoot\System32\ctfmon.exe" }
    Write-Host '      已重启 ctfmon' -ForegroundColor Green
} catch { Write-Host '      [提示] ctfmon 重启失败，重启电脑后自动恢复' -ForegroundColor Yellow }

Write-Host ''
Write-Host '=== 回退完成 ===' -ForegroundColor Green
Write-Host '· 你的词库、输入习惯、皮肤设置都保留在 AppData\LocalLow 下，没动。'
Write-Host '· 请保存工作并重启 Windows，再安装其他版本。已打开的应用仍可能使用旧输入引擎。'
Write-Host ''
try { if ([Console]::WindowWidth -gt 0) { Read-Host '按回车键退出' } } catch { }