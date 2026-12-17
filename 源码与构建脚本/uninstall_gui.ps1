# ============================================================
#  搜狗输入法16.11.0.6387_AI魔改终极精简版（无广无组件断网禁更新）
#  专用卸载向导（编译为 exe 使用，-requireAdmin）
#  保留：LocalLow 个人词库数据、C:\ProgramData\SGAIAssistant\Browser 网页引擎
# ============================================================
$ErrorActionPreference = 'Continue'
$CN_TITLE = '搜狗输入法16.11.0.6387_AI魔改终极精简版（无广无组件断网禁更新）'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$form = New-Object System.Windows.Forms.Form
$form.Text = $CN_TITLE + ' - 卸载向导'
$form.Size = New-Object System.Drawing.Size(560, 640)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)

$banner = New-Object System.Windows.Forms.Label
$banner.Text = "  $CN_TITLE`n  纯 AI 魔改版 · 与官方无关 · 仅供学习交流 · 禁止倒卖"
$banner.Dock = 'Top'
$banner.Height = 56
$banner.BackColor = [System.Drawing.Color]::FromArgb(90, 40, 150)
$banner.ForeColor = [System.Drawing.Color]::White
$banner.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9.5, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($banner)

$warn = New-Object System.Windows.Forms.Label
$warn.Text = "将卸载：程序目录、系统 IME 文件、注册表项、防火墙规则、开始菜单快捷方式。`n`n保留（不动）：`n  · 个人词库与输入习惯  %LOCALAPPDATA%\LocalLow\SogouPY*`n  · 网页渲染引擎  C:\ProgramData\SGAIAssistant\Browser（约 120MB，可之后手动删除）`n`n卸载后立即从输入法列表消失，无需注销。"
$warn.Location = New-Object System.Drawing.Point(16, 68)
$warn.Size = New-Object System.Drawing.Size(516, 108)
$form.Controls.Add($warn)

$logBox = New-Object System.Windows.Forms.TextBox
$logBox.Multiline = $true
$logBox.ReadOnly = $true
$logBox.ScrollBars = 'Vertical'
$logBox.Font = New-Object System.Drawing.Font('Consolas', 8.5)
$logBox.Location = New-Object System.Drawing.Point(16, 184)
$logBox.Size = New-Object System.Drawing.Size(516, 340)
$form.Controls.Add($logBox)

$btn = New-Object System.Windows.Forms.Button
$btn.Text = '开始卸载'
$btn.Size = New-Object System.Drawing.Size(150, 34)
$xx = 16; $yy = 536
$btn.Location = New-Object System.Drawing.Point($xx, $yy)
$btn.BackColor = [System.Drawing.Color]::FromArgb(90, 40, 150)
$btn.ForeColor = [System.Drawing.Color]::White
$btn.FlatStyle = 'Flat'
$form.Controls.Add($btn)

$lblDone = New-Object System.Windows.Forms.Label
$lblDone.Text = ''
$lblDone.Location = New-Object System.Drawing.Point(180, 544)
$lblDone.Size = New-Object System.Drawing.Size(352, 30)
$form.Controls.Add($lblDone)

function Log([string]$m) {
    $logBox.AppendText($m + "`r`n")
    $logBox.SelectionStart = $logBox.Text.Length
    $logBox.ScrollToCaret()
    [System.Windows.Forms.Application]::DoEvents()
}

$btn.Add_Click({
    $btn.Enabled = $false
    $ErrorActionPreference = 'Continue'
    try {
        Log '[1/7] 停止搜狗相关进程...'
        $procs = 'SogouImeBroker','SogouWin10Setup','SGTool','SGMyInput','SogouCloud','userNetSchedule',
                 'SogouComMgr','SogouToolkits','SGWebRender','SGWizard','SGIGuideHelper','SGDownload',
                 'SGKaomoji','screencapture','skinbox','handinput','SogouImeRepair'
        Get-Process -Name $procs -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 1
        Log '      已停止'

        Log '[2/7] 从输入法列表移除搜狗（免注销生效）...'
        $tipStr = '0804:{E7EA138E-69F8-11D7-A6EA-00065B844310}{E7EA138F-69F8-11D7-A6EA-00065B844311}'
        try {
            $list = Get-WinUserLanguageList -ErrorAction Stop
            $changed = $false
            foreach ($lg in $list) {
                $keep = @($lg.InputMethodTips | Where-Object { $_ -ne $tipStr })
                if ($keep.Count -ne $lg.InputMethodTips.Count) {
                    $lg.InputMethodTips.Clear()
                    $keep | ForEach-Object { [void]$lg.InputMethodTips.Add($_) }
                    $changed = $true
                }
            }
            if ($changed) { Set-WinUserLanguageList $list -Force -ErrorAction Stop; Log '      已从列表移除' }
            else { Log '      列表中本就没有搜狗' }
        } catch { Log ('      [提示] ' + $_.Exception.Message) }

        Log '[3/7] 删除程序目录 C:\Program Files (x86)\SogouInput ...'
        $dest = 'C:\Program Files (x86)\SogouInput'
        if (Test-Path $dest) {
            cmd /c rd /s /q "$dest" 2>&1 | Out-Null
            if (Test-Path $dest) {
                $n = (Get-ChildItem $dest -Recurse -File -ErrorAction SilentlyContinue | Measure-Object).Count
                Log ("      [警告] 有 $n 个文件被占用未删掉（多为正在使用的内核），重启后重跑本卸载器即可清干净")
            } else { Log '      已删除' }
        } else { Log '      目录不存在，跳过' }

        # 运行时被 shiply 分发框架下载回来的组件缓存（不在安装包内，实测堆了 35 个组件：
        # large_model_aipic / aivoice_input / promotion_mobile_config / systoast_* 等）。
        # 不清掉的话"无组件"只是表面上的。
        $compCache = 'C:\ProgramData\SogouInput'
        if (Test-Path $compCache) {
            $n = (Get-ChildItem $compCache -Directory -ErrorAction SilentlyContinue | Measure-Object).Count
            cmd /c rd /s /q "$compCache" 2>&1 | Out-Null
            if (Test-Path $compCache) { Log '      [警告] 组件缓存未删干净，重启后重跑本卸载器' }
            else { Log "      已清除运行时下载的组件缓存（$n 个组件目录）" }
        }

        Log '[4/7] 删除系统 IME 文件与看门目录...'
        $sysFiles = @(
            "$env:SystemRoot\System32\SogouPy.ime", "$env:SystemRoot\System32\SogouTSF.ime",
            "$env:SystemRoot\System32\sg16h.dll", "$env:SystemRoot\System32\sg16i.dll", "$env:SystemRoot\System32\sg16w.dll",
            "$env:SystemRoot\SysWOW64\SogouPy.ime", "$env:SystemRoot\SysWOW64\SogouTSF.ime",
            "$env:SystemRoot\SysWOW64\sg16h.dll", "$env:SystemRoot\SysWOW64\sg16i.dll", "$env:SystemRoot\SysWOW64\sg16w.dll")
        $locked = 0
        foreach ($f in $sysFiles) {
            if (Test-Path $f) {
                Remove-Item $f -Force -ErrorAction SilentlyContinue
                if (Test-Path $f) { Move-Item $f "$f.removed" -Force -ErrorAction SilentlyContinue; $locked++ }
            }
        }
        Get-ChildItem "$env:SystemRoot\System32","$env:SystemRoot\SysWOW64" -Filter '*.removed' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match 'Sogou|sg16' } | ForEach-Object {
                Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue
                if (Test-Path $_.FullName) { Log ('      [残留] ' + $_.Name + ' 被占用，重启后可手动删') }
            }
        cmd /c rd /s /q "$env:SystemRoot\SysWOW64\IME\SogouPY" 2>&1 | Out-Null
        if ($locked -gt 0) { Log ("      $locked 个系统文件被占用，已改名 .removed 待重启后失效") } else { Log '      系统文件已删除' }

        Log '[5/7] 清理注册表...'
        foreach ($k in @(
            'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\SogouInput',
            'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\CTF\TIP\{E7EA138E-69F8-11D7-A6EA-00065B844310}',
            'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}',
            'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input')) {
            if (Test-Path $k) { Remove-Item $k -Recurse -Force -ErrorAction SilentlyContinue }
        }
        Log '      注册表已清理'

        Log '[6/7] 清理防火墙规则、开始菜单与 hosts 断网保险...'
        Get-NetFirewallRule -DisplayName 'Sogou16AI-*' -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
        $sm = Join-Path ([Environment]::GetFolderPath('CommonStartMenu')) 'Programs\搜狗输入法'
        if (Test-Path -LiteralPath $sm) { cmd /c rd /s /q "$sm" 2>&1 | Out-Null }
        try {
            $hostsF = "$env:SystemRoot\System32\drivers\etc\hosts"
            $mB = '# --- Sogou16AI offline guard BEGIN ---'
            $mE = '# --- Sogou16AI offline guard END ---'
            $hTxt = [IO.File]::ReadAllText($hostsF, [Text.Encoding]::Default)
            if ($hTxt -like "*$mB*") {
                $lines = $hTxt -split "`r?`n"
                $out = New-Object System.Collections.Generic.List[string]
                $inBlock = $false
                foreach ($l in $lines) {
                    if ($l -eq $mB) { $inBlock = $true; continue }
                    if ($l -eq $mE) { $inBlock = $false; continue }
                    if (-not $inBlock) { $out.Add($l) }
                }
                [IO.File]::WriteAllText($hostsF, ($out -join "`r`n"), [Text.Encoding]::Default)
                ipconfig /flushdns | Out-Null
                Log '      hosts 断网保险已移除'
            } else { Log '      hosts 无此保险，跳过' }
        } catch { Log ('      [提示] hosts 清理失败：' + $_.Exception.Message) }

        Log '[7/7] 刷新输入法框架（ctfmon，免注销）...'
        try {
            Get-Process ctfmon -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 800
            & schtasks.exe /Create /TN SogouAI_Ctfmon /TR "$env:SystemRoot\System32\ctfmon.exe" /SC ONCE /ST 00:00 /RL LIMITED /F 2>&1 | Out-Null
            & schtasks.exe /Run /TN SogouAI_Ctfmon 2>&1 | Out-Null
            Start-Sleep -Seconds 2
            & schtasks.exe /Delete /TN SogouAI_Ctfmon /F 2>&1 | Out-Null
            if (-not (Get-Process ctfmon -ErrorAction SilentlyContinue)) { Start-Process "$env:SystemRoot\System32\ctfmon.exe" }
            Log '      已刷新'
        } catch { Log ('      [提示] ' + $_.Exception.Message) }

        Log ''
        Log '√ 卸载完成。被占用改名 .removed 的文件重启后失效，重跑一次本卸载器可彻底清掉。'
        Log '  个人词库已保留：%LOCALAPPDATA%\LocalLow\SogouPY*（想连词库一起删就手动删这个目录）'
        Log '  网页引擎已保留：C:\ProgramData\SGAIAssistant\Browser'
        $lblDone.ForeColor = [System.Drawing.Color]::FromArgb(0, 140, 60)
        $lblDone.Text = '卸载完成'
    } catch {
        Log ('[错误] ' + $_.Exception.Message)
        $lblDone.ForeColor = [System.Drawing.Color]::Firebrick
        $lblDone.Text = '出错，看日志'
    }
    $btn.Enabled = $true
})

[void]$form.ShowDialog()
