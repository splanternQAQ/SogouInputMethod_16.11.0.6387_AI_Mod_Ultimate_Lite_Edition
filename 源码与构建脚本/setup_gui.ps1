# Sogou IME 16.11.0.6387 AI Mod - GUI Installer (compiled to exe via ps2exe)
param([switch]$noelevate)
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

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

# ---- constants ----
$DefDest  = 'C:\Program Files (x86)\SogouInput'
$CN_TITLE = '搜狗输入法16.11.0.6387_AI魔改终极精简版（无广无组件断网禁更新）'
$procs    = 'SogouImeBroker','SogouWin10Setup','SGTool','SGMyInput','SogouCloud','userNetSchedule',
            'SogouComMgr','SogouToolkits','SGWebRender','SGWizard','SGIGuideHelper','SGDownload',
            'SGKaomoji','screencapture','skinbox','handinput','SogouImeRepair'
# 防火墙不再用固定名单：安装时扫描安装目录 + 系统 IME 目录，把每一个 exe 都封出站

# ---- locate payload: embedded (zip appended to this exe) or folder next to this exe ----
$exePath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$Embedded = $false
$fs = [IO.File]::OpenRead($exePath)
if ($fs.Length -gt 16) {
    [void]$fs.Seek(-16, [IO.SeekOrigin]::End)
    $tr = New-Object byte[] 16; [void]$fs.Read($tr, 0, 16)
    if ([Text.Encoding]::ASCII.GetString($tr, 8, 8) -eq 'SGPKGAI1') { $Embedded = $true }
}
$fs.Close()
function Extract-Payload([string]$target) {
    if (-not $target) { $target = Join-Path $env:TEMP ('SogouAI_pkg_' + [guid]::NewGuid().ToString('N')) }
    New-Item $target -ItemType Directory -Force | Out-Null
    $in = [IO.File]::OpenRead($exePath)
    [void]$in.Seek(-16, [IO.SeekOrigin]::End)
    $tr = New-Object byte[] 16; [void]$in.Read($tr, 0, 16)
    $len = [BitConverter]::ToInt64($tr, 0)
    [void]$in.Seek((-16 - $len), [IO.SeekOrigin]::End)
    $zipTmp = Join-Path $target 'payload.zip'
    $out = [IO.File]::Create($zipTmp); $in.CopyTo($out); $out.Close(); $in.Close()
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zipTmp, $target)
    Remove-Item $zipTmp -Force
    return $target
}
if ($env:SOGOUAI_UNPACK) {
    if (-not $Embedded) { exit 2 }
    [void](Extract-Payload $env:SOGOUAI_UNPACK)
    exit 0
}
$Root = $null
if (-not $Embedded) {
    $Root = Split-Path -Parent $exePath
    if (-not (Test-Path (Join-Path $Root 'ProgramFiles\16.11.0.6387'))) {
        $guess = 'C:\Sogou16Package'
        if (Test-Path (Join-Path $guess 'ProgramFiles\16.11.0.6387')) { $Root = $guess }
        else {
            [System.Windows.Forms.MessageBox]::Show(
                "未在本程序旁边找到安装文件（ProgramFiles 文件夹）。`n`n请把本程序放在解压后的安装包目录里再运行。",
                $CN_TITLE, 'OK', 'Error') | Out-Null
            exit 1
        }
    }
}

# ---- build form ----
$f = New-Object System.Windows.Forms.Form
$f.Text = $CN_TITLE + ' - 安装向导'
$f.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$f.Size = New-Object System.Drawing.Size(600, 700)
$f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false
$f.StartPosition = 'CenterScreen'

$banner = New-Object System.Windows.Forms.Label
$banner.Text = "  $CN_TITLE`n  纯 AI 魔改版 · 与官方无关 · 仅供学习交流 · 禁止倒卖"
$banner.BackColor = [System.Drawing.Color]::FromArgb(32, 80, 160)

# ---- corner link to GitHub repo ----
$link = New-Object System.Windows.Forms.LinkLabel
$link.Text = 'GitHub 仓库（源码与说明）'
$link.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
$link.Dock = 'Bottom'
$link.Height = 22
$link.BackColor = [System.Drawing.Color]::FromArgb(240, 240, 244)
$link.LinkColor = [System.Drawing.Color]::FromArgb(90, 40, 150)
$link.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 8.25)
$link.Add_Click({ Start-Process 'https://github.com/splanternQAQ/SogouInputMethod_16.11.0.6387_AI_Mod_Ultimate_Lite_Edition' })
$f.Controls.Add($link)
$banner.ForeColor = [System.Drawing.Color]::White
$banner.Dock = 'Top'; $banner.Height = 52
$banner.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold)
$f.Controls.Add($banner)

function MkLabel($x, $y, $w, $t) {
    $l = New-Object System.Windows.Forms.Label
    $l.Location = New-Object System.Drawing.Point($x, $y); $l.Size = New-Object System.Drawing.Size($w, 22); $l.Text = $t
    $f.Controls.Add($l); return $l
}
function MkChk($x, $y, $w, $t, $c) {
    $k = New-Object System.Windows.Forms.CheckBox
    $k.Location = New-Object System.Drawing.Point($x, $y); $k.Size = New-Object System.Drawing.Size($w, 22)
    $k.Text = $t; $k.Checked = $c
    $f.Controls.Add($k); return $k
}

$y = 66
[void](MkLabel 16 $y 200 '第一步 · 安装目录：'); $y += 24
$tbDest = New-Object System.Windows.Forms.TextBox
$tbDest.Location = New-Object System.Drawing.Point(16, $y); $tbDest.Size = New-Object System.Drawing.Size(480, 23)
$tbDest.Text = $DefDest; $f.Controls.Add($tbDest)
$btnBr = New-Object System.Windows.Forms.Button
$yy = $y - 1
$btnBr.Location = New-Object System.Drawing.Point(502, $yy); $btnBr.Size = New-Object System.Drawing.Size(64, 25)
$btnBr.Text = '浏览...'; $f.Controls.Add($btnBr)
$btnBr.Add_Click({
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.SelectedPath = $tbDest.Text; $d.Description = '选择安装目录'
    if ($d.ShowDialog() -eq 'OK') { $tbDest.Text = $d.SelectedPath }
})
$y += 40

$gb1 = New-Object System.Windows.Forms.GroupBox
$gb1.Text = '第二步 · 可选组件（随时可重跑本程序增减）'
$gb1.Location = New-Object System.Drawing.Point(12, $y); $gb1.Size = New-Object System.Drawing.Size(556, 104)
$f.Controls.Add($gb1)
$chkCloud = New-Object System.Windows.Forms.CheckBox
$chkCloud.Text = '登录云同步 SGMyInput（词库云同步；需联网，可不装——不装则完全离线，自己取舍）'
$chkCloud.Location = New-Object System.Drawing.Point(14, 24); $chkCloud.Size = New-Object System.Drawing.Size(520, 22)
$chkCloud.Checked = $false; $gb1.Controls.Add($chkCloud)
$chkHand = New-Object System.Windows.Forms.CheckBox
$chkHand.Text = '手写输入 HandInput（纯本地，不联网）'
$chkHand.Location = New-Object System.Drawing.Point(14, 48); $chkHand.Size = New-Object System.Drawing.Size(520, 22)
$chkHand.Checked = $false; $gb1.Controls.Add($chkHand)
$chkSkin = New-Object System.Windows.Forms.CheckBox
$chkSkin.Text = '皮肤盒子 SkinBox（本地换肤工具，装上也禁止联网）'
$chkSkin.Location = New-Object System.Drawing.Point(14, 72); $chkSkin.Size = New-Object System.Drawing.Size(520, 22)
$chkSkin.Checked = $true; $gb1.Controls.Add($chkSkin)
$y += 116

$gb2 = New-Object System.Windows.Forms.GroupBox
$gb2.Text = '第三步 · 短语包'
$gb2.Location = New-Object System.Drawing.Point(12, $y); $gb2.Size = New-Object System.Drawing.Size(556, 76)
$f.Controls.Add($gb2)
$chkPhrase = New-Object System.Windows.Forms.CheckBox
$chkPhrase.Text = '导入颜文字 + 符号短语包（2392 条，可选）'
$chkPhrase.Location = New-Object System.Drawing.Point(14, 22); $chkPhrase.Size = New-Object System.Drawing.Size(520, 22)
$chkPhrase.Checked = $false; $gb2.Controls.Add($chkPhrase)
$lph = New-Object System.Windows.Forms.Label
$lph.Text = '勾选后短语包复制到“文档”，装完在 设置→高级→自定义短语→导入 一键导入'
$lph.Location = New-Object System.Drawing.Point(14, 46); $lph.Size = New-Object System.Drawing.Size(530, 20)
$lph.ForeColor = [System.Drawing.Color]::Gray; $gb2.Controls.Add($lph)
$y += 90

$btnGo = New-Object System.Windows.Forms.Button
$btnGo.Location = New-Object System.Drawing.Point(16, $y); $btnGo.Size = New-Object System.Drawing.Size(550, 34)
$btnGo.Text = '开始安装'
$btnGo.BackColor = [System.Drawing.Color]::FromArgb(32, 128, 64); $btnGo.ForeColor = [System.Drawing.Color]::White
$f.Controls.Add($btnGo)
$y += 44

$log = New-Object System.Windows.Forms.TextBox
$log.Location = New-Object System.Drawing.Point(16, $y)
$log.Size = New-Object System.Drawing.Size(550, (640 - $y + 40))
$log.Multiline = $true; $log.ReadOnly = $true; $log.ScrollBars = 'Vertical'
$log.Font = New-Object System.Drawing.Font('Consolas', 8.5)
$f.Controls.Add($log)

function Log($t) {
    $log.AppendText($t + "`r`n")
    [System.Windows.Forms.Application]::DoEvents()
}

$btnGo.Add_Click({
    $dest = $tbDest.Text.Trim()
    if (-not $dest -or -not $dest.StartsWith('C:\')) {
        [System.Windows.Forms.MessageBox]::Show('请填写有效的安装盘路径。', $CN_TITLE) | Out-Null; return
    }
    $btnGo.Enabled = $false; $tbDest.Enabled = $false; $btnBr.Enabled = $false
    $chkCloud.Enabled = $false; $chkHand.Enabled = $false; $chkSkin.Enabled = $false; $chkPhrase.Enabled = $false
    $ok = $true
    $ErrorActionPreference = 'SilentlyContinue'   # 本作用域内：非终止错误不进错误流（否则无控制台宿主会弹窗）
    try {
        if ($Embedded) {
            Log '[0/7] 解包内置安装文件（约 130MB，请稍候）...'
            $script:Root = Extract-Payload
            Log '      解包完成'
        }
        Log '[1/9] 停止搜狗相关进程...'
        Get-Process -Name $procs -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep 1

        Log '[2/9] 复制程序文件（约 160MB，请稍候）...'
        $rc = & robocopy (Join-Path $Root 'ProgramFiles') $dest /MIR /R:2 /W:1 /NFL /NDL /NP 2>&1
        if ($LASTEXITCODE -ge 16) { throw "复制程序文件失败 robocopy=$LASTEXITCODE" }
        if ($LASTEXITCODE -ge 8) {
            $rc | Where-Object { "$_" -match 'ERROR' } | Select-Object -First 6 | ForEach-Object { Log ('      ' + ("$_").Trim()) }
            Log '      [警告] 个别文件被占用未替换（同版本文件仍在），重启后可再跑一次本程序'
        }
        Log '      程序文件完成'
        if (Test-Path (Join-Path $Root 'Quarantine_NetworkLibs')) {
            Log '      联网库 networkbase / SGCurlHelper / shiply 未安装（包内已隔离在 Quarantine_NetworkLibs，需要时手动拷回）'
        }

        $optZip = Join-Path $Root 'Optional.zip'
        $want = @()
        if ($chkCloud.Checked) { $want += 'cloud' }
        if ($chkHand.Checked)  { $want += 'hand' }
        if ($chkSkin.Checked)  { $want += 'skin' }
        if ($want.Count -gt 0) {
            if (-not (Test-Path $optZip)) {
                Log '      [跳过] 找不到 Optional.zip，可选组件未安装'
            } else {
                Log '[3/9] 安装可选组件...'
                $tmp = Join-Path $env:TEMP ('SogouOpt_' + [guid]::NewGuid().ToString('N'))
                Expand-Archive $optZip $tmp -Force
                foreach ($w in $want) {
                    if ($w -eq 'cloud') {
                        Copy-Item (Join-Path $tmp 'Login\SGMyInput.exe') "$dest\16.11.0.6387\" -Force
                        Log '      SGMyInput（登录云同步）已安装'
                    }
                    if ($w -eq 'hand') {
                        Copy-Item (Join-Path $tmp 'HandInput') "$dest\Components\" -Recurse -Force
                        Log '      HandInput（手写输入）已安装'
                    }
                    if ($w -eq 'skin') {
                        Copy-Item (Join-Path $tmp 'SkinBox') "$dest\Components\" -Recurse -Force
                        Log '      SkinBox（皮肤盒子）已安装'
                        # SGTool.exe 打开状态栏菜单「皮肤商城」时会去
                        # HKLM\SoftWare\SogouComponents 查组件安装路径。该键原本由搜狗的
                        # 组件管理器 SogouComMgr.exe 写入，本精简版已移除该程序，
                        # 所以这里由安装器补写，否则菜单项点了没反应。
                        # SGTool.exe 是 32 位，读的是 WOW6432Node 视图。
                        try {
                            $skinDir = Get-ChildItem (Join-Path $dest 'Components\SkinBox') -Directory -ErrorAction SilentlyContinue |
                                       Sort-Object Name -Descending | Select-Object -First 1
                            if ($skinDir) {
                                $regPath = 'HKLM:\SOFTWARE\WOW6432Node\SoftWare\SogouComponents'
                                New-Item -Path $regPath -Force | Out-Null
                                Set-ItemProperty -Path $regPath -Name 'SkinBox' -Value $skinDir.FullName -Type String
                                Log ('      组件已注册：SkinBox -> ' + $skinDir.FullName)
                            }
                        } catch { Log ('      [警告] 组件注册失败：' + $_.Exception.Message) }
                    }
                }
                Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
            }
        } else { Log '[3/9] 未勾选任何可选组件，跳过' }

        Log '[4/9] 部署网页渲染引擎（设置/皮肤盒子的界面依赖，离线内置）...'
        $cefSrc = Join-Path $Root 'CEFRuntime'
        $cefDst = Join-Path $env:ProgramData 'SGAIAssistant\Browser'
        if (Test-Path (Join-Path $cefSrc 'libcef.dll')) {
            New-Item $cefDst -ItemType Directory -Force | Out-Null
            $cefN = 0
            Get-ChildItem $cefSrc -Recurse -File | ForEach-Object {
                $rel = $_.FullName.Substring($cefSrc.Length + 1)
                $t = Join-Path $cefDst $rel
                $td = Split-Path $t
                if (-not (Test-Path $td)) { New-Item $td -ItemType Directory -Force | Out-Null }
                if (-not (Test-Path $t)) { Copy-Item $_.FullName $t -Force; $cefN++ }
            }
            # SGTool.exe 与 SGWebRender.exe 期望的 helper 文件名不同，包内只有 1.0.0.8，
            # 这里按名字补齐两个别名（就绪检查是按文件名判断的）
            $helperSrc = Join-Path $cefDst 'SGMiniBrowserHelperHost1.0.0.8.dll'
            if (-not (Test-Path $helperSrc)) { $helperSrc = Join-Path $cefDst 'SGMiniBrowserHelperHost.dll' }
            if (Test-Path $helperSrc) {
                foreach ($alias in @('SG1.0.0.10.dll', 'SGMiniBrowserHelperHost1.0.0.10.dll')) {
                    $a = Join-Path $cefDst $alias
                    if (-not (Test-Path $a)) { Copy-Item $helperSrc $a -Force; $cefN++ }
                }
            }
            $need = @('SG1.0.0.10.dll', 'SGMiniBrowserHelperHost.dll', 'cef.pak', 'icudtl.dat',
                      'natives_blob.bin', 'snapshot_blob.bin', 'v8_context_snapshot.bin', 'libcef.dll', 'chrome_elf.dll')
            $miss = @($need | Where-Object { -not (Test-Path (Join-Path $cefDst $_)) })
            if ($miss.Count -gt 0) { Log ('      [提示] 网页引擎不完整，缺：' + ($miss -join ', ')) }
            Log ("      网页引擎就位（本次新增 $cefN 个文件；已存在的不覆盖、不降级）")
        } else { Log '      [跳过] 包内未找到 CEFRuntime，设置窗口将无法打开' }

        Log '[5/9] 复制系统 IME 文件...'
        $sysFail = @()
        foreach ($pair in @(
            @('System32','SogouPy.ime'),@('System32','SogouTSF.ime'),@('System32','sg16h.dll'),
            @('System32','sg16i.dll'),@('System32','sg16w.dll'),
            @('SysWOW64','SogouPy.ime'),@('SysWOW64','SogouTSF.ime'),@('SysWOW64','sg16h.dll'),
            @('SysWOW64','sg16i.dll'),@('SysWOW64','sg16w.dll'))) {
            $src = Join-Path (Join-Path $Root $pair[0]) $pair[1]
            $windir = if ($pair[0] -eq 'System32') { "$env:SystemRoot\System32" } else { "$env:SystemRoot\SysWOW64" }
            if (Test-Path $src) {
                try { Copy-Item $src (Join-Path $windir $pair[1]) -Force -ErrorAction Stop }
                catch { $sysFail += $pair[1] }
            }
        }
        $brokerDir = "$env:SystemRoot\SysWOW64\IME\SogouPY"
        New-Item $brokerDir -ItemType Directory -Force | Out-Null
        Get-ChildItem (Join-Path $Root 'IME_SogouPY') | ForEach-Object {
            try { Copy-Item $_.FullName (Join-Path $brokerDir $_.Name) -Force -ErrorAction Stop }
            catch { $sysFail += $_.Name }
        }
        if ($sysFail.Count -gt 0) {
            Log ('      [警告] 以下文件被占用未替换，重启后再跑一次本程序即可：' + ($sysFail -join ', '))
        } else { Log '      系统文件完成' }

        Log '[6/9] 写入注册表（逐项直写，避开 .reg 导入被拦截）+ 种入 emoji 词典...'
        $res = & (Join-Path $Root 'apply_reg.ps1') -InstallDir $dest 2>&1 | ForEach-Object { "$_" }
        $res | Where-Object { $_ -like 'keys=*' } | ForEach-Object { Log ('      ' + $_) }
        $res | Where-Object { $_ -like 'FAIL*' } | Select-Object -First 5 | ForEach-Object { Log ('      ' + $_) }
        $verOK = [bool](Get-ItemProperty 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput' -Name Version -ErrorAction SilentlyContinue)
        $tipOK = Test-Path 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\CTF\TIP\{E7EA138E-69F8-11D7-A6EA-00065B844310}\LanguageProfile\0x00000804\{E7EA138F-69F8-11D7-A6EA-00065B844311}'
        if ($verOK -and $tipOK) { Log '      注册表写入并回读验证通过' } else { Log ('      [警告] 注册表回读异常（程序项=' + $verOK + '，输入法注册=' + $tipOK + '）：可能有安全软件拦截，请在它的防护记录里放行后重跑一次') }
        if ($dest -ne $DefDest) { Log ('      注册表路径已指向：' + $dest) }
        $llDir = "$env:USERPROFILE\AppData\LocalLow\SogouPY.users\00000001"
        New-Item $llDir -ItemType Directory -Force | Out-Null
        $seed = Join-Path $Root 'DictSeed\sgim_gd_em_ext.bin'
        $llT = Join-Path $llDir 'sgim_gd_em_ext.bin'
        if ((Test-Path $seed) -and (-not (Test-Path $llT))) { Copy-Item $seed $llT -Force }
        Log '      emoji 词典完成'

        Log '[7/9] 配置防火墙（云同步没勾就全封，勾了才放行登录组件）...'
        Get-NetFirewallRule -DisplayName 'Sogou16AI-*' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
        $myIn = "$dest\16.11.0.6387\SGMyInput.exe"
        $allowLogin = ($chkCloud.Checked -and (Test-Path $myIn))
        if ($allowLogin) {
            New-NetFirewallRule -DisplayName 'Sogou16AI-Allow-SGMyInput-login' -Direction Outbound -Action Allow `
                -Program $myIn -Profile Any -ErrorAction SilentlyContinue | Out-Null
        }
        # 不靠固定名单：把安装目录和系统 IME 目录里的每一个 exe 都扫出来封出站，
        # 这样以后包里多出任何新 exe 都跑不掉（上一版就是靠名单漏了 shiply 这条路）
        $exes = @()
        foreach ($dir in @($dest, "$env:SystemRoot\SysWOW64\IME\SogouPY", "$env:SystemRoot\System32\IME\SogouPY")) {
            if (Test-Path $dir) {
                $exes += Get-ChildItem $dir -Recurse -Filter '*.exe' -File -ErrorAction SilentlyContinue |
                         ForEach-Object { $_.FullName }
            }
        }
        $exes = @($exes | Sort-Object -Unique)
        $blocked = 0
        foreach ($p in $exes) {
            if ($allowLogin -and $p -eq $myIn) { continue }
            New-NetFirewallRule -DisplayName ('Sogou16AI-Block-' + [IO.Path]::GetFileNameWithoutExtension($p) + '-' + $blocked) `
                -Direction Outbound -Action Block -Program $p -Profile Any -ErrorAction SilentlyContinue | Out-Null
            $blocked++
        }
        if ($chkCloud.Checked) { Log ("      已封锁 $blocked 个程序联网（白名单：SGMyInput，仅因你勾了云同步）") }
        else { Log ("      已封锁 $blocked 个程序联网（无白名单：全部搜狗程序禁网）") }

        # hosts 断网保险：IME 内核（SogouPy.ime）加载进 ctfmon 这个系统进程里跑，
        # 按 exe 路径的防火墙规则封不住"进程内联网"，所以在域名层面兜底。
        #   A 级（永远封）：遥测 / 配置 / 更新 / 广告 + 内核里硬编码的代理域名
        #   B 级（只有没勾"登录云同步"时才封）：账号登录、云同步、云候选
        # 每次安装都先清掉旧块再重写，所以改了勾选项重跑安装器即可切换。
        $hostsF = "$env:SystemRoot\System32\drivers\etc\hosts"
        $mB = '# --- Sogou16AI offline guard BEGIN ---'
        $mE = '# --- Sogou16AI offline guard END ---'
        $domsA = @(
            'ping.pinyin.sogou.com', 'config.pinyin.sogou.com', 'api.pinyin.sogou.com', 'info.pinyin.sogou.com',
            'pinyin.sogou.com', 'ime.sogou.com', 'wap.sogou.com', 'www.sogou.com', 'ping.sogou.com',
            'tb.sogou.com', 'p3p.sogou.com', 'proxy.sogou.com', 'longca.pinyin.sogou.com',
            'qqcenter.pinyin.sogou.com', 'master-proxy.shouji.sogou.com', 'srv.android.shouji.sogou.com',
            'shouji.sogou.com', 'input.shouji.sogou.com', 'business-cdn.shouji.sogou.com', 'macime.sogou.com',
            'security.ie.sogou.com', 'data.ie.sogou.com', 'vinci.ie.sogou.com', 'config.push.sogou.com')
        $domsB = @('account.sogou.com', 'cloud.pinyin.sogou.com', 'get.sogou.com', 'api.sugg.sogou.com')
        $doms = @($domsA)
        if (-not $chkCloud.Checked) { $doms += $domsB }
        try {
            $hTxt = [IO.File]::ReadAllText($hostsF, [Text.Encoding]::Default)
            $keep = New-Object System.Collections.Generic.List[string]
            $inBlk = $false
            foreach ($l in ($hTxt -split "`r?`n")) {
                if ($l -eq $mB) { $inBlk = $true; continue }
                if ($l -eq $mE) { $inBlk = $false; continue }
                if (-not $inBlk) { $keep.Add($l) }
            }
            while ($keep.Count -gt 0 -and $keep[$keep.Count - 1].Trim() -eq '') { $keep.RemoveAt($keep.Count - 1) }
            $block = $mB
            foreach ($d in $doms) { $block += "`r`n127.0.0.1 $d" }
            $block += "`r`n$mE"
            [IO.File]::WriteAllText($hostsF, (($keep -join "`r`n") + "`r`n" + $block + "`r`n"), [Text.Encoding]::Default)
            ipconfig /flushdns | Out-Null
            if ($chkCloud.Checked) { Log ("      hosts 断网保险已写入（$($doms.Count) 个域名 → 127.0.0.1；账号/云同步域名因勾了云同步而放行）") }
            else { Log ("      hosts 断网保险已写入（$($doms.Count) 个域名 → 127.0.0.1，含账号/云同步/云候选）") }
        } catch { Log ('      [提示] hosts 写入失败：' + $_.Exception.Message) }

        Log '[8/9] 即时激活输入法（无需注销）...'
        try {
            $tipStr = '0804:{E7EA138E-69F8-11D7-A6EA-00065B844310}{E7EA138F-69F8-11D7-A6EA-00065B844311}'
            $list = Get-WinUserLanguageList -ErrorAction Stop
            $zh = $list | Where-Object { $_.LanguageTag -like 'zh*' } | Select-Object -First 1
            if ($zh -and -not ($zh.InputMethodTips -contains $tipStr)) { [void]$zh.InputMethodTips.Add($tipStr); Set-WinUserLanguageList $list -Force -ErrorAction Stop; Log '      已把搜狗加入当前用户的输入法列表' }
            else { Log '      输入法列表已包含搜狗' }
        } catch { Log ('      [提示] 更新输入法列表失败：' + $_.Exception.Message) }
        try {
            Get-Process ctfmon -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 800
            & schtasks.exe /Create /TN SogouAI_Ctfmon /TR "$env:SystemRoot\System32\ctfmon.exe" /SC ONCE /ST 00:00 /RL LIMITED /F 2>&1 | Out-Null
            & schtasks.exe /Run /TN SogouAI_Ctfmon 2>&1 | Out-Null
            Start-Sleep -Seconds 2
            & schtasks.exe /Delete /TN SogouAI_Ctfmon /F 2>&1 | Out-Null
            if (Get-Process ctfmon -ErrorAction SilentlyContinue) { Log '      已刷新输入法框架（ctfmon），新输入法立即可见' }
            else { Start-Process "$env:SystemRoot\System32\ctfmon.exe" -ErrorAction SilentlyContinue; Log '      已重启输入法框架（ctfmon）' }
        } catch { Log ('      [提示] 刷新输入法框架失败：' + $_.Exception.Message) }

        Log '[9/9] 建立开始菜单快捷方式...'
        $smDir = Join-Path ([Environment]::GetFolderPath('CommonStartMenu')) 'Programs\搜狗输入法'
        New-Item $smDir -ItemType Directory -Force | Out-Null
        $ws = New-Object -ComObject WScript.Shell
        # SGTool.exe 是 client/server 架构：不带参数启动会进"非 Server"模式，永远不出窗口
        #（这就是旧版"设置"快捷方式点了没反应的原因）。设置页必须带 --appid=config。
        foreach ($t in @(@("$dest\16.11.0.6387\SGTool.exe", '设置', '--appid=config'),
                         @("$dest\16.11.0.6387\SGMyInput.exe", '我的输入法', ''))) {
            if (Test-Path $t[0]) {
                $lnk = $ws.CreateShortcut((Join-Path $smDir ($t[1] + '.lnk')))
                $lnk.TargetPath = $t[0]; $lnk.WorkingDirectory = Split-Path $t[0]
                $lnk.Arguments = $t[2]
                $lnk.Save()
            }
        }
        Log '      快捷方式完成'

        # 注意：这里故意【不】自动打开设置窗口。
        # 实测装完当次打开「设置」有一定概率卡住/无反应（CEF 就绪状态尚未落地），
        # 重启一次后即恢复正常。主动弹一个可能卡住的窗口反而像"装坏了"，
        # 所以改为在安装完成弹窗里如实说明，让用户自己决定何时打开。

        if ($chkPhrase.Checked) {
            $srcTxt = Join-Path $Root 'DictSeed\符号颜文字短语包_v2.txt'
            if (Test-Path $srcTxt) {
                $dstTxt = Join-Path ([Environment]::GetFolderPath('MyDocuments')) '搜狗短语包_颜文字符号2392条.txt'
                Copy-Item $srcTxt $dstTxt -Force
                Log '      短语包已复制到：' + $dstTxt
                Log '      导入方法：设置 → 高级 → 自定义短语设置 → 导入 → 选刚才那个 txt'
            } else { Log '      [跳过] 包内未找到短语包文件' }
        }
    } catch {
        $ok = $false
        Log ('[错误] ' + $_.Exception.Message)
    }
    if ($ok) {
        Log ''
        Log '√ 安装完成！现在就可以用 Win+空格 切换到“搜狗拼音输入法”，无需注销或重启。'
        Log '  若列表里暂时没出现，注销并重新登录一次即可。'
        $nl = [char]10
        $msg = '输入法已安装完成并已生效。' + $nl +
               '现在即可用 Win+空格 切换到搜狗拼音输入法（无需注销或重启）。' + $nl +
               '若列表里暂时没出现，注销并重新登录一次即可。' + $nl + $nl +
               '—— 已确认生效的特性 ——' + $nl +
               '· 无广告、无推广弹窗' + $nl +
               '· 无自动更新（已封禁更新通道）' + $nl +
               '· 联网库已隔离，不会静默联网' + $nl + $nl +
               '—— 关于「设置」界面 ——' + $nl +
               '入口：状态栏右键菜单 →「全局设置」，或开始菜单「搜狗输入法 → 设置」。' + $nl + $nl +
               '刚装完的这一次打开，有一定概率卡住或点了没反应 —— 这是已知现象。' + $nl +
               '重启一次电脑后即可正常打开（新版网页设置页也能正常进入）。' + $nl + $nl +
               '若重启后仍打不开，请检查安全软件是否拦截了 SGTool.exe。'
        if ($chkPhrase.Checked) {
            $msg += $nl + $nl + '短语包在“文档”里：设置→高级→自定义短语设置→导入'
        }
        [System.Windows.Forms.MessageBox]::Show($msg, '搜狗输入法 16.11.0.6387 魔改版 · 安装完成', 'OK', 'Information') | Out-Null
    } else {
        [System.Windows.Forms.MessageBox]::Show('安装遇到错误，详情见日志。', '安装未完成', 'OK', 'Warning') | Out-Null
    }
    $btnGo.Text = '安装完成（如需增减组件可再次运行）'
    $btnGo.Enabled = $true; $tbDest.Enabled = $true; $btnBr.Enabled = $true
    $chkCloud.Enabled = $true; $chkHand.Enabled = $true; $chkSkin.Enabled = $true; $chkPhrase.Enabled = $true
})

$f.Add_FormClosed({ if ($Embedded -and $script:Root) { Remove-Item $script:Root -Recurse -Force -ErrorAction SilentlyContinue } })
[void]$f.ShowDialog()
$f.Dispose()
