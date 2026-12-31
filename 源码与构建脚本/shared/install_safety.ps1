# Windows PowerShell 5.1. Every record is durable before its corresponding write.
# Backups and recovery metadata are kept outside writable application and TEMP directories.
function Get-SgStateRoot {
    return Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'SogouAI.InstallState'
}

function Assert-SgLocalFile([string]$Path) {
    if ($Path -notmatch '^[A-Za-z]:\\' -or $Path.Substring(2) -match '[:*?\[\]]|(?:^|\\)\.\.?(?:\\|$)|[ .](?:\\|$)') {
        throw "无效文件路径 $Path"
    }
    $full = [IO.Path]::GetFullPath($Path)
    for ($p = $full; $p -and $p.Length -gt 3; $p = [IO.Path]::GetDirectoryName($p)) {
        try {
            if ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint) {
                throw "路径包含链接，已停止 $p"
            }
        } catch [IO.FileNotFoundException] {} catch [IO.DirectoryNotFoundException] {}
    }
    return $full
}

function Get-SgDigest([string]$Path) {
    if ([IO.Directory]::Exists($Path)) { throw "目标是目录 $Path" }
    try { $file = [IO.File]::OpenRead($Path) }
    catch [IO.FileNotFoundException] { return '' }
    catch [IO.DirectoryNotFoundException] { return '' }
    $hash = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($hash.ComputeHash($file)).Replace('-', '') }
    finally { $hash.Dispose(); $file.Dispose() }
}

function Assert-SgQueueClear {
    $key = Get-Item -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -ErrorAction Stop
    try {
        foreach ($field in 'PendingFileRenameOperations','PendingFileRenameOperations2') {
            foreach ($entry in $key.GetValue($field)) {
                if ($entry -match '\\(?:System32|SysWOW64)\\(?:Sogou(?:PY|TSF)\.ime|IME\\SogouPY\\Sogou(?:ImeBroker|Win10Setup)\.exe)$|\\SGAIInstall\\Pending\\') {
                    throw '有未完成的搜狗重启任务。请保存工作并重启后重试，本次未改动队列。'
                }
            }
        }
    } finally { $key.Dispose() }
}

function Write-SgJson([string]$Path, $Value) {
    $data = [Text.Encoding]::UTF8.GetBytes(($Value | ConvertTo-Json -Depth 8 -Compress))
    $tmp = $Path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    $stream = [IO.File]::Open($tmp, 'CreateNew', 'Write', 'None')
    try { $stream.Write($data, 0, $data.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
    [IO.File]::Move($tmp, $Path)
}

function New-SgTransaction([string]$Target, [string]$Version) {
    $ErrorActionPreference = 'Stop'
    if (![Environment]::Is64BitProcess -or $Version -notin '11.0.0.4909','16.11.0.6387') { throw '安装环境或版本不匹配。' }
    $dir = Assert-SgLocalFile $Target
    if ([IO.Path]::GetFileName($dir) -ne 'SogouInput') { throw '请使用 SogouInput 专用目录。' }
    Assert-SgQueueClear
    $root = Assert-SgLocalFile (Get-SgStateRoot)
    [void][IO.Directory]::CreateDirectory($root)
    $active = Assert-SgLocalFile (Join-Path $root 'active.json')
    if ([IO.File]::Exists($active)) { throw '发现未完成的安装，请在安装向导中点「恢复中断」后再试。' }
    $id = [guid]::NewGuid().ToString('N')
    $folder = Join-Path $root $id
    [void][IO.Directory]::CreateDirectory($folder)
    $journal = [pscustomobject]@{
        Id=$id; Version=$Version; Target=$dir
        Sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    }
    Write-SgJson $active $journal
    return [pscustomobject]@{Folder=$folder; Active=$active; Info=$journal; Count=0; OldRules=@(); NetworkConsent=$null; NetworkWarning=""; JournalFailed=$false}
}

function Add-SgRecord($Tx, $Record) {
    $Tx.Count++
    try { Write-SgJson (Join-Path $Tx.Folder ('{0:D6}.json' -f $Tx.Count)) $Record }
    catch { $Tx.JournalFailed=$true; throw }
}

function New-SgFilePlan($Tx, $Items) {
    $ErrorActionPreference = 'Stop'
    $seen = @{}
    foreach ($pair in $Items) {
        $dst = Assert-SgLocalFile $pair.Dst
        if ($seen.ContainsKey($dst)) { throw "重复目标 $dst" }
        $seen[$dst] = $true
        $src = Assert-SgLocalFile $pair.Src
        $new = Get-SgDigest $src
        if (!$new) { throw "缺少安装文件 $src" }
        $old = Get-SgDigest $dst
        if ($old -eq $new) { continue }
        $save = [guid]::NewGuid().ToString('N') + '.bak'
        if ($old) {
            $backup = Join-Path $Tx.Folder $save
            [IO.File]::Copy($dst, $backup)
            if ((Get-SgDigest $backup) -ne $old) { throw "备份校验失败 $dst" }
        }
        [pscustomobject]@{Kind='File'; Dst=$dst; Src=$src; Before=$old; After=$new; Save=$save}
    }
}

function Write-SgFile([string]$Src, [string]$Dst, [string]$Before, [string]$After) {
    $ErrorActionPreference = 'Stop'
    [void](Assert-SgLocalFile $Dst)
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Dst))
    $tmp = $Dst + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    try {
        [IO.File]::Copy($Src, $tmp)
        if ((Get-SgDigest $tmp) -ne $After) { throw "写入前校验失败 $Dst" }
        [void](Assert-SgLocalFile $Dst)
        if ((Get-SgDigest $Dst) -ne $Before) { throw "文件已发生变化 $Dst" }
        if ($Before) {
            # File.Replace requires a destination on the same volume. Do not enqueue delayed replacements.
            [IO.File]::Replace($tmp, $Dst, $tmp + '.old')
            if ((Get-SgDigest ($tmp + '.old')) -ne $Before) {
                throw "替换时发生并发修改，请核对 $tmp.old"
            }
            [IO.File]::Delete($tmp + '.old')
        } else { [IO.File]::Move($tmp, $Dst) }
        $current=Get-SgDigest $Dst
        if ($current -ne $After) {
            if ([IO.Path]::GetFileName($Dst) -eq 'hosts') {
                $detail=if(!$current){'未找到文件'}elseif($current -eq $Before){'已变回写入前的内容'}else{'内容与写入前及预期结果均不一致'}
                throw "hosts 写入后校验失败，$detail。请检查 hosts 管理工具和系统防护记录。"
            }
            throw "写入后校验失败 $Dst"
        }
    } finally {
        if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) }
    }
}

function Install-SgFiles($Tx, $Plan) {
    $ErrorActionPreference = 'Stop'
    foreach ($entry in $Plan) {
        Add-SgRecord $Tx $entry
        Write-SgFile $entry.Src $entry.Dst $entry.Before $entry.After
    }
}

function Get-SgSystemFiles([string]$Package, [string]$Windows) {
    foreach ($arch in 'System32','SysWOW64') {
        foreach ($name in 'SogouPY.ime','SogouTSF.ime','IME\SogouPY\SogouImeBroker.exe','IME\SogouPY\SogouWin10Setup.exe') {
            $from = if ($name -like '*\SogouImeBroker.exe') { 'System32' } else { $arch }
            [pscustomobject]@{Src=(Join-Path $Package "$from\$name"); Dst=(Join-Path $Windows "$arch\$name")}
        }
    }
}

function Assert-SgFiles($Items) {
    foreach ($pair in $Items) {
        $hash = Get-SgDigest (Assert-SgLocalFile $pair.Src)
        if (!$hash -or $hash -ne (Get-SgDigest (Assert-SgLocalFile $pair.Dst))) { throw "缺少文件或内容不符 $($pair.Dst)" }
    }
}

function Undo-SgFile($Tx, $Record) {
    $dst = Assert-SgLocalFile $Record.Dst
    $now = Get-SgDigest $dst
    if ($now -eq $Record.Before) { return }
    if ($now -ne $Record.After) {
        if ([IO.Path]::GetFileName($dst) -eq 'hosts') { throw 'hosts 当前内容与备份及预期均不匹配，或文件已不存在。为保护自定义条目，未强制覆盖。请保留备份并核对差异。' }
        throw "文件被其他程序修改，保留现场 $dst"
    }
    if ($Record.Before) {
        if ($Record.Save -notmatch '^[a-f0-9]{32}\.bak$') { throw '备份编号无效。' }
        $copy = Assert-SgLocalFile (Join-Path $Tx.Folder $Record.Save)
        Write-SgFile $copy $dst $now $Record.Before
    } else {
        if ($Record.Placeholder) { (Get-Item -LiteralPath $dst -Force -ErrorAction Stop).IsReadOnly=$false }
        [IO.File]::Delete($dst)
    }
}

function New-SgPlaceholder($Tx, [string]$Path) {
    $dst = Assert-SgLocalFile $Path
    if (![IO.File]::Exists($dst)) {
        Add-SgRecord $Tx @{Kind='File';Dst=$dst;Before='';After='E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855';Placeholder=$true}
    } else {
        $existing = Get-Item -LiteralPath $dst -Force -ErrorAction Stop
        if (!$existing.Length -and !$existing.IsReadOnly) {
            Add-SgRecord $Tx @{Kind='ReadOnly';Dst=$dst}
        }
    }
    Set-SgEmptyPlaceholder $dst
}

function Read-SgValue([string]$Path, [string]$Name) {
    $key = Get-Item -LiteralPath $Path -ErrorAction Stop
    try {
        if ($key.GetValueNames() -notcontains $Name) { return $null }
        $kind = $key.GetValueKind($Name).ToString()
        if ($kind -notin 'String','ExpandString','DWord') { throw "注册值类型异常，保留原值 $Path $Name" }
        return [pscustomobject]@{Type=$kind; Value=$key.GetValue($Name,$null,'DoNotExpandEnvironmentNames')}
    } finally { $key.Dispose() }
}

function Test-SgValue($Left, $Right) {
    if (!$Left -or !$Right) { return (!$Left -and !$Right) }
    return ($Left.Type -eq $Right.Type -and [string]$Left.Value -ceq [string]$Right.Value)
}

function Set-SgValue($Tx, [string]$Path, [string]$Name, [string]$Type, $Value) {
    $ErrorActionPreference = 'Stop'
    $actualName = if ($Name -eq '(default)') { '' } else { $Name }
    $old = Read-SgValue $Path $actualName
    $new = [pscustomobject]@{Type=$Type;Value=$Value}
    if (Test-SgValue $old $new) { return }
    if ($Tx) { Add-SgRecord $Tx @{Kind='Value'; Path=$Path; Name=$actualName; Before=$old; After=$new} }
    Set-ItemProperty -LiteralPath $Path -Name $Name -Type $Type -Value $Value -ErrorAction Stop
    if (!(Test-SgValue (Read-SgValue $Path $actualName) $new)) { throw "注册值回读不一致 $Path $Name" }
}

function Undo-SgValue($Record) {
    $name = if ($Record.Name) { $Record.Name } else { '(default)' }
    $current = Read-SgValue $Record.Path $Record.Name
    if (Test-SgValue $current $Record.Before) { return }
    if (!(Test-SgValue $current $Record.After)) { throw "注册值已经变化 $($Record.Path) $name" }
    if ($Record.Before) {
        Set-SgValue $null $Record.Path $name $Record.Before.Type $Record.Before.Value
    } else {
        Remove-ItemProperty -LiteralPath $Record.Path -Name $name -ErrorAction Stop
        if (Read-SgValue $Record.Path $Record.Name) { throw "注册值撤销失败 $($Record.Path) $name" }
    }
}

function Get-SgComServer([string]$View) {
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine', $View)
    $key = $null
    try {
        $key = $base.OpenSubKey('SOFTWARE\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}\InProcServer32')
        if (!$key) { throw "缺少 $View 的 InProcServer32" }
        return $key.GetValue('')
    } finally { if ($key) { $key.Dispose() }; $base.Dispose() }
}

function Assert-SgRegistration {
    $ErrorActionPreference = 'Stop'
    foreach ($spec in @(@('Registry64','System32'),@('Registry32','SysWOW64'))) {
        $expected = Join-Path $env:SystemRoot ($spec[1] + '\SogouTSF.ime')
        $actual = Get-SgComServer $spec[0]
        if ($actual -isnot [string] -or ![string]::Equals($actual, $expected, [StringComparison]::OrdinalIgnoreCase)) {
            throw "$($spec[0]) InProcServer32 应指向 $expected，实际为 $actual"
        }
    }
}

function Read-SgPackageScript([string]$Package, [string]$Name) {
    $file = Assert-SgLocalFile (Join-Path $Package $Name)
    $bytes = [IO.File]::ReadAllBytes($file)
    # GUI builds carry hashes of the trusted source scripts. The unpacked CLI uses its local package.
    if ($script:SgScriptHashes) {
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') }
        finally { $sha.Dispose() }
        if ($hash -ne $script:SgScriptHashes[$Name]) { throw "随包脚本校验失败 $Name" }
    }
    return [Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xfeff)
}

function Invoke-SgRegistration($Tx, [string]$Package, [string]$Target, [switch]$InputOnly) {
    $ErrorActionPreference = 'Stop'
    $code = Read-SgPackageScript $Package 'apply_reg.ps1'
    $result = @(& ([scriptblock]::Create($code)) -InstallDir $Target -InputOnly:$InputOnly -Transaction $Tx)
    $errors = @($result | Where-Object { $_ -like 'FAIL *' })
    if ($errors.Count -or !($result -match '^keys=\d+ vals=[1-9]\d* fail=0$')) {
        throw ('注册表未通过核对 ' + ($errors -join ' / '))
    }
    Assert-SgRegistration
}

function Get-SgNetworkNotice {
    $ErrorActionPreference='Stop'
    try {
        $profiles=@(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)
        $bad=@(foreach($name in 'Domain','Public','Private'){
            $row=@($profiles|Where-Object Name -eq $name)
            if($row.Count -ne 1 -or [string]$row[0].Enabled -ne 'True' -or [string]$row[0].AllowLocalFirewallRules -eq 'False'){$name}
        })
        if($bad.Count){return ('防火墙配置未启用或不接受本地规则：'+($bad -join '、'))}
        $hostsFile=Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
        if(![IO.File]::Exists($hostsFile) -or ([IO.File]::GetAttributes($hostsFile) -band [IO.FileAttributes]::ReadOnly)){return 'hosts 不存在或只读。'}
    }catch{return '无法提前确认防火墙或 hosts 状态。'}
}
function Confirm-SgNetworkGap($Tx,[string]$Reason){
    if($Tx -and $Tx.NetworkWarning){return}
    $accepted=$false
    if($Tx -and $Tx.NetworkConsent -and !$Tx.JournalFailed){
        $answer=@(& $Tx.NetworkConsent $Reason)
        $accepted=$answer.Count -eq 1 -and $answer[0] -is [bool] -and $answer[0]
    }
    if(!$accepted){
        throw "联网策略未生效，已停止注册。$Reason"
    }
    $Tx.NetworkWarning="联网限制未通过验证，搜狗可能联网。$Reason"
}
function Assert-SgNetwork([string]$Target, [string]$Version, [bool]$Online, $Tx) {
    if($Tx -and $Tx.NetworkWarning){return}
    $ignore = @()
    if ($Tx) { $ignore = @($Tx.OldRules | ForEach-Object { $_.Name }) }
    $reason=''
    if (!(Test-SogouNetworkPolicy $Target $Version $Online -IgnoreNames $ignore -Reason ([ref]$reason))) {
        Confirm-SgNetworkGap $Tx $reason
    }
}

function Start-SgInstallPolicy($Tx, [string]$Target, [string]$Version, [bool]$Online) {
    $ErrorActionPreference = 'Stop'
    try { $note = Set-SogouNetwork $Target $Version $Online -Transaction $Tx }
    catch {
        if($Tx.JournalFailed -or $_.Exception.Message -match '备份校验失败|数据范围|路径包含链接|无效文件路径|替换时发生并发修改'){throw}
        Confirm-SgNetworkGap $Tx $_.Exception.Message
        return $Tx.NetworkWarning
    }
    Assert-SgNetwork $Target $Version $Online $Tx
    if($Tx.NetworkWarning){return $Tx.NetworkWarning}
    return $note
}

function Complete-SgTransaction($Tx) {
    [IO.File]::Move($Tx.Active, (Join-Path $Tx.Folder 'committed.json'))
    if (!$Tx.NetworkWarning -and $Tx.OldRules.Count) {
        try { $Tx.OldRules | Remove-NetFirewallRule -ErrorAction Stop }
        catch { Write-Warning ('旧防火墙规则清理未完成，请检查联网设置。' + $_.Exception.Message) }
    }
}

function Undo-SgTransaction($Tx) {
    $ErrorActionPreference = 'Stop'
    if (!$Tx -or ![IO.File]::Exists($Tx.Active)) { return }
    $active = [IO.File]::ReadAllText($Tx.Active) | ConvertFrom-Json
    if ($active.Id -ne $Tx.Info.Id -or $active.Sid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) {
        throw '恢复记录或安装账户已更改。'
    }
    $problems = @()
    $records = Get-ChildItem -LiteralPath (Assert-SgLocalFile $Tx.Folder) -File -Force | Where-Object Name -Match '^\d{6}\.json$' | Sort-Object Name -Descending
    foreach ($file in $records) {
        try {
            $entry = [IO.File]::ReadAllText((Assert-SgLocalFile $file.FullName)) | ConvertFrom-Json
            switch ($entry.Kind) {
                File { Undo-SgFile $Tx $entry }
                ReadOnly {
                    $dst = Assert-SgLocalFile $entry.Dst
                    $item = Get-Item -LiteralPath $dst -Force -ErrorAction Stop
                    if ($item.PSIsContainer -or $item.Length) { throw "占位文件已改变 $dst" }
                    if ($item.IsReadOnly) { $item.IsReadOnly = $false }
                }
                Value { Undo-SgValue $entry }
                Key {
                    if (Test-Path -LiteralPath $entry.Path) {
                        $key = Get-Item -LiteralPath $entry.Path
                        try { $empty = !$key.SubKeyCount -and !$key.ValueCount } finally { $key.Dispose() }
                        if ($empty) { Remove-Item -LiteralPath $entry.Path -ErrorAction Stop }
                    }
                }
                Rules {
                    foreach ($name in $entry.Names) {
                        if ($name -notmatch '^SGAI-v2-[a-f0-9]{32}$') { throw '规则编号无效。' }
                        $errors = @()
                        $rule = Get-NetFirewallRule -Name $name -PolicyStore PersistentStore -ErrorAction SilentlyContinue -ErrorVariable errors
                        foreach ($errorItem in $errors) {
                            if ($errorItem.CategoryInfo.Category -ne 'ObjectNotFound') { throw $errorItem }
                        }
                        if ($rule) {
                            if ($rule.Group -ne 'SGAI.Managed.Network.v2') { throw "防火墙规则已改变 $name" }
                            $rule | Remove-NetFirewallRule -ErrorAction Stop
                        }
                    }
                }
                Migration {
                    if ([IO.File]::Exists((Join-Path $entry.Backup 'manifest.json'))) {
                        $result = Undo-SgOfficialExtras $entry.Backup
                        if ($result.Conflicts) { throw "迁移备份存在冲突 $($entry.Backup)" }
                    }
                }
                default { throw '不认识的恢复记录。' }
            }
            [IO.File]::Move($file.FullName, $file.FullName + '.reverted')
        } catch { $problems += $file.Name + ' ' + $_.Exception.Message }
    }
    if ($problems.Count) { throw "有未恢复的更改，已保留备份 $($Tx.Folder)。$($problems -join ' / ')" }
    [IO.File]::Move($Tx.Active, (Join-Path $Tx.Folder 'reverted.json'))
}

function Resume-SgRollback {
    $root = Assert-SgLocalFile (Get-SgStateRoot)
    $path = Assert-SgLocalFile (Join-Path $root 'active.json')
    if (![IO.File]::Exists($path)) { return }
    $info = [IO.File]::ReadAllText($path) | ConvertFrom-Json -ErrorAction Stop
    if ($info.Id -notmatch '^[a-f0-9]{32}$') { throw '未完成安装的记录无效。' }
    $folder = Assert-SgLocalFile (Join-Path $root $info.Id)
    Assert-SgQueueClear
    Undo-SgTransaction ([pscustomobject]@{Folder=$folder;Active=$path;Info=$info})
}

function Get-SgPlainFiles([string]$Base){
    if(![IO.Directory]::Exists($Base)){return}
    $pending=New-Object 'System.Collections.Generic.Stack[string]'
    $pending.Push((Assert-SgLocalFile $Base))
    while($pending.Count){
        $top=$pending.Pop()
        foreach($f in Get-ChildItem -LiteralPath $top -Force -ErrorAction Stop){
            if($f.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
            if($f.PSIsContainer){$pending.Push($f.FullName)}else{$f}
        }
    }
}

function Get-SgCopyList([string]$Pkg,[string]$Target,[string]$Version,[bool]$Cloud,[bool]$Opt,[bool]$Hand){
    $folders=@{ProgramFiles=$Target}
    if($Cloud){$folders['Cloud']=Join-Path $Target $Version}
    if($Opt){$folders['Optional']=Join-Path $Target $Version}
    if($Hand){$folders['HandInput']=Join-Path $Target 'Components\HandInput'}
    foreach($part in $folders.Keys){
        $base=Join-Path $Pkg $part
        if(![IO.Directory]::Exists($base)){throw "缺少安装文件 $part"}
        foreach($file in Get-SgPlainFiles $base){
            $dst=Assert-SgLocalFile (Join-Path $folders[$part] (Get-SgRelative $base $file.FullName))
            [pscustomobject]@{Src=$file.FullName;Dst=$dst}
        }
    }
    foreach($name in 'uninstall.ps1','undo_install.ps1','apply_reg.ps1'){
        $dst=Assert-SgLocalFile (Join-Path $Target $name)
        [pscustomobject]@{Src=(Join-Path $Pkg $name);Dst=$dst}
    }
}

function New-SgRuntimePlan($Tx, [string]$Package, [bool]$Cloud, [string]$Shared, [string]$Profile) {
    $ErrorActionPreference = 'Stop'
    if ($Tx.Info.Version -ne '16.11.0.6387') { return }
    $seed = Join-Path $Package 'DictSeed\sgim_gd_em_ext.bin'
    $local = Join-Path $Profile 'AppData\LocalLow\SogouPY.users\00000001\sgim_gd_em_ext.bin'
    if ([IO.File]::Exists($seed) -and ![IO.File]::Exists($local)) {
        $new = @(New-SgFilePlan $Tx @([pscustomobject]@{Src=$seed;Dst=$local}))
        if ($new.Count -and !$new[0].Before) { $new[0] }
    }
    if (!$Cloud) { return }
    $refs = Get-SgCefManifest
    foreach ($rel in $refs.Keys) {
        $src = Join-Path $Package "CEFRuntime\$rel"
        $dst = Join-Path $Shared "SGAIAssistant\Browser\$rel"
        if ((Get-SgDigest (Assert-SgLocalFile $src)) -ne $refs[$rel]) { throw "网页运行库校验失败 $rel" }
        $changes = @(New-SgFilePlan $Tx @([pscustomobject]@{Src=$src;Dst=$dst}))
        if (!$changes.Count) { continue }
        $entry = $changes[0]
        if ($entry.After -ne $refs[$rel]) { throw "修复源发生变化 $src" }
        if ($entry.Before -and ($entry.Before -ne '530EE4057D3A3DC35684684E51627A9B27BEF4AD56CBF37DDCED2507799DCDFF' -or
            $rel -notin 'SGMiniBrowserHelperHost1.0.0.10.dll','SGMiniBrowserHelperHost.dll','SG1.0.0.10.dll')) {
            throw "现有网页运行库与配套文件不同，已保留原件。请核对 $dst"
        }
        $entry
    }
}

function New-SgInstallPlan($Tx, [string]$Package, [bool]$Cloud, [bool]$Opt, [bool]$Hand) {
    $ErrorActionPreference = 'Stop'
    if ($Hand) { Assert-SogouHand $Package }
    $system = @(Get-SgSystemFiles $Package $env:SystemRoot)
    $items = @(Get-SgCopyList $Package $Tx.Info.Target $Tx.Info.Version $Cloud $Opt $Hand)
    # Prepare both sets in full before stopping any process or changing the existing installation.
    $imePlan = @(New-SgFilePlan $Tx $system)
    $appPlan = @(New-SgFilePlan $Tx $items)
    if ($script:SgScriptHashes) {
        foreach ($item in $appPlan) {
            if ([IO.Path]::GetExtension($item.Src) -ne '.ps1') { continue }
            $name = [IO.Path]::GetFileName($item.Src)
            if ($item.After -ne $script:SgScriptHashes[$name]) { throw "维护脚本摘要不一致 $name" }
        }
    }
    $runtime = @(New-SgRuntimePlan $Tx $Package $Cloud $env:ProgramData $env:USERPROFILE)
    return [pscustomobject]@{System=$system; Items=$items; ImePlan=$imePlan; AppPlan=$appPlan; Runtime=$runtime}
}

function Install-SgSystem($Tx, $Plan) {
    if ($Plan.ImePlan.Count) {
        Get-Process ctfmon -ErrorAction SilentlyContinue |
            Where-Object SessionId -eq ([Diagnostics.Process]::GetCurrentProcess().SessionId) |
            Stop-Process -Force -ErrorAction SilentlyContinue
    }
    Install-SgFiles $Tx $Plan.ImePlan
    Assert-SgFiles $Plan.System
}

function Invoke-SgHelper([string]$Program, [string]$Arguments, [int]$Seconds) {
    $ErrorActionPreference = 'Stop'
    $params = @{FilePath=(Assert-SgLocalFile $Program); WorkingDirectory=[IO.Path]::GetDirectoryName($Program)
                WindowStyle='Hidden'; PassThru=$true; ErrorAction='Stop'}
    if ($Arguments) { $params.ArgumentList = $Arguments }
    $process = Start-Process @params
    try {
        if (!$process.WaitForExit($Seconds * 1000)) {
            $process.Kill()
            [void]$process.WaitForExit(5000)
            throw "注册助手运行超时 $Program"
        }
        if ($process.ExitCode -ne 0) { throw "注册助手退出码 $($process.ExitCode) $Program" }
    } finally { $process.Dispose() }
}

function Invoke-SgInstallHelpers($Tx, $Plan, [bool]$Online) {
    $ErrorActionPreference = 'Stop'
    $dir = Join-Path $Tx.Info.Target $Tx.Info.Version
    Assert-SgNetwork $Tx.Info.Target $Tx.Info.Version $Online $Tx
    Assert-SgRegistration
    Assert-SgFiles $Plan.System
    Assert-SgFiles $Plan.Items
    Invoke-SgHelper (Join-Path $dir 'Install64.exe') '-i' 60
    Invoke-SgHelper "$env:SystemRoot\System32\IME\SogouPY\SogouImeBroker.exe" '-RegServer' 15
    foreach ($arch in 'System32','SysWOW64') {
        Invoke-SgHelper "$env:SystemRoot\$arch\IME\SogouPY\SogouWin10Setup.exe" '' 30
    }
    Assert-SgRegistration
}

function Enable-SgRepairProfile {
    $ErrorActionPreference='Stop'
    $tip = '0804:{E7EA138E-69F8-11D7-A6EA-00065B844310}{E7EA138F-69F8-11D7-A6EA-00065B844311}'
    $langs=Get-WinUserLanguageList
    if($langs.InputMethodTips -notcontains $tip){
        $cn=$langs | Where-Object {$_.LanguageTag -in 'zh-CN','zh-Hans-CN','zh-Hans'} | Select-Object -First 1
        if(!$cn){$cn=(New-WinUserLanguageList 'zh-CN')[0];[void]$langs.Add($cn)}
        if($cn.InputMethodTips -notcontains $tip){[void]$cn.InputMethodTips.Add($tip)}
        Set-WinUserLanguageList $langs -Force
    }
    if((Get-WinUserLanguageList).InputMethodTips -notcontains $tip){throw '系统语言列表未能启用搜狗。请在语言设置中检查简体中文键盘。'}
    if(!(Get-Process ctfmon -ErrorAction SilentlyContinue | Where-Object SessionId -eq ([Diagnostics.Process]::GetCurrentProcess().SessionId))){
        Start-Process "$env:SystemRoot\System32\ctfmon.exe" -WindowStyle Hidden
        Start-Sleep -Milliseconds 750
    }
    foreach ($arch in 'System32','SysWOW64') {
        $ps=Join-Path $env:SystemRoot "$arch\WindowsPowerShell\v1.0\powershell.exe"
        $test='try { $null=[Activator]::CreateInstance([type]::GetTypeFromCLSID([guid]"E7EA138E-69F8-11D7-A6EA-00065B844310")); exit 0 } catch {exit 1}'
        $probe=Start-Process -FilePath $ps -ArgumentList ('-NoProfile -NonInteractive -EncodedCommand '+[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($test))) -PassThru -WindowStyle Hidden
        if(!$probe.WaitForExit(12000) -or $probe.ExitCode -ne 0){throw "$arch 输入服务未能加载，请重启后重试。"}
    }
    Log '已核对语言列表和两种位数的输入服务。'
}

function Invoke-SgRepairPlan([string]$Package, [string]$Dest, [string]$Version, $Sources, [scriptblock]$NetworkConsent=$null) {
    $ErrorActionPreference = 'Stop'
    $items = @(foreach ($key in $Sources.Files.Keys) {
        $entry = $Sources.Files[$key]
        if ((Get-SgDigest (Assert-SgLocalFile $entry.Source)) -ne $entry.Hash) { throw "修复源已改变 $key" }
        $dst = if ($key.StartsWith('ProgramFiles\')) {
            Join-Path $Dest $key.Substring(13)
        } else { Join-Path $env:SystemRoot $key }
        [pscustomobject]@{Src=$entry.Source;Dst=$dst}
    })
    $tx = New-SgTransaction $Dest $Version
    $tx.NetworkConsent=$NetworkConsent
    try {
        $changes = @(New-SgFilePlan $tx $items)
        Install-SgFiles $tx $changes
        Assert-SgFiles $items
        # Respect the existing mode, including a full installation switched to restricted mode.
        $online = $false
        if (!(Test-SogouNetworkPolicy $Dest $Version $false)) {
            if (![IO.File]::Exists((Join-Path $Dest "$Version\PersonalCenter.cupf"))) {
                $online = $false
            } else { $online = $true }
        }
        Assert-SgNetwork $Dest $Version $online $tx
        Invoke-SgRegistration $tx $Package $Dest -InputOnly
        Assert-SgNetwork $Dest $Version $online $tx
        Invoke-SgHelper (Join-Path $Dest "$Version\Install64.exe") '-i' 30
        Assert-SgRegistration
        Enable-SgRepairProfile
        Assert-SgRegistration
        Assert-SgFiles $items
        Complete-SgTransaction $tx
    } catch {
        $failure=$_.Exception.Message
        try { Undo-SgTransaction $tx } catch { throw ($failure+' / '+$_.Exception.Message) }
        throw $failure
    }
}
