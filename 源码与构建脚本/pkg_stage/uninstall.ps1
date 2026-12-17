# ============================================================
#  Sogou IME 16.11.0.6387 AI Modded Edition - Uninstaller
#  Run in an ELEVATED PowerShell:
#    powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
#  Keeps your personal dictionaries under LocalLow.
# ============================================================
#Requires -RunAsAdministrator
$ErrorActionPreference = 'Continue'

Write-Host 'This removes the AI Modded Sogou IME (program, system files, registry, firewall rules).'
Write-Host 'Your personal dictionaries under AppData\LocalLow are KEPT.'
$ans = Read-Host 'Continue? (y/n)'
if ($ans -notmatch '^[Yy]') { exit 0 }

# 1. Stop processes
$procs = 'SogouImeBroker','SogouWin10Setup','SGTool','SGMyInput','SogouCloud','userNetSchedule',
         'SogouComMgr','SogouToolkits','SGWebRender','SGWizard','SGIGuideHelper','SGDownload',
         'SGKaomoji','screencapture','skinbox','handinput','SogouImeRepair'
Get-Process -Name $procs -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 1

# 1b. Remove the IME from the current user's input method list.
#     InputMethodTips is a READ-ONLY property: it must be mutated through the
#     collection (Clear/Add/Remove), assigning an array silently fails and leaves
#     a dead entry in the language bar.
$tipStr = '0804:{E7EA138E-69F8-11D7-A6EA-00065B844310}{E7EA138F-69F8-11D7-A6EA-00065B844311}'
try {
    $list = Get-WinUserLanguageList -ErrorAction Stop
    $changed = $false
    foreach ($lg in $list) {
        $tips = $lg.InputMethodTips
        for ($i = $tips.Count - 1; $i -ge 0; $i--) {
            if ($tips[$i] -match 'E7EA138E') { $tips.Remove($tips[$i]); $changed = $true }
        }
    }
    if ($changed) { Set-WinUserLanguageList $list -Force -ErrorAction Stop; Write-Host 'Removed Sogou from the input method list.' }
    else { Write-Host 'Input method list did not contain Sogou.' }
} catch { Write-Host "  input method list step failed: $($_.Exception.Message)" }

# 2. Program files
Write-Host 'Removing program files...'
Remove-Item 'C:\Program Files (x86)\SogouInput' -Recurse -Force -ErrorAction SilentlyContinue

# 2b. Downloaded component cache. ProgramData\SogouInput\ShiplyUpdate is where
#     the shiply framework drops components it pulled at runtime - those are NOT
#     part of this package and must go, otherwise the "no components" promise
#     is only true on the surface.
Remove-Item 'C:\ProgramData\SogouInput' -Recurse -Force -ErrorAction SilentlyContinue
# The web engine is kept by default (see README); delete it too for a full wipe:
# Remove-Item 'C:\ProgramData\SGAIAssistant' -Recurse -Force -ErrorAction SilentlyContinue

# 3. System files
Write-Host 'Removing system files...'
$sysFiles = @(
    "$env:SystemRoot\System32\SogouPy.ime", "$env:SystemRoot\System32\SogouTSF.ime",
    "$env:SystemRoot\System32\sg16h.dll", "$env:SystemRoot\System32\sg16i.dll", "$env:SystemRoot\System32\sg16w.dll",
    "$env:SystemRoot\SysWOW64\SogouPy.ime", "$env:SystemRoot\SysWOW64\SogouTSF.ime",
    "$env:SystemRoot\SysWOW64\sg16h.dll", "$env:SystemRoot\SysWOW64\sg16i.dll", "$env:SystemRoot\SysWOW64\sg16w.dll")
foreach ($f in $sysFiles) {
    if (Test-Path $f) {
        Move-Item $f "$f.removed" -Force -ErrorAction SilentlyContinue
        if (Test-Path "$f.removed") {
            Write-Host "  locked until reboot: $f.removed (delete manually after restart)" -ForegroundColor Yellow
        }
    }
}
Remove-Item "$env:SystemRoot\SysWOW64\IME\SogouPY" -Recurse -Force -ErrorAction SilentlyContinue

# 3b. Leftovers from a previous run: files that were locked got renamed to
#     .removed and are only deleted on the next reboot - clean them if they are
#     no longer locked.
foreach ($leftover in @(
    "$env:SystemRoot\System32\SogouPy.ime.removed", "$env:SystemRoot\System32\SogouTSF.ime.removed",
    "$env:SystemRoot\System32\sg16h.dll.removed", "$env:SystemRoot\System32\sg16i.dll.removed",
    "$env:SystemRoot\System32\sg16w.dll.removed", "$env:SystemRoot\SysWOW64\SogouPy.ime.removed",
    "$env:SystemRoot\SysWOW64\SogouTSF.ime.removed", "$env:SystemRoot\SysWOW64\sg16h.dll.removed",
    "$env:SystemRoot\SysWOW64\sg16i.dll.removed", "$env:SystemRoot\SysWOW64\sg16w.dll.removed",
    'C:\Program Files (x86)\SogouInput.removed')) {
    if (Test-Path $leftover) {
        try { Remove-Item $leftover -Recurse -Force -ErrorAction Stop }
        catch { Write-Host "  still locked, will need a reboot: $leftover" -ForegroundColor Yellow }
    }
}

# 4. Registry
Write-Host 'Removing registry entries...'
$keys = @(
    'HKLM:\SOFTWARE\WOW6432Node\SogouInput',
    'HKLM:\SOFTWARE\SogouInput',
    'HKLM:\SOFTWARE\Microsoft\CTF\TIP\{E7EA138E-69F8-11D7-A6EA-00065B844310}',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\CTF\TIP\{E7EA138E-69F8-11D7-A6EA-00065B844310}',
    'HKLM:\SOFTWARE\Classes\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}',
    'HKLM:\SOFTWARE\Classes\WOW6432Node\CLSID\{E7EA138E-69F8-11D7-A6EA-00065B844310}',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input')
foreach ($k in $keys) { Remove-Item $k -Recurse -Force -ErrorAction SilentlyContinue }

# 4b. Autostart entries
foreach ($rk in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
                  'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
                  'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run')) {
    if (Test-Path $rk) {
        $props = Get-ItemProperty $rk -ErrorAction SilentlyContinue
        $props.PSObject.Properties | Where-Object {
            $_.Name -notlike 'PS*' -and ($_.Value -is [string]) -and ($_.Value -match 'Sogou')
        } | ForEach-Object { Remove-ItemProperty -Path $rk -Name $_.Name -Force -ErrorAction SilentlyContinue }
    }
}

# NOTE: HKCU\Software\SogouInput holds personal settings (input mode, fuzzy
#       pinyin, skin choice). It is intentionally KEPT so a later reinstall
#       restores your habits. Delete it manually for a factory-fresh state.

# 5. Firewall
Get-NetFirewallRule -DisplayName 'Sogou16AI-*' -ErrorAction SilentlyContinue | Remove-NetFirewallRule

# 5b. Hosts offline guard (the block written by the installer)
try {
    $hostsF = "$env:SystemRoot\System32\drivers\etc\hosts"
    $mB = '# --- Sogou16AI offline guard BEGIN ---'
    $mE = '# --- Sogou16AI offline guard END ---'
    $hTxt = [IO.File]::ReadAllText($hostsF, [Text.Encoding]::Default)
    if ($hTxt -like "*$mB*") {
        $keep = New-Object System.Collections.Generic.List[string]
        $inBlk = $false
        foreach ($l in ($hTxt -split "`r?`n")) {
            if ($l -eq $mB) { $inBlk = $true; continue }
            if ($l -eq $mE) { $inBlk = $false; continue }
            if (-not $inBlk) { $keep.Add($l) }
        }
        [IO.File]::WriteAllText($hostsF, ($keep -join "`r`n"), [Text.Encoding]::Default)
        ipconfig /flushdns | Out-Null
        Write-Host '  hosts offline guard removed'
    }
} catch { Write-Host "  hosts cleanup failed: $($_.Exception.Message)" }

# 6. Start menu
$sm = Join-Path ([Environment]::GetFolderPath('CommonStartMenu')) 'Programs'
$sm = Join-Path $sm (([char]0x641C)+([char]0x72D7)+([char]0x8F93)+([char]0x5165)+([char]0x6CD5))
Remove-Item $sm -Recurse -Force -ErrorAction SilentlyContinue

Write-Host 'DONE. Please restart Windows to complete removal.' -ForegroundColor Green
Write-Host 'To also delete personal dictionaries:'
Write-Host '  %USERPROFILE%\AppData\LocalLow\SogouPY  and  SogouPY.users'
Read-Host 'Press Enter to exit'
