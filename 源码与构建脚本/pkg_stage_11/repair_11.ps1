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
    $hash=Get-SgDigest (Assert-SgLocalFile $File)
    if(!$hash){throw "缺少修复源 $File"}
    return $hash
}
function Get-RepairSources([string]$Package) {
    $ErrorActionPreference='Stop'
    Assert-SogouImeFiles $Package
    $map = Get-RepairPairs
    $files = [ordered]@{}
    foreach ($key in $map.Keys) {
        $path = Join-Path $Package $key
        $files[$key] = [pscustomobject]@{ Source=$path; Hash=(Get-RepairHash $path) }
    }
    $origin = '内置 11.0 文件'
    $files['SysWOW64\IME\SogouPY\SogouImeBroker.exe']=$files['System32\IME\SogouPY\SogouImeBroker.exe']
    $setup='SysWOW64\IME\SogouPY\SogouWin10Setup.exe'
    $path=Join-Path $Package $setup
    $files[$setup]=[pscustomobject]@{Source=$path;Hash=(Get-RepairHash $path)}
    Log ('修复来源　'+$origin)
    return [pscustomobject]@{ Origin=$origin; Files=$files }
}
function Invoke-SogouRepair([string]$Package,[string]$Dest,[scriptblock]$NetworkConsent=$null) {
    $ErrorActionPreference='Stop'
    if(!(Test-Path -LiteralPath (Join-Path $Dest '11.0.0.4909') -PathType Container)){throw '所选位置没有 11.0.0.4909。请先选择原安装目录或点击开始安装。'}
    $current=Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\SogouInput' -ErrorAction SilentlyContinue
    if($current.Version -and $current.Version -ne '11.0.0.4909'){throw '本机登记了其他版本。为避免混装，请使用对应版本的安装包。'}
    if($current.'(default)' -and $current.'(default)'.TrimEnd('\') -ne $Dest.TrimEnd('\')){throw '请将安装目录改为当前搜狗所在位置后重试。'}
    Invoke-SgRepairPlan $Package $Dest '11.0.0.4909' (Get-RepairSources $Package) -NetworkConsent $NetworkConsent
}
