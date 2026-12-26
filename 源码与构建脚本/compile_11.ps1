$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$root = Split-Path -Parent $PSScriptRoot
$src  = Join-Path $root '源码与构建脚本'
$ico  = Join-Path $src 'sogou_purple.ico'
Import-Module ps2exe
Write-Output '== compile variant11 Setup_full.exe =='
Invoke-ps2exe -inputFile (Join-Path $root 'build_tmp\variant11\setup_gui_11_full.ps1') `
    -outputFile (Join-Path $root 'build_tmp\variant11\Setup_full.exe') `
    -noConsole -STA -x64 -iconFile $ico -version '11.0.0.4909' -product '搜狗拼音 11.0 精简版' `
    -title '搜狗输入法11.0_AI魔改精简版（可加组件）' `
    -description 'Sogou IME 11.0 AI-Mod Slim Installer (unofficial)'
Write-Output '== compile variant11 Setup_lite.exe =='
Invoke-ps2exe -inputFile (Join-Path $root 'build_tmp\variant11\setup_gui_11_lite.ps1') `
    -outputFile (Join-Path $root 'build_tmp\variant11\Setup_lite.exe') `
    -noConsole -STA -x64 -iconFile $ico -version '11.0.0.4909' -product '搜狗拼音 11.0 精简版' `
    -title '搜狗输入法11.0_AI魔改精简版（无组件）' `
    -description 'Sogou IME 11.0 AI-Mod Slim Installer (unofficial)'
foreach ($f in @('build_tmp\variant11\Setup_full.exe', 'build_tmp\variant11\Setup_lite.exe')) {
    $p = Join-Path $root $f
    if (-not (Test-Path $p)) { Write-Output ("MISSING: " + $f); exit 1 }
    Write-Output ($f + '  ' + [math]::Round((Get-Item $p).Length/1KB,1) + ' KB  ' + (Get-Item $p).LastWriteTime)
}
Write-Output 'COMPILE11 DONE'
