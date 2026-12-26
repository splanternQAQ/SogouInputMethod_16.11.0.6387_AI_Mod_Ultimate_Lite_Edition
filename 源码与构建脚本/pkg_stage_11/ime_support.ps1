function Assert-SogouImeFiles([string]$BaseDir) {
    if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64' -or -not [Environment]::Is64BitProcess) {
        throw '本安装包适用于 x64 Windows，请使用 64 位安装向导。'
    }
    foreach ($folder in 'System32','SysWOW64') {
        $machine = if ($folder -eq 'System32') { 0x8664 } else { 0x014c }
        foreach ($name in 'SogouPY.ime','SogouTSF.ime') {
            $file = Join-Path $BaseDir "$folder\$name"
            $br = [IO.BinaryReader]::new([IO.File]::OpenRead($file))
            try {
                $br.BaseStream.Position = 60
                $br.BaseStream.Position = $br.ReadUInt32()
                if ($br.ReadUInt32() -ne 0x4550 -or $br.ReadUInt16() -ne $machine) {
                    throw "输入法文件架构错误 $file"
                }
            } finally { $br.Dispose() }
        }
    }
}
function Install-SogouHand([string]$SourceRoot,[string]$TargetRoot,$KeepFiles) {
    $from = Join-Path $SourceRoot 'HandInput\1.1.0.3449'
    $rel = 'Components\HandInput\1.1.0.3449'
    $to = Join-Path $TargetRoot $rel
    $files = @(Get-ChildItem -LiteralPath $from -File -ErrorAction Stop)
    if ($files.Count -ne 13 -or $files.Name -notcontains 'handinput.exe' -or
        $files.Name -notcontains 'singleEngine.dll' -or $files.Name -notcontains 'overlapEngine.dll') {
        throw '手写输入组件不完整'
    }
    & robocopy $from $to /E /R:2 /W:1 /NFL /NDL /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "手写输入文件复制失败 $LASTEXITCODE" }
    foreach ($item in $files) {
        $out = Join-Path $to $item.Name
        if ((Get-FileHash -LiteralPath $out -ErrorAction Stop).Hash -ne (Get-FileHash -LiteralPath $item.FullName -ErrorAction Stop).Hash) {
            throw "手写输入文件校验失败 $out"
        }
        [void]$KeepFiles.Add(($rel + '\' + $item.Name).ToLower())
    }
}
function Set-SogouHandShortcut([string]$Menu,[string]$TargetRoot,[bool]$Selected) {
    $link = Join-Path $Menu '手写输入.lnk'
    $app = Join-Path $TargetRoot 'Components\HandInput\1.1.0.3449\handinput.exe'
    $shell = New-Object -ComObject WScript.Shell
    $sc = $null
    $remove = $false
    try {
        if ($Selected) {
            if (-not (Test-Path -LiteralPath $app)) {throw '手写程序缺失'}
            $sc = $shell.CreateShortcut($link)
            $sc.TargetPath = $app
            $sc.WorkingDirectory = Split-Path $app
            $sc.Description = '搜狗手写输入'
            $sc.Save()
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject($sc)
            $sc = $shell.CreateShortcut($link)
            if ($sc.TargetPath -ne $app) { throw '手写快捷方式创建失败' }
        } elseif (Test-Path -LiteralPath $link) {
            $sc = $shell.CreateShortcut($link)
            $remove = ($sc.TargetPath -eq $app)
        }
    } finally {
        if ($sc) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($sc) }
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
    if ($remove) {
        foreach ($attempt in 1..8) {
            try { [IO.File]::Delete($link); break }
            catch { if ($attempt -eq 8) {throw}; Start-Sleep -Milliseconds 250 }
        }
    }
}
# 11.0 and 16.11 have the same Windows TIP. Never deploy both at once.
function Assert-SogouTarget([string]$Target,[string]$Version) {
    $key=Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\SogouInput' -ErrorAction SilentlyContinue
    if($key.Version -and $key.Version -ne $Version){
        throw ("当前登记的是 "+$key.Version+"。两个版本共用 Windows 输入法注册。请先备份词库和皮肤，卸载原版本并重启，再安装 "+$Version+"。")
    }
    if($key.Version -and $key.'(default)' -and $key.'(default)'.TrimEnd('\') -ne $Target.TrimEnd('\')){
        throw '当前输入法已经安装在其他位置，请选择原安装位置，或先卸载再更改位置。'
    }
    if(Test-Path -LiteralPath $Target -PathType Container){
        foreach($entry in Get-ChildItem -LiteralPath $Target -Directory -ErrorAction Stop){
            if($entry.Name -match '^\d+\.\d+\.\d+\.\d+$' -and $entry.Name -ne $Version -and
               (Test-Path -LiteralPath (Join-Path $entry.FullName 'SGTool.exe'))){
                throw ('目标位置还有 '+$entry.Name+' 的程序文件，请先卸载旧版，或选择空目录。')
            }
        }
    }
}
function Get-SogouPolicy([string]$Version,[bool]$Online){
    $deny=@('ping.pinyin.sogou.com','info.pinyin.sogou.com','ime.sogou.com','wap.sogou.com','www.sogou.com',
        'ping.sogou.com','tb.sogou.com','p3p.sogou.com','proxy.sogou.com','longca.pinyin.sogou.com',
        'qqcenter.pinyin.sogou.com','master-proxy.shouji.sogou.com','srv.android.shouji.sogou.com',
        'shouji.sogou.com','input.shouji.sogou.com','business-cdn.shouji.sogou.com','macime.sogou.com',
        'security.ie.sogou.com','data.ie.sogou.com','vinci.ie.sogou.com','config.push.sogou.com')
    # Keep public gallery and skin download hosts out of the machine-wide block.
    # Offline program rules still cover SGTool, SGMyInput, web renderer and updaters.
    $onlineSites=@('account.sogou.com','cloud.pinyin.sogou.com','get.sogou.com','api.sugg.sogou.com',
        'sugg.sogou.com','config.pinyin.sogou.com','api.pinyin.sogou.com',
        'pc.profile.pinyin.sogou.com','pc.profile2.pinyin.sogou.com','profile.pinyin.sogou.com',
        'sec.sginput.qq.com')
    $programs=@()
    if($Online){
        $programs=@('SGTool.exe','SGMyInput.exe','userNetSchedule.exe','SogouCloud.exe')
        if($Version -eq '16.11.0.6387'){$programs+='SGWebRender.exe'}
    }else{$deny+=$onlineSites}
    return [pscustomobject]@{Prefix=('Sogou'+$Version.Split('.')[0]+'AI');Blocked=$deny;Allowed=$programs;Sites=$onlineSites}
}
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
function Get-SogouNetworkPlan([string]$Target,[string]$Version,[bool]$Online){
    $ErrorActionPreference='Stop'
    if($Version -notin '11.0.0.4909','16.11.0.6387'){throw '不支持的搜狗版本。'}
    $base=[IO.Path]::GetFullPath($Target).TrimEnd('\')
    $policy=Get-SogouPolicy $Version $Online
    $known=Get-SogouKnownPrograms $base
    $known[(Join-Path $base "$Version\userNetSchedule.exe")]=$true
    $required=@($known.Keys | Where-Object {$_ -like "$env:SystemRoot\*\IME\SogouPY\*.exe"})
    $dir=Join-Path $base $Version
    $exceptions=@($policy.Allowed | ForEach-Object {Join-Path $dir $_})
    $required+=$exceptions
    foreach($name in 'SGTool.exe','Install64.exe','SogouImeRepair.exe'){$required+=Join-Path $dir $name}
    if($Version -eq '11.0.0.4909'){$required+=Join-Path $dir 'SGMyInput.exe'}
    $required+=Join-Path $base 'SogouExe\SogouExe.exe'
    foreach($p in ($required|Sort-Object -Unique)){
        if(![IO.File]::Exists($p) -or (Get-Item -LiteralPath $p -Force).Length -eq 0){throw "缺少搜狗程序 $p"}
    }
    $rules=@{}
    foreach($p in ($known.Keys|Sort-Object)){
        if(!$known[$p] -and ![IO.File]::Exists($p)){continue}
        for($q=$p;$q;$q=[IO.Path]::GetDirectoryName($q)){
            if(([IO.File]::Exists($q) -or [IO.Directory]::Exists($q)) -and ([IO.File]::GetAttributes($q) -band [IO.FileAttributes]::ReparsePoint)){
                throw "联网规则目标包含链接，请检查路径 $q"
            }
        }
        foreach($direction in 'Inbound','Outbound'){
            if($direction -eq 'Outbound' -and $exceptions -contains $p){continue}
            $rules["$direction|$p"]=[pscustomobject]@{Path=$p;Direction=$direction}
        }
    }
    return [pscustomobject]@{Policy=$policy;Known=$known;Rules=$rules;Hosts="$env:SystemRoot\System32\drivers\etc\hosts"}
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
function Test-SogouNetworkPolicy([string]$Target,[string]$Version,[bool]$Online){
    $ErrorActionPreference='Stop'
    try{
        $plan=Get-SogouNetworkPlan $Target $Version $Online
        $before=[IO.File]::ReadAllText($plan.Hosts)
        if($before -cne (Get-SogouHostsText $before $plan.Policy)){return $false}
        $profiles=@(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)
        foreach($name in 'Domain','Public','Private'){
            $profile=@($profiles | Where-Object Name -eq $name)
            if($profile.Count -ne 1 -or [string]$profile[0].Enabled -ne 'True' -or [string]$profile[0].AllowLocalFirewallRules -eq 'False'){return $false}
        }
        $found=@{}
        foreach($row in Get-SogouManagedNetworkRules $plan 'ActiveStore'){
            $r=$row.Rule
            $key="$($r.Direction)|$($row.Path)"
            $states=@(([string]$r.EnforcementStatus -split '[,\s]+') | Where-Object {$_})
            $active=($states -contains 'Enforced' -or $states -contains 'Full') -and
                !($states | Where-Object {$_ -notin 'Enforced','Full','ProfileInactive'})
            if($row.Legacy -or $r.DisplayName -notlike ($plan.Policy.Prefix+'-Block*') -or
                $r.Action -ne 'Block' -or [string]$r.Enabled -ne 'True' -or $r.Profile -ne 'Any' -or
                $r.PrimaryStatus -ne 'OK' -or !$active -or
                !$plan.Rules.ContainsKey($key) -or $found.ContainsKey($key)){return $false}
            $found[$key]=$true
        }
        return ($found.Count -gt 0 -and $found.Count -eq $plan.Rules.Count)
    }catch{return $false}
}
function Set-SogouNetwork([string]$Target,[string]$Version,[bool]$Online,[scriptblock]$OnProgress=$null){
    $ErrorActionPreference='Stop'
    $plan=Get-SogouNetworkPlan $Target $Version $Online
    $old=@(Get-SogouManagedNetworkRules $plan 'PersistentStore' | ForEach-Object {$_.Rule})
    $added=@()
    $inCount=0
    try{
        foreach($key in ($plan.Rules.Keys|Sort-Object)){
            $row=$plan.Rules[$key]
            $kind=if($row.Direction -eq 'Inbound'){$inCount++;'BlockIn'}else{'BlockOut'}
            $label=$plan.Policy.Prefix+'-'+$kind+'-'+[IO.Path]::GetFileNameWithoutExtension($row.Path)+'-'+$added.Count
            $added+=New-NetFirewallRule -PolicyStore PersistentStore -Name ('SGAI-v2-'+[guid]::NewGuid().ToString('N')) -DisplayName $label -Group 'SGAI.Managed.Network.v2' -Direction $row.Direction -Action Block -Program $row.Path -Profile Any -Enabled True -ErrorAction Stop
            if($OnProgress){& $OnProgress $added.Count $plan.Rules.Count | Out-Null}
        }
        Set-SogouHosts $plan.Hosts $plan.Policy (Join-Path $env:ProgramData 'SGAIInstall')
    }catch{
        if($added.Count){$added|Remove-NetFirewallRule -ErrorAction SilentlyContinue}
        throw
    }
    Clear-DnsClientCache -ErrorAction SilentlyContinue
    # 全部新限制都已安装后再回收旧规则。回收中断时保留新限制，下次刷新可重试。
    if($old.Count){$old|Remove-NetFirewallRule -ErrorAction Stop}
    return ("已写入本包规则。阻止入站 {0} 条、出站 {1} 条。{2} 个云相关程序沿用系统出站策略，未新增放行。" -f $inCount,($added.Count-$inCount),$plan.Policy.Allowed.Count)
}
function Assert-SgUpdatePath([string]$Path){
    if($Path -notmatch '^[a-z]:\\' -or $Path.Substring(2) -match '[:*?]' -or $Path -match '\\\.\.?\\'){throw '更新保护路径格式无效。'}
    for($q=[IO.Path]::GetFullPath($Path);$q;$q=[IO.Path]::GetDirectoryName($q)){
        try{$attr=[IO.File]::GetAttributes($q)}
        catch [IO.FileNotFoundException]{continue}
        catch [IO.DirectoryNotFoundException]{continue}
        if($attr -band [IO.FileAttributes]::ReparsePoint){throw '更新保护路径含链接，已跳过。'}
    }
}
function Set-SgUpdateIni([string]$File,[string[]]$Keys,[switch]$Create){
    $ErrorActionPreference='Stop'
    Assert-SgUpdatePath $File
    $exists=[IO.File]::Exists($File)
    if(!$exists -and !$Create){return $false}
    if(!$exists){[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($File))}
    $raw=[byte[]]@()
    $enc=[Text.Encoding]::Unicode
    $skip=0
    if($exists){
        if((Get-Item -LiteralPath $File -Force).Length -gt 4MB){throw '配置文件过大，已保留。'}
        $raw=[IO.File]::ReadAllBytes($File)
        # ASCII-only edits via Latin-1 preserve all other bytes in ANSI and UTF-8 files.
        $enc=[Text.Encoding]::GetEncoding(28591)
        if($raw.Length -ge 2 -and $raw[0] -eq 255 -and $raw[1] -eq 254){$enc=[Text.UnicodeEncoding]::new($false,$true,$true);$skip=2}
        elseif($raw.Length -ge 2 -and $raw[0] -eq 254 -and $raw[1] -eq 255){$enc=[Text.UnicodeEncoding]::new($true,$true,$true);$skip=2}
        elseif($raw.Length -ge 3 -and $raw[0] -eq 239 -and $raw[1] -eq 187 -and $raw[2] -eq 191){$enc=[Text.UTF8Encoding]::new($true,$true);$skip=3}
    }
    $before=$enc.GetString($raw,$skip,$raw.Length-$skip)
    if($before.Contains([char]0)){throw '配置编码不明确，已保留。'}
    $nl=if($before.Contains([char]10) -and !$before.Contains([char]13)){"`n"}else{"`r`n"}
    $rows=[regex]::Split($before,'(?<=\n)')
    $found=@{};$where=-1;$inside=$false
    for($i=0;$i -lt $rows.Count;$i++){
        if($rows[$i] -match '^\s*\[([^\]]+)\]'){
            $inside=$Matches[1].Trim() -eq 'Setting'
            if($inside -and $where -lt 0){$where=$i}
        }elseif($inside -and $rows[$i] -match '^\s*(\w+)\s*=' -and $Keys -contains $Matches[1]){
            $found[$Matches[1]]=$true
            if($rows[$i] -notmatch '^(?<start>\s*\w+\s*=[ \t]*)[^;\r\n]*?(?<end>[ \t]*(?:;[^\r\n]*)?\r?\n?)$'){throw '配置格式异常，已保留。'}
            $rows[$i]=$Matches.start+'0'+$Matches.end
        }
    }
    $missing=''
    foreach($key in $Keys){if(!$found[$key]){$missing+=$key+'=0'+$nl}}
    if($where -lt 0){$after='[Setting]'+$nl+$missing+$before}
    else{
        if($missing){
            if(!$rows[$where].EndsWith([char]10)){$rows[$where]+=$nl}
            $rows[$where]+=$missing
        }
        $after=$rows -join ''
    }
    if($after -ceq $before){return $true}
    $tmp=$File+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    try{
        $fs=[IO.File]::Open($tmp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try{
            foreach($bytes in @($enc.GetPreamble(),$enc.GetBytes($after))){$fs.Write($bytes,0,$bytes.Length)}
            $fs.Flush()
        }finally{$fs.Dispose()}
        Assert-SgUpdatePath $File
        if($exists){
            if(![Linq.Enumerable]::SequenceEqual([byte[]]$raw,[IO.File]::ReadAllBytes($File))){throw '设置已被其他程序修改，关闭设置后重试。'}
            # The Windows PowerShell 5.1 binder can turn a null backup argument into an empty path.
            $backup=$tmp+'.orig'
            [IO.File]::Replace($tmp,$File,$backup)
            [IO.File]::Delete($backup)
        }else{[IO.File]::Move($tmp,$File)}
        if([IO.File]::ReadAllText($File,$enc) -cne $after){throw '设置回读不一致，请关闭设置后重试。'}
        return $true
    }finally{if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}}
}
function Protect-SgUpdates([string]$Target,[string]$Version){
    $ErrorActionPreference='Stop'
    if($Version -notin '11.0.0.4909','16.11.0.6387'){throw '更新保护版本不匹配。'}
    $base=[IO.Path]::GetFullPath($Target).TrimEnd('\')
    Assert-SgUpdatePath $base
    if([IO.Path]::GetFileName($base) -ne 'SogouInput' -or ![IO.File]::Exists((Join-Path $base "$Version\SGTool.exe"))){throw '请重新检测搜狗安装目录。'}
    Assert-SogouTarget $base $Version
    $keys='UpUseBT','AutoUpdate','UpdateOption_AutoUpdate','ForcedAutoUpdate','CellDictAutoUpate','FCDAutoUpdate','UrlGuide_AutoUpdate'
    $problems=@()
    foreach($rel in "$Version\PinyinUp.exe","$Version\SGDownload.exe",'SogouExe\SogouSvc.exe','SogouExe\HWSignatureEx.dll'){
        try{
            $file=Join-Path $base $rel
            Assert-SgUpdatePath $file
            if(![IO.File]::Exists($file)){
                $stub=[IO.File]::Open($file,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
                $stub.Dispose()
            }
            $item=Get-Item -LiteralPath $file -Force
            if($item.Length -ne 0){throw '非空文件已保留'}
            if(!$item.IsReadOnly){$item.IsReadOnly=$true;$item.Refresh()}
            if(!$item.IsReadOnly -or $item.Length -ne 0){throw '占位复核失败'}
        }catch{$problems+="请检查 $rel，已有文件会保留"}
    }
    try{
        $reg='HKCU:\Software\SogouInput'
        if(!(Test-Path -LiteralPath $reg)){[void](New-Item -Path $reg -Force)}
        foreach($k in $keys){[void](New-ItemProperty -LiteralPath $reg -Name $k -PropertyType DWord -Value 0 -Force)}
        $read=Get-ItemProperty -LiteralPath $reg
        foreach($k in $keys){if($null -eq $read.$k -or $read.$k -ne 0){throw '回读失败'}}
    }catch{$problems+='请检查当前用户的升级开关'}
    $ll=Join-Path $env:USERPROFILE 'AppData\LocalLow'
    $count=0
    try{
        if(Set-SgUpdateIni (Join-Path $ll 'SogouPY\env.ini') $keys -Create){$count++}
    }catch{$problems+='全局配置未能复核'}
    try{
        $root=Join-Path $ll 'SogouPY.users'
        Assert-SgUpdatePath $root
        if([IO.Directory]::Exists($root)){
            foreach($account in Get-ChildItem -LiteralPath $root -Directory -Force){
                if($account.Attributes -band [IO.FileAttributes]::ReparsePoint){$problems+='已跳过链接目录';continue}
                try{
                    if(Set-SgUpdateIni (Join-Path $account.FullName 'env.ini') $keys){$count++}
                }catch{$problems+='账号配置未能复核，请关闭设置后重试'}
            }
        }
    }catch{$problems+='未能核对本机账号目录'}
    if($problems.Count){throw ('更新保护未完整通过。'+(($problems|Sort-Object -Unique) -join '。'))}
    return "已核对 4 个只读占位、注册表和 $count 份配置中的 7 项更新开关。"
}
function Get-SgCefManifest {
    return @{
        'SG1.0.0.10.dll'='601D5D07D10CA401736FF468FE36ABBF4FB596ED6B498D89BCEFE7B1CF5DB348'
        'SGMiniBrowserHelperHost.dll'='601D5D07D10CA401736FF468FE36ABBF4FB596ED6B498D89BCEFE7B1CF5DB348'
        'SGMiniBrowserHelperHost1.0.0.10.dll'='601D5D07D10CA401736FF468FE36ABBF4FB596ED6B498D89BCEFE7B1CF5DB348'
        'cef.pak'='F7C12B789CD28AD0879B848CC31CF91AFCF4FB6CC27D6F26CB0311A3782CFECC'
        'chrome_elf.dll'='4C4667303BB292633CFDFEE58EB2386287893844A292189BFD94BDF862684EC9'
        'icudtl.dat'='594637E10B8F5C97157413528F0CBF5BC65B4AB9E79F5FA34FE268092655EC57'
        'libcef.dll'='942E638C91A4AF33723E46138080FF34476BDF0DBCF31A3CDECE29027693A6FB'
        'locales\en-US.pak'='77062A07B1F242A19E8B917C5FC6D34F7B9BA294BA014143983475CC5189994A'
        'locales\zh-CN.pak'='4EEF78CB12CFB5385DB3F1DEC7252DA7670D3A0D9A860517CB1EA66B2C7C7696'
        'natives_blob.bin'='1CAE202ADA016CF455ABF69D583524A1D37A1371AD4EFDFAC4BAED07C6402BDD'
        'snapshot_blob.bin'='D1E85849C44DF27A0BBD4A05A795125AE29799830BEEBF600B6C800C9E07DDFE'
        'v8_context_snapshot.bin'='A286E620BDFB4487A0F38FEC7FD4858CA8ADE90DBA28C3A67F4BC7FEF6CA7D16'
    }
}
function Remove-SgCef([string]$Shared){
    $ErrorActionPreference='Stop'
    $dir=Join-Path $Shared 'SGAIAssistant\Browser'
    Assert-SgUpdatePath $dir
    if(![IO.Directory]::Exists($dir)){return '已使用本地设置，无需清理 CEF。'}
    $refs=Get-SgCefManifest
    $files=@()
    $bytes=0L
    foreach($sub in '','locales'){
        $d=if($sub){Join-Path $dir $sub}else{$dir}
        Assert-SgUpdatePath $d
        if(![IO.Directory]::Exists($d)){continue}
        foreach($f in (Get-ChildItem -LiteralPath $d -Force)){
            Assert-SgUpdatePath $f.FullName
            if($f.PSIsContainer -and !$sub -and $f.Name -eq 'locales'){continue}
            $key=$f.FullName.Substring($dir.Length+1)
            if($f.PSIsContainer -or !$refs.ContainsKey($key) -or (Get-FileHash -LiteralPath $f.FullName).Hash -ne $refs[$key]){
                throw "网页运行库存在未知文件，已保留。$key"
            }
            $files+=$key;$bytes+=$f.Length
        }
    }
    if(!$files.Count){return '未发现 CEF 文件。'}
    $held=@()
    try{
        foreach($rel in $files){
            $p=Join-Path $dir $rel
            Assert-SgUpdatePath $p
            $held+=[IO.File]::Open($p,'Open','Read','None')
        }
    }catch{throw 'CEF 正在使用或无法访问。请关闭搜狗设置、登录窗口后再试。'}
    finally{foreach($h in $held){$h.Dispose()}}
    $bak=$dir+'.offline-'+[guid]::NewGuid().ToString('N')
    [IO.Directory]::Move($dir,$bak)
    try{
        foreach($rel in $files){
            $p=Join-Path $bak $rel
            Assert-SgUpdatePath $p
            if((Get-FileHash -LiteralPath $p).Hash -ne $refs[$rel]){throw '文件已改变，停止清理。'}
        }
        foreach($rel in $files){
            $p=Join-Path $bak $rel
            Assert-SgUpdatePath $p
            [IO.File]::Delete($p)
        }
        if([IO.Directory]::Exists("$bak\locales")){[IO.Directory]::Delete("$bak\locales")}
        [IO.Directory]::Delete($bak)
    }catch{
        if([IO.Directory]::Exists($bak) -and ![IO.Directory]::Exists($dir)){[IO.Directory]::Move($bak,$dir)}
        throw
    }
    return ('已移除 CEF {0} 个文件，释放 {1:N2} MiB。' -f $files.Count,($bytes/1MB))
}
function Set-SgLegacySettings([string]$Target,[string]$Version){
    if($Version -ne '16.11.0.6387'){return}
    $tool=Join-Path $Target "$Version\SGTool.exe"
    Assert-SgUpdatePath $tool
    if(![IO.File]::Exists($tool)){throw '缺少 SGTool.exe，无法创建属性设置快捷方式。'}
    $dir=Join-Path ([Environment]::GetFolderPath('CommonStartMenu')) 'Programs\搜狗输入法'
    $path=Join-Path $dir '设置.lnk'
    Assert-SgUpdatePath $path
    [void][IO.Directory]::CreateDirectory($dir)
    $ws=New-Object -ComObject WScript.Shell
    $lnk=$ws.CreateShortcut($path)
    if($lnk.TargetPath -eq $tool -and $lnk.Arguments -eq '--appid=config'){return}
    $lnk.TargetPath=$tool
    $lnk.Arguments='--appid=config'
    $lnk.WorkingDirectory=[IO.Path]::GetDirectoryName($tool)
    $lnk.Description='搜狗输入法属性设置'
    $lnk.Save()
}
function Install-SgCef([string]$Package,[string]$Version,[string]$Shared,[string]$Profile){
    if($Version -ne '16.11.0.6387'){return}
    $ErrorActionPreference='Stop'
    $from=Join-Path $Package 'CEFRuntime'
    $to=Join-Path $Shared 'SGAIAssistant\Browser'
    $backup=Join-Path $Shared ('SGAIInstall\BrowserBackups\'+[guid]::NewGuid().ToString('N'))
    $refs=Get-SgCefManifest
    foreach($rel in $refs.Keys){
        $src=Join-Path $from $rel
        Assert-SgUpdatePath $src
        if(![IO.File]::Exists($src) -or (Get-FileHash -LiteralPath $src).Hash -ne $refs[$rel]){throw "缺少匹配的 CEF 文件，请使用 16.11 可加组件版。$rel"}
        Assert-SgUpdatePath (Join-Path $to $rel)
    }
    Assert-SgUpdatePath $backup
    foreach($rel in $refs.Keys){
        $f=Get-Item -LiteralPath (Join-Path $from $rel)
        $dst=Join-Path $to $rel
        $expected=$refs[$rel]
        if([IO.File]::Exists($dst)){
            $old=(Get-FileHash -LiteralPath $dst).Hash
            if($old -eq $expected){continue}
            if($old -ne '530EE4057D3A3DC35684684E51627A9B27BEF4AD56CBF37DDCED2507799DCDFF' -or $rel -notin 'SGMiniBrowserHelperHost.dll','SG1.0.0.10.dll','SGMiniBrowserHelperHost1.0.0.10.dll'){
                throw "现有网页运行库与配套文件不同，已保留原件。请核对 $dst"
            }
            [void][IO.Directory]::CreateDirectory($backup)
            [IO.File]::Copy($dst,(Join-Path $backup $rel))
        }
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
        [IO.File]::Copy($f.FullName,$dst,$true)
        if((Get-FileHash -LiteralPath $dst).Hash -ne $expected){throw "网页运行库校验失败 $rel"}
    }
}
function Install-SogouRuntime([string]$Package,[string]$Version,[string]$Shared,[string]$Profile,[bool]$Cloud=$false){
    if($Version -ne '16.11.0.6387'){return}
    $ErrorActionPreference='Stop'
    if($Cloud){Install-SgCef $Package $Version $Shared $Profile}
    else{Remove-SgCef $Shared}
    $seed=Join-Path $Package 'DictSeed\sgim_gd_em_ext.bin'
    $local=Join-Path $Profile 'AppData\LocalLow\SogouPY.users\00000001\sgim_gd_em_ext.bin'
    if([IO.File]::Exists($seed) -and ![IO.File]::Exists($local)){
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($local))
        [IO.File]::Copy($seed,$local,$false)
    }
}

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
function Save-SgFileRecord([string]$Target,[string]$Version,$Items,[string[]]$Extra){
    $ErrorActionPreference='Stop'
    $dir=[IO.Path]::GetFullPath($Target).TrimEnd('\')
    $list=New-Object System.Collections.ArrayList
    $all=@($Items)
    foreach($name in $Extra){
        if(!$name){continue}
        $p=Join-Path $dir $name
        if([IO.File]::Exists($p)){$all+=[pscustomobject]@{Src=$p;Dst=$p}}
    }
    foreach($pair in $all){
        $dst=[IO.Path]::GetFullPath($pair.Dst)
        if(!$dst.StartsWith($dir+'\',[StringComparison]::OrdinalIgnoreCase)){throw '清单中出现安装目录外的文件。'}
        $rel=$dst.Substring($dir.Length+1)
        if($rel -match '^(Skins|AllSkin)\\' -or $rel -match '\.(ssf|bak|txt)$'){continue}
        if(![IO.File]::Exists($dst)){throw "未找到已复制文件 $rel"}
        $hash=(Get-FileHash -LiteralPath $pair.Src -Algorithm SHA256).Hash
        if(!$hash){throw "文件校验失败 $rel"}
        [void]$list.Add([pscustomobject]@{Name=$rel;Hash=$hash})
    }
    $out=Join-Path $dir 'SGAI-files.json'
    $tmp=$out+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    $data=[pscustomobject]@{Version=$Version;Location=$dir;Items=@($list)}
    [IO.File]::WriteAllText($tmp,($data|ConvertTo-Json -Depth 4),[Text.UTF8Encoding]::new($true))
    Move-Item -LiteralPath $tmp -Destination $out -Force -ErrorAction Stop
}
