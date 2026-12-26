# Used by both installers in their background runspace. Input paths come from
# the versioned package inventory, never from the mutable uninstall record.
function Initialize-SgDiskInfo {
    if('SgComponentDisk' -as [type]){return}
    Add-Type -ErrorAction Stop -TypeDefinition @"
using System;
using System.IO;
using System.Text;
using System.Security.Cryptography;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class SgComponentDisk {
 [StructLayout(LayoutKind.Sequential)] struct Standard {
   public long Allocation,Size; public uint Links; public byte Pending,Directory;
 }
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
 static extern SafeFileHandle CreateFile(string name,uint access,uint share,IntPtr sec,uint mode,uint flags,IntPtr template);
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode)]
 static extern uint GetFinalPathNameByHandle(SafeFileHandle file,StringBuilder path,uint length,uint flags);
 [DllImport("kernel32.dll")] static extern bool GetFileInformationByHandleEx(SafeFileHandle file,int type,out Standard info,uint size);
 [DllImport("kernel32.dll")] static extern bool SetFileInformationByHandle(SafeFileHandle file,int type,ref int value,int size);
 static Standard Check(SafeFileHandle f,string name,bool component){
   Standard s;
   var path=new StringBuilder(1024);
   uint n=f.IsInvalid?0:GetFinalPathNameByHandle(f,path,1024,0);
   if(n==0 || n>=1024 || !String.Equals(path.ToString(),@"\\?\"+name,StringComparison.OrdinalIgnoreCase)
      || !GetFileInformationByHandleEx(f,1,out s,24) || s.Directory!=0 || s.Pending!=0 || (component && s.Links!=1))
       throw new IOException("无法确认文件路径或占用状态 "+name);
   return s;
 }
 public static long Bytes(string name,bool component){
   using(var f=CreateFile(name,0x80,7,IntPtr.Zero,3,0x200000,IntPtr.Zero)){
     return Check(f,name,component).Allocation;
   }
 }
 public static FileStream Hold(string name,string hash){
   var f=CreateFile(name,0x80010080u,0,IntPtr.Zero,3,0x200000,IntPtr.Zero);
   try{
     Check(f,name,true);
     var stream=new FileStream(f,FileAccess.Read);
     using(var sha=SHA256.Create()){
       if(BitConverter.ToString(sha.ComputeHash(stream)).Replace("-","")!=hash){
         stream.Dispose();throw new IOException("文件版本已变化，已保留 "+name);
       }
     }
     return stream;
   }catch{f.Dispose();throw;}
 }
 public static void Delete(FileStream stream){
   int value=1;
   if(!SetFileInformationByHandle(stream.SafeFileHandle,4,ref value,4))throw new IOException("文件正在使用，关闭搜狗相关窗口后重试。");
 }
}
"@
}
function Get-SgAppBytes([string]$Target,[string]$Version,[string]$Windows){
    $ErrorActionPreference='Stop'
    $total=0L
    $q=New-Object 'System.Collections.Generic.Stack[string]'
    foreach($name in $Version,'SogouExe','Components\HandInput'){
        $dir=Join-Path $Target $name
        Assert-SgUpdatePath $dir
        if([IO.Directory]::Exists($dir)){$q.Push($dir)}
    }
    while($q.Count){
        $dir=$q.Pop()
        foreach($it in Get-ChildItem -LiteralPath $dir -Force){
            if($it.Attributes -band 1024){continue}
            if($it.PSIsContainer){
                if($it.Name -notin 'UserData','AllSkin','Skins','Backup','Cache'){$q.Push($it.FullName)}
            }elseif($it.Extension -notin '.ssf','.scel','.bak','.dmp','.rpt','.log','.txt'){
                $total+=[SgComponentDisk]::Bytes($it.FullName,$false)
            }
        }
    }
    foreach($arch in 'System32','SysWOW64'){
        foreach($rel in 'SogouPY.ime','SogouTSF.ime','IME\SogouPY\SogouImeBroker.exe','IME\SogouPY\SogouWin10Setup.exe'){
            $file=Join-Path $Windows "$arch\$rel"
            Assert-SgUpdatePath $file
            if([IO.File]::Exists($file)){$total+=[SgComponentDisk]::Bytes($file,$false)}
        }
    }
    return $total
}
function Get-SgComponentPlan([string]$Package,[string]$Target,[string]$Version,[string]$Shared,[string]$Windows){
    $ErrorActionPreference='Stop'
    if($Version -notin '11.0.0.4909','16.11.0.6387'){throw '版本不匹配，已取消。'}
    Initialize-SgDiskInfo
    $catalog=if($Package){Join-Path $Package 'cloud_inventory.json'}
    $inventory=if($script:SgCloudInventory){$script:SgCloudInventory}else{Assert-SgUpdatePath $catalog;[IO.File]::ReadAllText($catalog)}
    $set=($inventory|ConvertFrom-Json).$Version
    if(!$set){throw '本包缺少对应版本的联网组件清单。'}
    $base=Join-Path $Target $Version
    $browser=Join-Path $Shared 'SGAIAssistant\Browser'
    $record=Join-Path $Target 'SGAI-files.json'
    Assert-SgUpdatePath $record
    $installed=[IO.File]::ReadAllText($record)|ConvertFrom-Json
    if(!$installed.Items -or $installed.Version -ne $Version -or $installed.Location -ne $Target){throw '安装清单和登记位置不符，请重新检测。'}
    $files=@();$skipped=@()
    $save=0L;$missing=0L;$all=0L;$cef=0L
    foreach($prop in $set.PSObject.Properties){
        $key=$prop.Name
        if($prop.Value.sha -notmatch '^[0-9A-F]{64}$'){throw '校验记录无效'}
        if($key -notmatch '^(Cloud|CEFRuntime)\\((?:(?:Data|ThirdPassportIcon|locales)\\)?[A-Za-z0-9_-][a-z0-9_.-]*\.(?:dll|exe|bin|ini|cupf|png|dat|pak))$'){throw "组件清单异常 $key"}
        $isCef=$Matches[1] -eq 'CEFRuntime'
        $rel=$Matches[2]
        $dir=if($isCef){$browser}else{$base}
        $file=Join-Path $dir $rel
        $size=[long]$prop.Value.size
        $hash=$prop.Value.sha
        $all+=$size
        $have=$false;$allocated=0L
        try{
            Assert-SgUpdatePath $file
            if([IO.Directory]::Exists($file)){throw '同名目录'}
            if([IO.File]::Exists($file)){
                $allocated=[SgComponentDisk]::Bytes($file,$true)
                if($isCef){$cef+=$allocated}
                if((Get-Item -LiteralPath $file -Force).Length -ne $size -or (Get-FileHash -LiteralPath $file -ErrorAction Stop).Hash -ne $hash){throw '文件与包内版本不符'}
                $have=$true;$save+=$allocated
            }else{$missing+=$size}
        }catch{$skipped+=("$key  "+$_.Exception.Message);continue}
        $files+=[pscustomobject]@{Key=$key;Path=$file;Hash=$hash;Size=$size;Have=$have;Cef=$isCef;Rel=$rel;Allocated=$allocated}
    }
    $body=(Get-SgAppBytes $Target $Version $Windows)+$cef
    return [pscustomobject]@{Target=$Target;Version=$Version;Shared=$Shared;Package=$Package;Files=$files;Skipped=$skipped;Current=$body;Saving=$save;Remaining=($body-$save);Full=$all;Missing=$missing;Record=$record}
}
function Get-SgComponentQuestion($Plan,[bool]$Online,[bool]$CanRestore){
    $short=$Plan.Version.Split('.')[0..1] -join '.'
    $from=if($CanRestore){'本安装器'}else{"$short 可加组件版安装器"}
    $lines=@()
    if($Online){
        if($Plan.Skipped.Count){throw ('发现版本不匹配或被占用的组件，已取消恢复。'+($Plan.Skipped -join '，'))}
        $lines+="是否恢复搜狗 $short 的联网组件并启用云联网？"
        $lines+=('从本包补回 {0:N2} MB 文件，无需下载或重装输入法。' -f ($Plan.Missing/1MB))
        $lines+='核验完成后，云相关程序可按系统规则联网，云候选可能上传输入内容。'
        $lines+='同步完成后可再次点击「断网并清理」。'
    }else{
        $lines+="是否彻底阻断搜狗 $short 已知程序的联网并删除联网相关组件？"
        $lines+='请确保已将需要的词库和皮肤同步下载到本地，并关闭登录和设置窗口。'
        $lines+=''
        $lines+=('删除组件预计节省 {0:N2} MB，输入法本体预计剩余 {1:N2} MB。' -f ($Plan.Saving/1MB),($Plan.Remaining/1MB))
        if(!$Plan.Skipped.Count){$lines+=('可随时使用 {0} 点击「恢复联网」，补回 {1:N2} MB 组件，无需下载。' -f $from,($Plan.Full/1MB))}else{$lines+=("完整联网组件共 {0:N2} MB，请使用{1}恢复。" -f ($Plan.Full/1MB),$from)}
        $lines+=''
        $lines+='同时限制相关域名、关闭自动更新并清理网页缓存。保留本地词库和皮肤。'
        $lines+='本体含系统输入组件，不含个人资料和缓存。恢复量按解压大小计算。1 MB = 1024 KB。'
        if($Plan.Skipped.Count){$lines+=("将保留 $($Plan.Skipped.Count) 项不匹配的文件，恢复前需先处理这些文件。")}
    }
    return ($lines -join [Environment]::NewLine)
}
function Sync-SgCloudRecord($Plan){
    $ErrorActionPreference='Stop'
    $record=$Plan.Record
    Assert-SgUpdatePath $record
    $data=[IO.File]::ReadAllText($record)|ConvertFrom-Json
    if(!$data.Items -or $data.Location -ne $Plan.Target -or $data.Version -ne $Plan.Version){throw '安装记录已变化，请重新检测。'}
    $add=@();$known=@{}
    foreach($file in $Plan.Files){
        if($file.Cef){continue}
        $name=$Plan.Version+'\'+$file.Rel
        $known[$name]=$true
        if([IO.File]::Exists($file.Path)){
            $add+=[pscustomobject]@{Name=$name;Hash=$file.Hash}
        }
    }
    $data.Items=@($data.Items|Where-Object {!$known.ContainsKey($_.Name)})+$add
    $tmp=$record+'.'+[guid]::NewGuid().ToString('N')+'.new'
    try{
        $json=$data|ConvertTo-Json -Depth 6
        $bytes=[Text.Encoding]::UTF8.GetBytes($json)
        $s=[IO.File]::Open($tmp,'CreateNew','Write','None')
        try{$s.Write($bytes,0,$bytes.Length)}finally{$s.Dispose()}
        Move-Item -LiteralPath $tmp -Destination $record -Force -ErrorAction Stop
    }finally{if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}}
}
function Set-SgCloudLink($Plan,[bool]$Online){
    $ErrorActionPreference='Stop'
    $dir=Join-Path ([Environment]::GetFolderPath('CommonStartMenu')) 'Programs\搜狗输入法'
    $path=Join-Path $dir '登录云同步.lnk'
    $base=Join-Path $Plan.Target $Plan.Version
    $login=Join-Path $base 'SGMyInput.exe'
    Assert-SgUpdatePath $path
    if(!$Online -and ![IO.File]::Exists($path)){return}
    $shell=New-Object -ComObject WScript.Shell
    if($Online){[void][IO.Directory]::CreateDirectory($dir)}
    $ln=$shell.CreateShortcut($path)
    if([IO.File]::Exists($path) -and $ln.TargetPath -ne $login){throw '已保留其他程序的同名登录快捷方式。'}
    if(!$Online){[IO.File]::Delete($path);return}
    $ln.TargetPath=$login
    $ln.Arguments='-page=personcenter -click -from=statusmenu -login=0 -logonfrom 4'
    $ln.WorkingDirectory=$base
    $ln.Description='登录搜狗账号，同步词库和皮肤'
    $ln.Save()
}
function Stop-SgCloudTasks($Plan){
    $ErrorActionPreference='Stop'
    $root=Join-Path $Plan.Target $Plan.Version
    $tasks=@()
    foreach($p in Get-Process -Name 'SGMyInput','SGWebRender','SogouCloud','userNetSchedule' -ErrorAction SilentlyContinue){
        if(!$p.Path -or $p.Path -ne (Join-Path $root ($p.ProcessName+'.exe'))){continue}
        if($p.MainWindowHandle -ne 0 -or $p.ProcessName -in 'SGMyInput','SGWebRender'){throw '请先关闭搜狗登录、个人中心和设置窗口，再点「断网并清理」。'}
        if($p.Path -in @($Plan.Files|Where-Object Have|ForEach-Object Path)){$tasks+=$p}
    }
    foreach($p in $tasks){
        if($p.HasExited){continue}
        Stop-Process -InputObject $p -Force -ErrorAction Stop
        if(!$p.WaitForExit(4500)){throw "请先关闭 $($p.ProcessName) 再试。"}
    }
}
function Remove-SgCloudComponents($Plan){
    $ErrorActionPreference='Stop'
    $held=@()
    try{
        foreach($it in $Plan.Files){
            if(!$it.Have){continue}
            Assert-SgUpdatePath $it.Path
            try{$held+=[SgComponentDisk]::Hold($it.Path,$it.Hash)}
            catch{throw ("文件正被使用或已改变，未删除组件。请关闭相关窗口后重试。"+$it.Path+' '+$_.Exception.Message)}
        }
        foreach($h in $held){[SgComponentDisk]::Delete($h)}
    }finally{foreach($h in $held){$h.Dispose()}}
    foreach($item in $Plan.Files){
        if([IO.File]::Exists($item.Path)){throw "仍有文件未移除，请重试。$($item.Path)"}
    }
    foreach($sub in @((Join-Path $Plan.Target ($Plan.Version+'\ThirdPassportIcon')),(Join-Path $Plan.Shared 'SGAIAssistant\Browser\locales'),(Join-Path $Plan.Shared 'SGAIAssistant\Browser'))){
        if($Plan.Version -ne '16.11.0.6387' -and $sub -notlike '*\ThirdPassportIcon'){continue}
        Assert-SgUpdatePath $sub
        if([IO.Directory]::Exists($sub) -and ![IO.Directory]::GetFileSystemEntries($sub).Length){[IO.Directory]::Delete($sub,$false)}
    }
    if($held.Count){Sync-SgCloudRecord $Plan}
    return ('已移除 {0} 个联网组件文件，释放 {1:N2} MB。' -f $held.Count,($Plan.Saving/1MB))
}
function Restore-SgCloudComponents($Plan){
    $ErrorActionPreference='Stop'
    if($Plan.Skipped.Count){throw '存在版本不匹配的组件，已取消恢复。'}
    $toAdd=@()
    foreach($it in $Plan.Files){
        if($it.Have){continue}
        $src=Join-Path $Plan.Package $it.Key
        Assert-SgUpdatePath $src
        if(![IO.File]::Exists($src) -or (Get-FileHash -LiteralPath $src).Hash -ne $it.Hash){throw ('本包缺少匹配文件，请使用对应的可加组件版。'+$it.Key)}
        Assert-SgUpdatePath $it.Path
        if([IO.File]::Exists($it.Path)){throw '文件已发生变化，请重新检测。'}
        $toAdd+=$it
    }
    $created=@()
    try{
        foreach($it in $toAdd){
            $dest=$it.Path
            $tmp=$dest+'.'+[guid]::NewGuid().ToString('N')+'.new'
            Assert-SgUpdatePath $dest
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
            try{
                [IO.File]::Copy((Join-Path $Plan.Package $it.Key),$tmp,$false)
                if((Get-FileHash -LiteralPath $tmp).Hash -ne $it.Hash){throw "复制不完整 $dest"}
                [IO.File]::Move($tmp,$dest)
                $created+=$it
            }finally{if([IO.File]::Exists($tmp)){[IO.File]::Delete($tmp)}}
        }
        foreach($it in $Plan.Files){
            Assert-SgUpdatePath $it.Path
            if((Get-FileHash -LiteralPath $it.Path).Hash -ne $it.Hash){throw "恢复校验失败 $($it.Key)"}
        }
        Sync-SgCloudRecord $Plan
    }catch{
        foreach($it in $created){
            Assert-SgUpdatePath $it.Path
            if([IO.File]::Exists($it.Path) -and (Get-FileHash -LiteralPath $it.Path).Hash -eq $it.Hash){[IO.File]::Delete($it.Path)}
        }
        throw
    }
    return ('已从本包补回 {0} 个文件，共 {1:N2} MB。' -f $created.Count,($Plan.Missing/1MB))
}
