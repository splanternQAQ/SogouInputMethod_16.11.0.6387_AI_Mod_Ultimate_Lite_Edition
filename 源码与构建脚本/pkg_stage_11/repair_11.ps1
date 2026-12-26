# 11.0.0.4909 x64 专用。仅解出固定白名单，绝不运行旁边的安装器。
function Get-RepairPairs {
    $pairs = [ordered]@{
        'System32\SogouPY.ime' = '$PLUGINSDIR\SogouPY64.ime'
        'System32\SogouTSF.ime' = '$PLUGINSDIR\SogouTSF64.ime'
        'SysWOW64\SogouPY.ime' = '$PLUGINSDIR\SogouPY.ime'
        'SysWOW64\SogouTSF.ime' = '$PLUGINSDIR\SogouTSF.ime'
        'ProgramFiles\SogouExe\SogouExe.exe' = 'SogouExe\SogouExe.exe'
        'System32\IME\SogouPY\SogouImeBroker.exe' = '$SYSDIR\IME\SogouPY\SogouImeBroker.exe'
        'System32\IME\SogouPY\SogouWin10Setup.exe' = '$SYSDIR\IME\SogouPY\SogouWin10Setup.exe'
    }
    foreach ($n in 'SGTool.exe','SGMyInput.exe','UIPlugin.dll','Resource.dll','ImeFunc.dll','Skin.dat','SogouPY7.ime','SogouTSF.dll','Install64.exe','SearchCand.dll','SearchCand64.dll','sgutil.dll','HWSignature.dll','ZipLib.dll','ZipLib64.dll','sysmodel.bin','sgim_hz.bin','sgim_py.bin','sgim_eng.bin','sgim_url.bin','sgim_annex.bin','Config.cupf','Default.cupf','SoftKeyBoard.cupf') {
        $pairs['ProgramFiles\11.0.0.4909\'+$n] = '11.0.0.4909\'+$n
    }
    return $pairs
}
function Get-RepairHash([string]$File) {
    return (Get-FileHash -LiteralPath $File -Algorithm SHA256 -ErrorAction Stop).Hash
}
function Get-RepairSources([string]$Package,[string]$CompanionDir,[string]$Scratch) {
    $ErrorActionPreference='Stop'
    Assert-SogouImeFiles $Package
    $map = Get-RepairPairs
    $files = [ordered]@{}
    foreach ($key in $map.Keys) {
        $path = Join-Path $Package $key
        $files[$key] = [pscustomobject]@{ Source=$path; Hash=(Get-RepairHash $path) }
    }
    $origin = '内置 11.0 文件'
    try {
        $official = Get-ChildItem -LiteralPath $CompanionDir -Filter '*.exe' -File |
            Where-Object { $_.Length -eq 78601784 -and (Get-RepairHash $_.FullName) -eq '2D94D08015769713009F16C0E280BEBDFCB4CE64CE4C582B78D02EEB8DD4AC12' } |
            Select-Object -First 1
        if ($official) {
            $arc = Join-Path $Scratch 'official.exe'
            [void][IO.Directory]::CreateDirectory($Scratch)
            [IO.File]::Copy($official.FullName,$arc)
            if ((Get-RepairHash $arc) -ne '2D94D08015769713009F16C0E280BEBDFCB4CE64CE4C582B78D02EEB8DD4AC12') {throw '官方包读取期间已变化'}
            $tool = Join-Path $Package 'RepairTools\7z.exe'
            $selection = @($map.Values)
            $outDir = Join-Path $Scratch 'core'
            $result = & $tool x $arc ('-o'+$outDir) -y -bso0 -bsp0 @selection 2>&1
            if ($LASTEXITCODE -ne 0) { throw "解压返回 $LASTEXITCODE" }
            $checked = @{}
            foreach ($key in $map.Keys) {
                $src = Join-Path $outDir $map[$key]
                if ((Get-RepairHash $src) -ne $files[$key].Hash) { throw "文件与 11.0 不符 $key" }
                $checked[$key] = $src
            }
            foreach ($key in $map.Keys) { $files[$key].Source = $checked[$key] }
            $origin = '同目录官方 11.0b · '+$official.Name
        } else { Log '同目录未找到匹配的官方 11.0b，使用内置文件。' }
    } catch { Log ('官方包不可用，改用内置文件。'+$_.Exception.Message) }
    foreach ($n in 'SogouImeBroker.exe','SogouWin10Setup.exe') {
        $files['SysWOW64\IME\SogouPY\'+$n] = $files['System32\IME\SogouPY\'+$n]
    }
    Log ('修复来源　'+$origin)
    return [pscustomobject]@{ Origin=$origin; Files=$files }
}
function Restore-RepairFiles($Sources,[string]$Dest,[string]$Windows,[string]$Backup) {
    $ErrorActionPreference='Stop'
    $done = New-Object System.Collections.ArrayList
    $todo = New-Object System.Collections.ArrayList
    $temp = $null
    $id = [guid]::NewGuid().ToString('N')
    foreach($key in $Sources.Files.Keys){
        $entry = $Sources.Files[$key]
        $dst = if($key.StartsWith('ProgramFiles\')){Join-Path $Dest $key.Substring(13)}else{Join-Path $Windows $key}
        $exists = [IO.File]::Exists($dst)
        $old = if($exists){ Get-RepairHash $dst }else{''}
        if($old -eq $entry.Hash){continue}
        $bk = Join-Path $Backup $key
        if($exists){
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($bk))
            [IO.File]::Copy($dst,$bk)
            if((Get-RepairHash $bk) -ne $old){throw "备份校验失败 $key"}
        }
        [void]$todo.Add([pscustomobject]@{Dst=$dst;Entry=$entry;Old=$old;Backup=$bk;Key=$key})
    }
    try {
        foreach($item in $todo){
            $dst = $item.Dst
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
            $temp = $dst+'.'+$id+'.new'
            [IO.File]::Copy($item.Entry.Source,$temp)
            if((Get-RepairHash $temp) -ne $item.Entry.Hash){throw "源文件校验失败 $dst"}
            if($item.Old){
                if((Get-RepairHash $dst) -ne $item.Old){throw "文件正在变化 $dst"}
                [IO.File]::Replace($temp,$dst,($temp+'.old'))
            } else { [IO.File]::Move($temp,$dst) }
            [void]$done.Add($item)
            if($item.Old){[IO.File]::Delete($temp+'.old')}
            if((Get-RepairHash $dst) -ne $item.Entry.Hash){throw "写入校验失败 $dst"}
            Log ('已恢复　'+$item.Key)
        }
        Assert-SogouImeFiles $Windows
    } catch {
        $reason=$_.Exception.Message
        $failed=@()
        foreach($item in $done){
            try {
                if($item.Old) {
                    $restore = $item.Dst+'.'+$id+'.restore'
                    [IO.File]::Copy($item.Backup,$restore)
                    [IO.File]::Replace($restore,$item.Dst,($restore+'.old'))
                    [IO.File]::Delete($restore+'.old')
                    if ((Get-RepairHash $item.Dst) -ne $item.Old) {throw '回读不一致'}
                } elseif ((Get-RepairHash $item.Dst) -eq $item.Entry.Hash) { [IO.File]::Delete($item.Dst) }
            } catch { $failed += $item.Dst }
        }
        if($failed.Count){throw "文件修复中断，需手动还原 $failed。备份位于 $Backup。$reason"}
        throw "文件修复已停止，已回退本次文件写入。请关闭输入法相关应用后重试。$reason"
    } finally {
        if($temp -and [IO.File]::Exists($temp)){[IO.File]::Delete($temp)}
    }
    Log ("核对 {0} 个文件，恢复 {1} 个。" -f $Sources.Files.Count,$done.Count)
    if($done.Count){Log ('备份目录　'+$Backup)}
}
function Repair-InputProfile([string]$Package,[string]$Dest) {
    $ErrorActionPreference='Stop'
    $tip = '0804:{E7EA138E-69F8-11D7-A6EA-00065B844310}{E7EA138F-69F8-11D7-A6EA-00065B844311}'
    $regCode=[IO.File]::ReadAllText((Join-Path $Package 'apply_reg.ps1'))
    $result=@(& ([scriptblock]::Create($regCode)) -InstallDir $Dest -InputOnly)
    $errors=@($result | Where-Object {$_ -like 'FAIL *'})
    if($errors.Count){throw ('注册失败 '+$errors[0])}
    $verDir=Join-Path $Dest '11.0.0.4909'
    $helper=Start-Process -FilePath (Join-Path $verDir 'Install64.exe') -WorkingDirectory $verDir -ArgumentList '-i' -WindowStyle Hidden -PassThru
    if(!$helper.WaitForExit(30000)){throw '官方注册助手超时，请关闭相关程序后重试。'}
    if($helper.ExitCode -ne 0){ Log ('官方注册助手返回 '+$helper.ExitCode+'，继续核对系统语言列表。') }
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
function Invoke-SogouRepair([string]$Package,[string]$Dest,[string]$CompanionDir) {
    $ErrorActionPreference='Stop'
    if(!(Test-Path -LiteralPath (Join-Path $Dest '11.0.0.4909') -PathType Container)){throw '所选位置没有 11.0.0.4909。请先选择原安装目录或点击开始安装。'}
    $current=Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\SogouInput' -ErrorAction SilentlyContinue
    if($current.Version -and $current.Version -ne '11.0.0.4909'){throw '本机登记了其他版本。为避免混装，请使用对应版本的安装包。'}
    if($current.'(default)' -and $current.'(default)'.TrimEnd('\') -ne $Dest.TrimEnd('\')){throw '请将安装目录改为当前搜狗所在位置后重试。'}
    $id=[guid]::NewGuid().ToString('N')
    $scratch=Join-Path $env:TEMP ('SG11Repair_'+$id)
    $backup=Join-Path $env:ProgramData ('SGAIInstall\Repair\'+$id)
    try{
        $plan=Get-RepairSources $Package $CompanionDir $scratch
        Restore-RepairFiles $plan $Dest $env:SystemRoot $backup
        Repair-InputProfile $Package $Dest
    }finally{
        if([IO.Directory]::Exists($scratch) -and [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($scratch)) -eq [IO.Path]::GetFullPath($env:TEMP).TrimEnd('\') -and [IO.Path]::GetFileName($scratch) -eq ('SG11Repair_'+$id)){
            Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}