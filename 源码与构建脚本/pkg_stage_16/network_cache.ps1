function Clear-SgNetworkCache {
    [CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='Low')]
    param(
        [Parameter(Mandatory=$true)][string]$Profile,
        [Parameter(Mandatory=$true)][string]$Shared,
        [Parameter(Mandatory=$true)][string]$Target,
        [switch]$PreviewOnly
    )
    # Do not scan arbitrary program files or user profiles. Only these shared
    # CEF cache entries and numeric skin-catalog thumbnails are disposable.
    $ErrorActionPreference='Stop'
    $result=[pscustomobject]@{Count=0;Bytes=[long]0;Skipped=0}
    if($Shared -notmatch '^[A-Za-z]:\\[^:*?"<>|]+' -or $Shared.Substring(2) -match '[:*?"<>|/]|(?:^|\\)\.{1,2}(?:\\|$)|[. ](?:\\|$)'){
        throw '网络缓存目录无效，已停止清理。'
    }
    $base=[IO.Path]::GetFullPath($Shared).TrimEnd('\')
    if($base.Length -le 3){throw '网络缓存需要有效的本机数据目录。'}
    $cef='SogouInput\SGCefCache\SGMyInput\CefLocalStorage\'
    $patterns=[ordered]@{
        ($cef+'Cache')='^(?:index|data_[0-3]|f_[0-9a-f]{6})$'
        ($cef+'Code Cache\js')='^(?:index|[0-9a-f]{16}_[01])$'
        ($cef+'Code Cache\js\index-dir')='^the-real-index$'
        ($cef+'Code Cache\wasm')='^(?:index|[0-9a-f]{16}_[01])$'
        ($cef+'Code Cache\wasm\index-dir')='^the-real-index$'
        'SogouInput\skinrootdir\thumbdir'='^[0-9]{1,12}$'
    }
    if(-not ('SgCacheFile7' -as [type])){
        # Compare the opened object, not just its name. Deleting by handle
        # closes the check/use gap if a directory is swapped for a junction.
        Add-Type -ErrorAction Stop -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;
public static class SgCacheFile7 {
    [StructLayout(LayoutKind.Sequential)]
    private struct FileInfo {
        public uint Attributes, CreatedLo, CreatedHi, AccessLo, AccessHi,
            WriteLo, WriteHi, Volume, SizeHi, SizeLo, Links, FileIdHi, FileIdLo;
    }
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode)]
    private static extern SafeFileHandle CreateFile(string name, uint access, uint sharing,
        IntPtr security, uint disposition, uint flags, IntPtr template);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode)]
    private static extern uint GetFinalPathNameByHandle(SafeFileHandle file, StringBuilder path, uint size, uint flags);
    [DllImport("kernel32.dll")]
    private static extern bool GetFileInformationByHandle(SafeFileHandle file, out FileInfo info);
    [DllImport("kernel32.dll")]
    private static extern bool SetFileInformationByHandle(SafeFileHandle file, int klass, ref int remove, uint size);
    public static long Inspect(string name, bool remove) {
        // OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, FILE_READ_ATTRIBUTES.
        using (var file=CreateFile(name, remove?0x10080u:0x80u, remove?0u:7u,
                                  IntPtr.Zero,3,0x200000,IntPtr.Zero)) {
            FileInfo info;
            if(file.IsInvalid || !GetFileInformationByHandle(file,out info) || info.Links!=1 ||
               (info.Attributes & (1u|4u|16u|1024u))!=0) return -1;
            var path=new StringBuilder(1024);
            uint length=GetFinalPathNameByHandle(file,path,(uint)path.Capacity,0);
            if(length==0 || length>=path.Capacity ||
                !String.Equals(path.ToString(),@"\\?\"+name,StringComparison.OrdinalIgnoreCase)) return -1;
            if(remove) {
                int value=1;
                if(!SetFileInformationByHandle(file,4,ref value,4)) return -1;
            }
            return ((long)info.SizeHi<<32)|info.SizeLo;
        }
    }
}
"@
    }
    $active=[bool](Get-Process -Name 'SGMyInput','SGWebRender' -ErrorAction SilentlyContinue)
    foreach($rel in $patterns.Keys){
        $dir=[IO.Path]::Combine($base,$rel)
        try {
            # Check ancestors from the root down. Never recurse into
            # directories found under a cache, even if they look familiar.
            $cursor=[IO.Path]::GetPathRoot($dir)
            $missing=$false
            foreach($part in $dir.Substring($cursor.Length).Split('\')){
                $cursor=[IO.Path]::Combine($cursor,$part)
                if(![IO.Directory]::Exists($cursor)){$missing=$true;break}
                if([IO.File]::GetAttributes($cursor) -band [IO.FileAttributes]::ReparsePoint){throw '路径包含链接。'}
            }
            if($missing){continue}
            $files=[IO.Directory]::GetFiles($dir)
        } catch { $result.Skipped++;continue }
        foreach($file in $files){
            if([IO.Path]::GetFileName($file) -notmatch $patterns[$rel]){continue}
            if($active -and !$PreviewOnly){$result.Skipped++;continue}
            try {
                if(!$PreviewOnly -and !$PSCmdlet.ShouldProcess($file,'清理已识别的搜狗网页缓存')){continue}
                $length=[SgCacheFile7]::Inspect($file,(!$PreviewOnly))
                if($length -lt 0){$result.Skipped++;continue}
                $result.Count++
                $result.Bytes+=$length
            } catch { $result.Skipped++ }
        }
    }
    return $result
}
