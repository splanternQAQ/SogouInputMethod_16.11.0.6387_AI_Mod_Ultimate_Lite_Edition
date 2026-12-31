#Requires -Version 5.1
# No elevation, installer, real registry, network configuration or Windows files required.
$ErrorActionPreference='Stop'
$src=Join-Path (Split-Path $PSScriptRoot -Parent) '源码与构建脚本'
foreach($file in 'ime_support.ps1','install_safety.ps1'){
    . ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $src "shared\$file"))))
}
function Check($ok,[string]$label){
    if(!$ok){throw "FAILED $label"}
    Write-Output "PASS $label"
}
function Expect-Error([scriptblock]$Body,[string]$Pattern){
    try{& $Body | Out-Null}catch{
        if($_.Exception.Message -notmatch $Pattern){throw}
        return
    }
    throw "Expected error /$Pattern/"
}
function Get-SgStateRoot { Join-Path $scratch 'state' }
function Start-Process {throw 'Unexpected real process'}
function Stop-Process {throw 'Unexpected process change'}
function Get-SgComServer([string]$View) {return $com[$View]}
function Get-SgRelative($Base,$File){return $File.Substring($Base.Length+1)}
function Set-ContentText($file,$value){[IO.File]::WriteAllText($file,$value)}
function Read-ContentText($file){return [IO.File]::ReadAllText($file)}
function Test-QueueCheck {
    function Get-Item {
        $fake=[pscustomobject]@{}
        $fake | Add-Member ScriptMethod GetValue {param($k) if($k -eq $queueKey){return $pending}}
        $fake | Add-Member ScriptMethod Dispose {}
        return $fake
    }
    foreach($queueKey in 'PendingFileRenameOperations','PendingFileRenameOperations2'){
        $pending=@('\??\C:\other.dat','')
        Assert-SgQueueClear
        foreach($path in '\??\C:\Windows\SysWOW64\SogouTSF.ime','!\??\C:\Windows\System32\IME\SogouPY\SogouWin10Setup.exe','C:\ProgramData\SGAIInstall\Pending\file'){
            $pending=@('',$path)
            Expect-Error {Assert-SgQueueClear} '重启任务'
        }
    }
}
Test-QueueCheck
function Assert-SgQueueClear {}
Check $true 'both pending queues, unrelated entries ignored'
$tmpRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$scratch=Join-Path $tmpRoot ('sg-r4-test-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($scratch)
try {
    $ver='16.11.0.6387'
    $target=Join-Path $scratch 'SogouInput'
    $pairs=@(foreach($i in 1..3){
        $from=Join-Path $scratch "$i.source"
        $to=Join-Path $scratch "$i.dest"
        Set-ContentText $from "new$i"
        Set-ContentText $to "old$i"
        [pscustomobject]@{Src=$from;Dst=$to}
    })
    Expect-Error {New-SgTransaction "$scratch\..\SogouInput" $ver} '路径'
    Expect-Error {New-SgTransaction "$scratch\else" $ver} '专用目录'
    $tx=New-SgTransaction $target $ver
    Expect-Error {New-SgTransaction $target $ver} '未完成'
    Expect-Error {New-SgFilePlan $tx @($pairs[0],$pairs[0])} '重复'
    $first=$tx.Folder
    $lock=[IO.File]::Open($pairs[2].Dst,'Open','Read','None')
    try{
        Expect-Error {New-SgFilePlan $tx $pairs} '.+'
        Check (($tx.Count -eq 0) -and (Read-ContentText $pairs[0].Dst) -eq 'old1' -and (Read-ContentText $pairs[1].Dst) -eq 'old2') 'third file unreadable before first write'
    }finally{$lock.Dispose()}
    Undo-SgTransaction $tx
    $tx=New-SgTransaction $target '11.0.0.4909'
    Check ($first -ne $tx.Folder) 'isolated backups across versions'
    $plan=@(New-SgFilePlan $tx $pairs)
    $lock=[IO.File]::Open($pairs[2].Dst,'Open','Read','Read')
    try {
        Expect-Error {Install-SgFiles $tx $plan} '.+'
        Check (($tx.Count -eq 3) -and (Read-ContentText $pairs[0].Dst) -eq 'new1' -and (Read-ContentText $pairs[1].Dst) -eq 'new2') 'third replacement locked after two successful writes'
    } finally {$lock.Dispose()}
    Undo-SgTransaction $tx
    Check ((Read-ContentText $pairs[0].Dst) -eq 'old1' -and (Read-ContentText $pairs[1].Dst) -eq 'old2' -and (Read-ContentText $pairs[2].Dst) -eq 'old3') 'original files restored'
    $tx=New-SgTransaction $target $ver
    $extra=[pscustomobject]@{Src=$pairs[0].Src;Dst=(Join-Path $target 'new.file')}
    $plan=@(New-SgFilePlan $tx ($pairs+@($extra)))
    Install-SgFiles $tx $plan
    Assert-SgFiles ($pairs+@($extra))
    Save-SgFileRecord $target $ver @($extra) @() -Transaction $tx
    $manifest=Join-Path $target 'SGAI-files.json'
    Check ([IO.File]::Exists($manifest)) 'maintenance file written'
    Set-ContentText $pairs[1].Dst 'user data'
    Expect-Error {Resume-SgRollback} '保留现场'
    Check ((Read-ContentText $pairs[1].Dst) -eq 'user data' -and [IO.File]::Exists($tx.Active) -and ![IO.File]::Exists($extra.Dst) -and ![IO.File]::Exists($manifest)) 'restart recovery preserves conflicts and undoes other writes'
    Set-ContentText $pairs[1].Dst 'new2'
    Resume-SgRollback
    Resume-SgRollback
    Check ((Read-ContentText $pairs[1].Dst) -eq 'old2' -and ![IO.File]::Exists($tx.Active)) 'retry then idempotent recovery'
    $tx=New-SgTransaction $target $ver
    $twice=@(New-SgFilePlan $tx @($pairs[0],$pairs[1]))
    Install-SgFiles $tx $twice
    $again=[pscustomobject]@{Src=$pairs[2].Src;Dst=$pairs[0].Dst}
    Install-SgFiles $tx @(New-SgFilePlan $tx @($again))
    Undo-SgTransaction $tx
    Check ((Read-ContentText $pairs[0].Dst) -eq 'old1') 'reverse order when the same file was changed twice'
    $tx=New-SgTransaction $target $ver
    $plan=@(New-SgFilePlan $tx @($pairs[0]))
    Install-SgFiles $tx $plan
    Complete-SgTransaction $tx
    Undo-SgTransaction $tx
    Check ((Read-ContentText $pairs[0].Dst) -eq 'new1' -and [IO.File]::Exists((Join-Path $tx.Folder 'committed.json'))) 'committed transaction stays committed'
    $com=@{Registry64="$env:SystemRoot\System32\SogouTSF.ime";Registry32="$env:SystemRoot\SysWOW64\SogouTSF.ime"}
    foreach($view in 'Registry32','Registry64'){
        $correct=$com[$view]
        $com[$view]=$null
        Expect-Error {Assert-SgRegistration} $view
        $com[$view]='C:\foreign.ime'
        Expect-Error {Assert-SgRegistration} $view
        $com[$view]=$correct
    }
    Assert-SgRegistration
    Check $true 'actual x86 and x64 registration targets, absent or wrong paths rejected'
    $fakeReg=Join-Path $scratch 'apply_reg.ps1'
    foreach($message in 'keys=1 vals=0 fail=1','keys=0 vals=0 fail=0','FAIL registration',''){
        Set-ContentText $fakeReg ("param("+ '$InstallDir,$InputOnly,$Transaction' +") '$message'")
        Expect-Error {Invoke-SgRegistration $null $scratch $target} '注册表未通过'
    }
    Check $true 'partial or missing registry result is fatal'
    $script:SgScriptHashes=@{'apply_reg.ps1'=(Get-SgDigest $fakeReg)}
    [void](Read-SgPackageScript $scratch 'apply_reg.ps1')
    Set-ContentText $fakeReg 'changed'
    Expect-Error {Read-SgPackageScript $scratch 'apply_reg.ps1'} '校验失败'
    $script:SgScriptHashes=$null
    Check $true 'pinned script validated on the exact bytes to be read'

    $tx=New-SgTransaction $target $ver
    $existing=Join-Path $target 'existing.placeholder'
    $new=Join-Path $target 'new.placeholder'
    Set-ContentText $existing ''
    New-SgPlaceholder $tx $existing
    New-SgPlaceholder $tx $new
    Check ((Get-Item -LiteralPath $existing -Force).IsReadOnly -and (Get-Item -LiteralPath $new -Force).IsReadOnly) 'empty placeholders protected'
    Undo-SgTransaction $tx
    Check (!(Get-Item -LiteralPath $existing -Force).IsReadOnly -and ![IO.File]::Exists($new)) 'existing placeholder attributes restored, new placeholder removed'

    # Mock registry values only. The path is deliberately not a valid Windows registry path.
    function Test-RegistryRecord {
        $fake=[pscustomobject]@{Type='String';Value='previous'}
        $flags=@{Drop=$false;Value=$fake}
        function Read-SgValue($Path,$Name){return $flags.Value}
        function Set-ItemProperty($LiteralPath,$Name,$Type,$Value,$ErrorAction){
            if(!$flags.Drop){$flags.Value=[pscustomobject]@{Type=$Type;Value=$Value}}
        }
        $tx=New-SgTransaction $target $ver
        Set-SgValue $tx 'TestRegistry:\input' '(default)' String 'installed'
        Check ($flags.Value.Value -eq 'installed') 'registry value write and readback'
        Undo-SgTransaction $tx
        Check ($flags.Value.Value -eq 'previous') 'previous registry value restored'
        $tx=New-SgTransaction $target $ver
        $flags.Drop=$true
        Expect-Error {Set-SgValue $tx 'TestRegistry:\input' '(default)' String 'ignored'} '回读'
        Undo-SgTransaction $tx
        Check ($flags.Value.Value -eq 'previous') 'failed registry write detected even if provider reports success'
    }
    Test-RegistryRecord

    function Test-NetworkRecord {
        $hostsFile=Join-Path $scratch 'test-hosts'
        Set-ContentText $hostsFile '127.0.0.1 localhost'
        $flags=@{Rules=@{};Allow=$false;Starts=0}
        $oldName='SGAI-v2-'+[guid]::NewGuid().ToString('N')
        $flags.Rules[$oldName]=[pscustomobject]@{Name=$oldName;Group='SGAI.Managed.Network.v2'}
        $program=Join-Path $scratch 'Install64.exe'
        function Get-SogouNetworkPlan($Target,$Version,$Online){
            $rules=@{}
            foreach($d in 'Inbound','Outbound'){$rules["$d|$program"]=[pscustomobject]@{Path=$program;Direction=$d}}
            [pscustomobject]@{Rules=$rules;Hosts=$hostsFile;Policy=(Get-SogouPolicy $Version $Online)}
        }
        function Get-SogouManagedNetworkRules($Plan,$Store) {
            foreach($r in $flags.Rules.Values){[pscustomobject]@{Rule=$r;Path=$program;Legacy=$false}}
        }
        function Get-NetFirewallProfile($PolicyStore,$ErrorAction) {
            foreach($profile in 'Domain','Public','Private'){
                [pscustomobject]@{Name=$profile;Enabled=$flags.Allow;AllowLocalFirewallRules=$true}
            }
        }
        function New-NetFirewallRule($PolicyStore,$Name,$DisplayName,$Group,$Direction,$Action,$Program,$Profile,$Enabled,$ErrorAction){
            $r=[pscustomobject]@{Name=$Name;DisplayName=$DisplayName;Group=$Group;Direction=$Direction;Action=$Action
                Profile=$Profile;Enabled=$Enabled;PrimaryStatus='OK';EnforcementStatus='Full'}
            $flags.Rules[$Name]=$r
            return $r
        }
        function Clear-DnsClientCache {}
        function Get-NetFirewallRule($Name,$PolicyStore,$ErrorAction,$ErrorVariable){return $flags.Rules[$Name]}
        function Remove-NetFirewallRule {process{$flags.Rules.Remove($_.Name)}}
        function Invoke-SgHelper {$flags.Starts++}
        $tx=New-SgTransaction $target $ver
        Expect-Error {Start-SgInstallPolicy $tx $target $ver $false} '联网策略未生效.*Domain 未启用'
        Expect-Error {Invoke-SgInstallHelpers $tx $null $false} '联网策略未生效'
        Check ($flags.Starts -eq 0 -and $flags.Rules.Count -eq 3) 'no registration helper when a firewall profile is disabled'
        Undo-SgTransaction $tx
        Check ($flags.Rules.Count -eq 1 -and $flags.Rules[$oldName] -and (Read-ContentText $hostsFile) -eq '127.0.0.1 localhost') 'rollback preserves old rules and restores hosts bytes'
        $tx=New-SgTransaction $target $ver
        $flags.Prompts=0
        $tx.NetworkConsent={$flags.Prompts++;return $false}
        Expect-Error {Start-SgInstallPolicy $tx $target $ver $false} '联网策略未生效'
        Undo-SgTransaction $tx
        Check ($flags.Prompts -eq 1 -and !$flags.Starts -and $flags.Rules.Count -eq 1) 'decline restores previous policy'
        $tx=New-SgTransaction $target $ver
        $tx.NetworkConsent={$flags.Prompts++;return $true}
        [void](Start-SgInstallPolicy $tx $target $ver $false)
        Invoke-SgInstallHelpers $tx ([pscustomobject]@{System=@();Items=@()}) $false
        Assert-SgNetwork $target $ver $false $tx
        Check ($flags.Starts -eq 4 -and $flags.Prompts -eq 2 -and $tx.NetworkWarning) 'opt-in continues once and reports unverified policy'
        Undo-SgTransaction $tx
        $flags.Starts=0
        Check ((Get-SgNetworkNotice) -match 'Domain') 'preflight reports disabled profile'
        $tx=New-SgTransaction $target $ver
        $tx.NetworkConsent={return $true}
        $tx.JournalFailed=$true
        Expect-Error {Confirm-SgNetworkGap $tx 'journal failure'} '联网策略未生效'
        Check (!$tx.NetworkWarning) 'journal failure cannot use relaxed path'
        Undo-SgTransaction $tx
        $flags.Allow=$true
        $tx=New-SgTransaction $target $ver
        [void](Start-SgInstallPolicy $tx $target $ver $false)
        Invoke-SgInstallHelpers $tx ([pscustomobject]@{System=@();Items=@()}) $false
        Check ($flags.Starts -eq 4 -and $flags.Rules.Count -eq 3) 'helpers run after verified policy and both COM views'
        Complete-SgTransaction $tx
        Check ($flags.Rules.Count -eq 2 -and !$flags.Rules[$oldName] -and (Test-SogouNetworkPolicy $target $ver $false)) 'old rules retired on commit'
        $keepNames=@($flags.Rules.Keys)
        function Set-SogouHosts {throw 'hosts 写入后校验失败，模拟其他工具改写。'}
        $tx=New-SgTransaction $target $ver
        $tx.NetworkConsent={return $true}
        $msg=Start-SgInstallPolicy $tx $target $ver $false
        Check ($msg -match 'hosts 写入后校验失败' -and $tx.NetworkWarning) 'hosts conflict warns and permits explicit consent'
        Complete-SgTransaction $tx
        Check ($flags.Rules.Count -eq 2 -and $flags.Rules[$keepNames[0]] -and $flags.Rules[$keepNames[1]]) 'hosts failure keeps existing firewall rules'
    }
    Test-NetworkRecord

    foreach($v in '11','16'){
        $path=Join-Path $src "pkg_stage_$v\uninstall.ps1"
        $ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$null)
        # Only load pure functions. Never run the uninstall entry point.
        foreach($fn in $ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and
                $node.Name -in 'Get-SgLocalPath','Remove-SgRecordedFiles','Get-SgSystemHashes','Remove-SgSystemFiles'},$true)){
            . ([scriptblock]::Create($fn.Extent.Text))
        }
        $hashes=Get-SgSystemHashes
        $system=@(Get-SgSystemFiles (Join-Path $scratch 'pkg') $scratch)
        Check ($hashes.Count -eq 8 -and $system.Count -eq 8 -and !($system|Where-Object{!$hashes.ContainsKey($_.Dst.Substring($scratch.Length+1))})) "$v eight pinned system files"
        $fake=Join-Path $scratch 'SysWOW64\SogouTSF.ime'
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($fake))
        Set-ContentText $fake 'foreign'
        Remove-SgSystemFiles $scratch 3>$null
        Expect-Error {Remove-SgRecordedFiles $target $ver -CheckOnly} '没有找到文件清单'
        Check ((Read-ContentText $fake) -eq 'foreign') "$v uninstall keeps foreign content and rejects missing manifest"
    }
} finally {
    if([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($scratch)) -eq $tmpRoot -and
        [IO.Path]::GetFileName($scratch) -match '^sg-r4-test-[a-f0-9]{32}$'){
        Remove-Item -LiteralPath $scratch -Recurse -Force
    }
}
