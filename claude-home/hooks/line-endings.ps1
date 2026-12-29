$ErrorActionPreference = 'Stop'

$stateRoot = Join-Path $env:USERPROFILE '.claude\team-setup'
$logPath = Join-Path $stateRoot 'line-endings.log'
$logRotationBytes = 1MB
$maximumFileBytes = 10MB
$gitTimeoutSeconds = 5
$globTimeout = [timespan]::FromSeconds(1)
$editorConfigTimeLimit = [timespan]::FromSeconds(5)
$maximumGlobLength = 1024
$maximumRangeValues = 1000
$safeEndOfLines = @{ '.sh' = 'lf'; '.cmd' = 'crlf'; '.bat' = 'crlf' }

function Write-LineEndingLog {
    param([string]$Level, [string]$Text)

    try {
        New-Item -ItemType Directory -Path $stateRoot -Force | Out-Null
        if ((Test-Path -LiteralPath $logPath) -and (Get-Item -LiteralPath $logPath).Length -gt $logRotationBytes) {
            Move-Item -LiteralPath $logPath -Destination ($logPath + '.1') -Force
        }
        $line = '{0} [{1}] {2}' -f [DateTime]::UtcNow.ToString('o'), $Level, $Text
        Add-Content -LiteralPath $logPath -Value $line -Encoding utf8NoBOM
    } catch {
        return
    }
}

function ConvertTo-GlobRegex {
    param([string]$Glob)

    if ($Glob.Length -gt $maximumGlobLength) { return $null }
    $pathGlob = if ($Glob.Contains('/')) { '/' + ($Glob -replace '^/', '') } else { '/**/' + $Glob }
    $pattern = [System.Text.StringBuilder]::new('\A')
    $openBraces = [System.Collections.Generic.Stack[bool]]::new()
    for ($index = 0; $index -lt $pathGlob.Length; $index++) {
        $character = $pathGlob[$index]
        if ($character -eq '\') {
            if ($index + 1 -ge $pathGlob.Length) { return $null }
            $index++
            [void]$pattern.Append([regex]::Escape([string]$pathGlob[$index]))
        } elseif ($character -eq '/') {
            if ([string]::CompareOrdinal($pathGlob, $index, '/**/', 0, 4) -eq 0) {
                [void]$pattern.Append('(?:/|/.*/)')
                $index += 3
            } else {
                [void]$pattern.Append('/')
            }
        } elseif ($character -eq '*') {
            if ($index + 1 -lt $pathGlob.Length -and $pathGlob[$index + 1] -eq '*') {
                [void]$pattern.Append('.*')
                $index++
            } else {
                [void]$pattern.Append('[^/]*')
            }
        } elseif ($character -eq '?') {
            [void]$pattern.Append('[^/]')
        } elseif ($character -eq '[') {
            $classText = [System.Text.StringBuilder]::new()
            $isClosed = $false
            $isNegated = $index + 1 -lt $pathGlob.Length -and $pathGlob[$index + 1] -eq '!'
            if ($isNegated) { $index++ }
            while (++$index -lt $pathGlob.Length) {
                $member = $pathGlob[$index]
                if ($member -eq ']') { $isClosed = $true; break }
                if ($member -eq '/') { return $null }
                $isEscaped = $member -eq '\'
                if ($isEscaped) {
                    if (++$index -ge $pathGlob.Length) { return $null }
                    $member = $pathGlob[$index]
                    if ($member -eq '/') { return $null }
                }
                if ($member -in '\', '^', '[', ']' -or ($isEscaped -and $member -eq '-')) { [void]$classText.Append('\') }
                [void]$classText.Append($member)
            }
            if (-not $isClosed -or $classText.Length -eq 0) { return $null }
            $negation = if ($isNegated) { '^' } else { '' }
            [void]$pattern.Append('(?!/)[').Append($negation).Append($classText.ToString()).Append(']')
        } elseif ($character -eq '{') {
            $depth = 0
            $closingIndex = -1
            $isList = $false
            for ($scanIndex = $index + 1; $scanIndex -lt $pathGlob.Length; $scanIndex++) {
                $scanned = $pathGlob[$scanIndex]
                if ($scanned -eq '\') {
                    $scanIndex++
                } elseif ($scanned -eq '[') {
                    while (++$scanIndex -lt $pathGlob.Length -and $pathGlob[$scanIndex] -ne ']') {
                        if ($pathGlob[$scanIndex] -eq '\') { $scanIndex++ }
                    }
                } elseif ($scanned -eq '{') {
                    $depth++
                } elseif ($scanned -eq '}') {
                    if ($depth -eq 0) { $closingIndex = $scanIndex; break }
                    $depth--
                } elseif ($scanned -eq ',' -and $depth -eq 0) {
                    $isList = $true
                }
            }
            if ($closingIndex -lt 0) { return $null }
            $innerText = $pathGlob.Substring($index + 1, $closingIndex - $index - 1)
            if (-not $isList -and $innerText -match '^(-?\d+)\.\.(-?\d+)$') {
                if ($innerText -match '\d{10}') { return $null }
                $firstNumber = [long]$Matches[1]
                $lastNumber = [long]$Matches[2]
                if ([Math]::Abs($lastNumber - $firstNumber) -ge $maximumRangeValues) { return $null }
                [void]$pattern.Append('(?:').Append(($firstNumber..$lastNumber) -join '|').Append(')')
                $index = $closingIndex
            } else {
                $openBraces.Push($isList)
                [void]$pattern.Append($(if ($isList) { '(?:' } else { '\{' }))
            }
        } elseif ($character -eq '}') {
            if ($openBraces.Count -eq 0) { return $null }
            [void]$pattern.Append($(if ($openBraces.Pop()) { ')' } else { '\}' }))
        } elseif ($character -eq ',' -and $openBraces.Count -gt 0 -and $openBraces.Peek()) {
            [void]$pattern.Append('|')
        } else {
            [void]$pattern.Append([regex]::Escape([string]$character))
        }
    }
    $patternText = $pattern.Append('\z').ToString()
    try {
        [void][regex]::new($patternText)
    } catch {
        return $null
    }
    return $patternText
}

function Get-EditorConfigEndOfLine {
    param([string]$FilePath)

    $directory = [System.IO.Path]::GetDirectoryName($FilePath)
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    while ($directory) {
        $configPath = Join-Path $directory '.editorconfig'
        if ([System.IO.File]::Exists($configPath)) {
            # A section glob starts with "/" here, so that "/**/" also matches a file beside the .editorconfig.
            $relativePath = '/' + $FilePath.Substring($directory.TrimEnd('\').Length + 1).Replace('\', '/')
            $isRoot = $false
            $isPreamble = $true
            $isReadable = $false
            $isMatch = $false
            $sectionGlob = $null
            $value = $null
            $valueGlob = $null
            foreach ($line in [System.IO.File]::ReadLines($configPath)) {
                if ($stopwatch.Elapsed -gt $editorConfigTimeLimit) { throw [System.TimeoutException]::new() }
                $text = $line.Trim()
                if (-not $text -or $text[0] -in '#', ';') { continue }
                if ($text[0] -eq '[') {
                    $isPreamble = $false
                    $pattern = $null
                    if ($text.EndsWith(']')) {
                        $sectionGlob = $text.Substring(1, $text.Length - 2)
                        $pattern = ConvertTo-GlobRegex -Glob $sectionGlob
                    }
                    $isReadable = $null -ne $pattern
                    $isMatch = $isReadable -and [regex]::IsMatch($relativePath, $pattern, 'None', $globTimeout)
                    continue
                }
                if ($text -notmatch '^([^=]+)=(.*)$') { continue }
                $key = $Matches[1].Trim()
                $propertyValue = $Matches[2].Trim()
                if ($isPreamble) {
                    if ($key -eq 'root') { $isRoot = $propertyValue -eq 'true' }
                } elseif ($key -eq 'end_of_line') {
                    if (-not $isReadable) {
                        $value = 'unknown'
                    } elseif ($isMatch) {
                        $value = $propertyValue.ToLowerInvariant()
                        $valueGlob = $sectionGlob
                    }
                }
            }
            if ($stopwatch.Elapsed -gt $editorConfigTimeLimit) { throw [System.TimeoutException]::new() }
            if ($null -ne $value) {
                if ($value -in 'crlf', 'lf') { return [pscustomobject]@{ Value = $value; Glob = $valueGlob; IsBlocked = $false } }
                return [pscustomobject]@{ Value = $null; Glob = $null; IsBlocked = $value -ne 'unset' }
            }
            if ($isRoot) { break }
        }
        $directory = [System.IO.Path]::GetDirectoryName($directory)
        if ($stopwatch.Elapsed -gt $editorConfigTimeLimit) { throw [System.TimeoutException]::new() }
    }
    return [pscustomobject]@{ Value = $null; Glob = $null; IsBlocked = $false }
}

function Test-IsInGitWorkTree {
    param([string]$Directory, [string]$ScratchpadDirectory)

    $stopDirectory = if ($ScratchpadDirectory -and [System.IO.Path]::IsPathFullyQualified($ScratchpadDirectory)) {
        [System.IO.Path]::GetFullPath($ScratchpadDirectory).TrimEnd('\')
    }
    $currentDirectory = $Directory
    while ($currentDirectory) {
        if ([System.IO.Path]::GetFileName($currentDirectory) -eq '.git') { return $false }
        if (Test-Path -LiteralPath (Join-Path $currentDirectory '.git')) { return $true }
        if ($currentDirectory.TrimEnd('\') -eq $stopDirectory) { return $false }
        $currentDirectory = [System.IO.Path]::GetDirectoryName($currentDirectory)
    }
    return $false
}

function Invoke-ProcessWithTimeout {
    param(
        [string]$FilePath,
        [string[]]$ArgumentList,
        [int]$TimeoutSeconds,
        [hashtable]$Environment = @{},
        [string[]]$RemoveEnvironmentPatterns = @()
    )

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($FilePath)
    foreach ($argument in $ArgumentList) { $startInfo.ArgumentList.Add($argument) }
    foreach ($pattern in $RemoveEnvironmentPatterns) {
        foreach ($variableName in @($startInfo.Environment.Keys)) {
            if ($variableName -like $pattern) { [void]$startInfo.Environment.Remove($variableName) }
        }
    }
    foreach ($variableName in $Environment.Keys) { $startInfo.Environment[$variableName] = $Environment[$variableName] }
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)

    $process = [System.Diagnostics.Process]::Start($startInfo)
    try {
        $process.StandardInput.Close()
        $outputTask = $process.StandardOutput.ReadToEndAsync()
        $errorTask = $process.StandardError.ReadToEndAsync()
        $timedOut = -not $process.WaitForExit($TimeoutSeconds * 1000)
        if ($timedOut) { $process.Kill($true) }
        [void]$process.WaitForExit(5000)
        [void][System.Threading.Tasks.Task]::WaitAll([System.Threading.Tasks.Task[]]@($outputTask, $errorTask), 5000)

        $standardOutput = if ($outputTask.IsCompleted) { $outputTask.Result } else { '' }
        $standardError = if ($errorTask.IsCompleted) { $errorTask.Result } else { '' }
        return [pscustomobject]@{
            ExitCode    = if ($timedOut) { -1 } else { $process.ExitCode }
            TimedOut    = $timedOut
            Output      = $standardOutput
            ErrorOutput = $standardError
        }
    } finally {
        $process.Dispose()
    }
}

function Invoke-Git {
    param([string]$GitPath, [string[]]$GitArguments)

    return Invoke-ProcessWithTimeout -FilePath $GitPath -ArgumentList $GitArguments -TimeoutSeconds $gitTimeoutSeconds -RemoveEnvironmentPatterns 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE' -Environment @{
        GIT_TERMINAL_PROMPT = '0'
        GCM_INTERACTIVE     = 'never'
        GIT_OPTIONAL_LOCKS  = '0'
        GIT_NO_LAZY_FETCH   = '1'
        GIT_ALLOW_PROTOCOL  = 'none'
    }
}

function Write-GitFailureLog {
    param($ProcessResult)

    $reason = if ($ProcessResult.TimedOut) { 'timeout' } else { "exit code $($ProcessResult.ExitCode)" }
    Write-LineEndingLog 'ERROR' "git failed: $reason"
}

function Get-GitEndOfLine {
    param([string]$FilePath, [string]$ScratchpadDirectory)

    $directory = [System.IO.Path]::GetDirectoryName($FilePath)
    if (-not (Test-IsInGitWorkTree -Directory $directory -ScratchpadDirectory $ScratchpadDirectory)) { return }
    $gitCommand = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $gitCommand) {
        Write-LineEndingLog 'ERROR' 'git failed: git not found'
        return
    }

    # The git config of a repository can name a command, so the options and the variables stop each start of one.
    $listResult = Invoke-Git -GitPath $gitCommand.Source -GitArguments '--no-pager', '--literal-pathspecs', '-c', 'core.fsmonitor=false', '-c', 'safe.bareRepository=explicit', '-C', $directory, 'ls-files', '--eol', '-c', '-o', '-z', '--', ([System.IO.Path]::GetFileName($FilePath))
    if ($listResult.TimedOut -or $listResult.ExitCode -ne 0) {
        Write-GitFailureLog -ProcessResult $listResult
        return
    }
    $entries = @($listResult.Output.Split([char]0, [System.StringSplitOptions]::RemoveEmptyEntries))
    if ($entries.Count -ne 1 -or $entries[0] -notmatch '^i/(\S*)\s+w/\S*\s+attr/(.*?)\s*\t') { return }
    $indexEndOfLine = $Matches[1]
    $attributes = @($Matches[2] -split '\s+')
    if ($attributes -contains '-text' -or $indexEndOfLine -in 'mixed', '-text') { return }
    if ($indexEndOfLine -eq 'crlf') { return 'crlf' }
    if ($attributes -contains 'eol=crlf') { return 'crlf' }
    if ($attributes -contains 'eol=lf') { return 'lf' }

    $configResult = Invoke-Git -GitPath $gitCommand.Source -GitArguments '--no-pager', '-c', 'safe.bareRepository=explicit', '-C', $directory, 'config', '--get-regexp', '^core\.(autocrlf|eol)$'
    if ($configResult.TimedOut -or $configResult.ExitCode -notin 0, 1) {
        Write-GitFailureLog -ProcessResult $configResult
        return
    }
    $settings = @{}
    foreach ($line in ($configResult.Output -split '\r?\n' | Where-Object { $_ })) {
        $name, $value = $line.Split(' ', 2)
        $settings[$name] = if ($null -eq $value) { 'true' } else { $value }
    }
    if ($settings['core.autocrlf'] -in 'true', 'yes', 'on', '1') { return 'crlf' }
    if ($settings['core.autocrlf'] -eq 'input') { return 'lf' }
    if (-not ($attributes -contains 'text' -or $attributes -contains 'text=auto')) { return }
    if ($settings['core.eol'] -eq 'lf') { return 'lf' }
    if (-not $settings.ContainsKey('core.eol') -or $settings['core.eol'] -in 'crlf', 'native') { return 'crlf' }
}

try {
    [Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
    $payloadText = [Console]::In.ReadToEnd()
    if ([string]::IsNullOrWhiteSpace($payloadText)) { exit 0 }
    $payload = $payloadText | ConvertFrom-Json
    if (-not $payload -or [string]$payload.tool_name -cne 'Write') { exit 0 }
    $requestedPath = [string]$payload.tool_input.file_path
    if (-not $requestedPath -or -not [System.IO.Path]::IsPathFullyQualified($requestedPath)) { exit 0 }
    $filePath = [System.IO.Path]::GetFullPath($requestedPath)

    $fileInfo = [System.IO.FileInfo]::new($filePath)
    if (-not $fileInfo.Exists -or ($fileInfo.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) { exit 0 }
    if ($fileInfo.Length -eq 0 -or $fileInfo.Length -gt $maximumFileBytes) { exit 0 }
    $originalWriteTime = $fileInfo.LastWriteTimeUtc
    $originalLength = $fileInfo.Length
    $bytes = [System.IO.File]::ReadAllBytes($filePath)
    $hasUtf16Mark = $bytes.Length -ge 2 -and (($bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) -or ($bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF))
    if ($hasUtf16Mark -or [Array]::IndexOf($bytes, [byte]0) -ge 0 -or [Array]::IndexOf($bytes, [byte]10) -lt 0) { exit 0 }

    $editorConfig = Get-EditorConfigEndOfLine -FilePath $filePath
    if ($editorConfig.IsBlocked) { exit 0 }
    $endOfLine = $editorConfig.Value
    if (-not $endOfLine) { $endOfLine = Get-GitEndOfLine -FilePath $filePath -ScratchpadDirectory ([string]$payload.scratchpad_dir) }
    if (-not $endOfLine) { exit 0 }

    $extension = [System.IO.Path]::GetExtension($filePath)
    if ($safeEndOfLines.ContainsKey($extension)) {
        $namePattern = '(?i)(?<![A-Za-z0-9]){0}(?![A-Za-z0-9])' -f $extension.Substring(1)
        $nameGlob = $editorConfig.Glob -replace '\{[^{}]*\}(?=(?:[^/{},]|\{[^{}]*\})*/)', '' -replace '[^/{},]*/', ''
        if ($nameGlob -notmatch $namePattern) { $endOfLine = $safeEndOfLines[$extension] }
    }

    $fileText = [System.Text.Encoding]::Latin1.GetString($bytes)
    $convertedText = if ($endOfLine -eq 'crlf') { $fileText -replace '(?<!\r)\n', "`r`n" } else { $fileText -replace '(?<!\r)\r\n', "`n" }
    if ($convertedText.Length -eq $fileText.Length) { exit 0 }

    $temporaryPath = "$filePath.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [System.IO.File]::WriteAllBytes($temporaryPath, [System.Text.Encoding]::Latin1.GetBytes($convertedText))
        $fileInfo.Refresh()
        if (-not $fileInfo.Exists -or $fileInfo.LastWriteTimeUtc -ne $originalWriteTime -or $fileInfo.Length -ne $originalLength) {
            Write-LineEndingLog 'INFO' "Skipped $filePath because it changed during the conversion"
        } else {
            [System.IO.File]::Move($temporaryPath, $filePath, $true)
            Write-LineEndingLog 'INFO' "Rewrote $filePath as $endOfLine"
        }
    } finally {
        if (Test-Path -LiteralPath $temporaryPath) { Remove-Item -LiteralPath $temporaryPath -Force }
    }
} catch {
    Write-LineEndingLog 'ERROR' "$($_.Exception.GetType().FullName) at line $($_.InvocationInfo.ScriptLineNumber)"
    exit 0
}
exit 0
