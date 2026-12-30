# 同一个脚本由构建器嵌入四种向导，维护管理的后台运行空间也要载入这些函数。
function Invoke-SgExtractor([string]$Tool, [string[]]$Arguments) {
    $messages = & $Tool @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw ("退出码 $LASTEXITCODE " + ($messages -join ' '))
    }
}

# 仅清理本次尝试创建的目录。逐项核对路径，拒绝沿链接递归删除。
function Remove-SgAttempt([string]$Directory) {
    $path = Assert-SgLocalFile $Directory
    foreach ($item in [IO.Directory]::EnumerateFileSystemEntries($path)) {
        $child = Assert-SgLocalFile $item
        if ([IO.Directory]::Exists($child)) { Remove-SgAttempt $child }
        else { [IO.File]::Delete($child) }
    }
    [IO.Directory]::Delete($path, $false)
}

# 解包工具退出后，目录内的文件可能仍被短暂占用。只重试移动，不重新解包。
function Move-SgExtractedPackage([string]$Source, [string]$Destination) {
    # 首次立即尝试，后续六次累计等待 2 秒。等待期间路径和目标都可能变化。
    foreach ($delayMs in 0, 50, 100, 200, 350, 550, 750) {
        if ($delayMs) { Start-Sleep -Milliseconds $delayMs }
        $from = Assert-SgLocalFile $Source
        $to = Assert-SgLocalFile $Destination
        if ([IO.Directory]::Exists($to) -or [IO.File]::Exists($to)) {
            throw "解包目标已存在，已保留原内容。$to"
        }
        try {
            [IO.Directory]::Move($from, $to)
            return
        } catch {
            $cause = $_.Exception.GetBaseException()
            # Windows 移动含打开文件的目录时也可能报拒绝访问（5），另两项为共享和锁冲突。
            if ($cause.HResult -notin 0x80070005, 0x80070020, 0x80070021) { throw }
        }
    }
    throw "解包后移动目录失败，文件可能仍被占用或权限不足，请稍后重试。$($cause.Message)"
}

function Expand-SgArchive([string]$Archive, [string]$Target, [string]$SevenR, [bool]$SkipCef) {
    $ErrorActionPreference = 'Stop'
    $failures = @()
    $pkg = Join-Path $Target 'pkg'
    # 部分 Windows 的 tar.exe 存在但不能解码 BCJ + LZMA2。保留 R4 的工具顺序。
    foreach ($name in '7zr.exe', 'tar.exe') {
        $useSeven = $name -eq '7zr.exe'
        $tool = if ($useSeven) { $SevenR } else { Join-Path $env:SystemRoot 'System32\tar.exe' }
        if (!$tool -or ![IO.File]::Exists($tool)) {
            $failures += "$name 未找到"
            continue
        }

        # 两个工具绝不能共用部分解压的文件。成功后仅将 pkg 移入最终目录。
        $attempt = Join-Path $Target ([IO.Path]::GetRandomFileName())
        [void](New-Item -ItemType Directory -Path $attempt -ErrorAction Stop)
        $lock = $null
        try {
            if ($useSeven) {
                # 从核验到进程退出保持只读锁。校验异常意味着包不可信，不能用 tar 掩盖。
                $lock = [IO.File]::OpenRead((Assert-SgLocalFile $tool))
                $expectedHash = '__EXTRACTOR_SHA256__'
                if ((Get-SgDigest $tool) -cne $expectedHash) { throw '内置 7zr.exe 校验失败，请重新获取完整安装包。' }
                $arguments = @('x', $Archive, "-o$attempt", '-y', '-bso0', '-bsp0')
                if ($SkipCef) { $arguments += '-x!pkg\CEFRuntime' }
            } else {
                $arguments = @('-xf', $Archive)
                if ($SkipCef) { $arguments += '--exclude=pkg/CEFRuntime' }
                $arguments += @('-C', $attempt)
            }
            try {
                Invoke-SgExtractor $tool $arguments
            } catch {
                $failures += "$name $($_.Exception.Message)"
                continue
            }
            $source = Assert-SgLocalFile (Join-Path $attempt 'pkg')
            if (![IO.Directory]::Exists($source)) {
                $failures += "$name 未生成 pkg 目录"
                continue
            }
            Move-SgExtractedPackage $source $pkg
            return $pkg
        } finally {
            if ($lock) { $lock.Dispose() }
            try { Remove-SgAttempt $attempt } catch { Write-Warning $_.Exception.Message }
        }
    }
    throw ('解包失败，' + ($failures -join ' / '))
}
