$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$lab=Join-Path $root ('build_tmp\test_'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory("$lab\pkg\CEFRuntime")
[IO.File]::WriteAllText("$lab\pkg\install.ps1",'fixture')
[IO.File]::WriteAllText("$lab\pkg\CEFRuntime\a.txt",'cef')
$real=$env:SystemRoot
Push-Location $lab
try{
& $env:SEVEN_R a -t7z -m0=LZMA2 payload.7z pkg|Out-Null
if($LASTEXITCODE){throw 'fixture'}
$exePath="$lab\test.bin"
$bytes=[IO.File]::ReadAllBytes("$lab\payload.7z")
$tool=[IO.File]::ReadAllBytes($env:SEVEN_R)
function fixture($data){
 $out=[IO.BinaryWriter]::new([IO.File]::Create($exePath))
 try{$out.Write([int]123);foreach($tag in 'SGPKGAI1','SGPKGAX1'){
 $b=if($tag -eq 'SGPKGAI1'){$bytes}else{$data}
 $out.Write([byte[]]$b);$out.Write([long]$b.Length);$out.Write([Text.Encoding]::ASCII.GetBytes($tag))
 }}finally{$out.Dispose()}
}
foreach($v in 11,16){
 $t=$e=$null
 $ast=[Management.Automation.Language.Parser]::ParseFile("$root\build_tmp\variant$v\setup_gui_$($v)_full.ps1",[ref]$t,[ref]$e)
 if($e){throw $e[0]}
 foreach($n in 'Read-Blob','Assert-SgLocalFile','Extract-Payload'){
 $f=$ast.Find({param($a)$a -is [Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq $n},$true)
 Invoke-Expression ($f.Extent.Text.Replace('$env:SystemRoot','$mockRoot'))
 }
 fixture $tool
 $mockRoot="$lab\fake"
 [void][IO.Directory]::CreateDirectory("$lab\fake\System32")
 [IO.File]::WriteAllText("$lab\fake\System32\tar.exe",'unusable tar')
 $p=Extract-Payload "$lab\first$v" $true
 if((Test-Path "$p\CEFRuntime") -or !(Test-Path "$p\install.ps1")){throw 'skip failed'}
 $tool[0]=$tool[0] -bxor 1
 fixture $tool
 $tool[0]=$tool[0] -bxor 1
 try{Extract-Payload "$lab\both$v";throw 'unexpected success'}catch{if($_.Exception.Message -notmatch '校验失败.*tar.exe'){throw}}
 $mockRoot=$real
 $p=Extract-Payload "$lab\fallback$v" $false
 if(!(Test-Path "$p\CEFRuntime\a.txt")){throw 'fallback'}
 "$v PASS builtin with unusable tar, skip CEF, bad hash, both errors, tar fallback"
}
}finally{$mockRoot=$real;Pop-Location}