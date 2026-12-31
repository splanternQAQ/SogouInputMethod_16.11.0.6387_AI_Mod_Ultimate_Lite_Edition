# 16.11.0.6387 x64 专用。仅解出固定白名单，绝不运行旁边的安装器。
function Get-RepairPairs {
    $pairs = [ordered]@{
        'System32\SogouTSF.ime' = '$PLUGINSDIR\SogouTSF64.ime'
        'SysWOW64\SogouTSF.ime' = '$PLUGINSDIR\SogouTSF.ime'
        'ProgramFiles\SogouExe\SogouExe.exe' = 'SogouExe\SogouExe.exe'
        'System32\IME\SogouPY\SogouImeBroker.exe' = '$SYSDIR\IME\SogouPY\SogouImeBroker.exe'
        'System32\IME\SogouPY\SogouWin10Setup.exe' = '$SYSDIR\IME\SogouPY\SogouWin10Setup.exe'
    }
    foreach ($n in 'SGTool.exe','UIPlugin.dll','Resource.dll','ImeFunc.dll','Skin.dat','SkinDark.dat','TrendySkin.dat','TrendySkinDark.dat','SogouTSF.dll','Install64.exe','SearchCand.dll','SearchCand64.dll','HWSignature.dll','ZipLib.dll','ZipLib64.dll','sgim_sys.bin','sgim_py.bin','sgim_gd_em_ext.bin','sgim_em.bin','sgim_gd_em.bin','sgim_url.bin','Config.cupf','Default.cupf','SoftKeyBoard.cupf','ImageMagik.dll','FlashSkinPreview.ini','FlashPreview\userskinthumb.svg','FlashPreview\仲夏梦之夜.gif','FlashPreview\咱们裸熊.png','FlashPreview\机械键盘.png','FlashPreview\潮流默认皮肤图.png','FlashPreview\潮流默认皮肤图big.svg','FlashPreview\潮流默认皮肤图big_dark.svg','FlashPreview\简约.png','FlashPreview\经典默认皮肤图big.svg','FlashPreview\经典默认皮肤图big_dark.svg','FlashPreview\绿叶.png','FlashPreview\航海.png','FlashPreview\默认图片外框.png','SkinPreview\@downloading.png') {
        $pairs['ProgramFiles\16.11.0.6387\'+$n] = '16.11.0.6387\'+$n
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
    $origin = '内置 16.11 文件'
    $files['SysWOW64\IME\SogouPY\SogouImeBroker.exe']=$files['System32\IME\SogouPY\SogouImeBroker.exe']
    $setup='SysWOW64\IME\SogouPY\SogouWin10Setup.exe'
    $path=Join-Path $Package $setup
    $files[$setup]=[pscustomobject]@{Source=$path;Hash=(Get-RepairHash $path)}
    # Official archives contain the CEF menu. Use only the two pinned native menu files here.
    $menuHashes=@{System32='54C105315E8E64553B7910D0B39267FC009D78D61621B9037A2BFAC5C0FF8534';SysWOW64='9C129D070FED4F9660CFEA25400DEB503B9F0588B7540D768AD576BB6781A8AD'}
    foreach($arch in $menuHashes.Keys){
        $item="$arch\SogouPY.ime"
        $src=Join-Path $Package $item
        if((Get-RepairHash $src) -ne $menuHashes[$arch]){throw "原生菜单校验失败 $item"}
        $files[$item]=[pscustomobject]@{Source=$src;Hash=$menuHashes[$arch]}
    }
    Log '两种位数的 SogouPY.ime 使用内置原生菜单版。'
    $thumb='ProgramFiles\16.11.0.6387\FlashPreview\默认皮肤图.png'
    $extra=Join-Path $Package $thumb
    $files[$thumb]=[pscustomobject]@{Source=$extra;Hash=(Get-RepairHash $extra)}
    Log ('修复来源　'+$origin)
    return [pscustomobject]@{ Origin=$origin; Files=$files }
}
function Invoke-SogouRepair([string]$Package,[string]$Dest,[scriptblock]$NetworkConsent=$null) {
    $ErrorActionPreference='Stop'
    if(!(Test-Path -LiteralPath (Join-Path $Dest '16.11.0.6387') -PathType Container)){throw '所选位置没有 16.11.0.6387。请先选择原安装目录或点击开始安装。'}
    $current=Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\SogouInput' -ErrorAction SilentlyContinue
    if($current.Version -and $current.Version -ne '16.11.0.6387'){throw '本机登记了其他版本。为避免混装，请使用对应版本的安装包。'}
    if($current.'(default)' -and $current.'(default)'.TrimEnd('\') -ne $Dest.TrimEnd('\')){throw '请将安装目录改为当前搜狗所在位置后重试。'}
    Invoke-SgRepairPlan $Package $Dest '16.11.0.6387' (Get-RepairSources $Package) -NetworkConsent $NetworkConsent
}
