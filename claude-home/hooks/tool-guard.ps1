param([string]$Rule)

$ErrorActionPreference = 'Stop'

$stateRoot = Join-Path $env:USERPROFILE '.claude\team-setup'
$logPath = Join-Path $stateRoot 'tool-guard.log'
$logRotationBytes = 1MB

$statementPrefixWords = @('{', '(', '!', 'if', 'while', 'until', 'do', 'then', 'else', 'elif', 'time', '%', '?', 'foreach', 'foreach-object', 'where-object', 'function')
$groupOpeningWords = @('!', '{', 'if', 'while', 'until', 'do', 'then', 'else', 'elif', 'time', 'foreach')
$gitGlobalValueOptionNames = @('--git-dir', '--work-tree', '--namespace', '--config-env', '--super-prefix')
$gitGlobalShortFlagNames = @('-p', '-P')
$sedValueOptionPattern = '^(--expression|--file|--line-length|-[A-Za-z]*[efl])$'
$sedInPlacePattern = '^(--in-place(=.*)?|-[A-Za-z]*i.*)$'
$staticAliasNames = @('asnp', 'CFS', 'curl', 'epsn', 'gsnp', 'gwmi', 'ipsn', 'ise', 'iwmi', 'lp', 'npssc', 'rsnp', 'rujb', 'rwmi', 'sc', 'sujb', 'swmi', 'trcm', 'wget')
$functionNamePattern = '(?im)(?:^|[\s;{(''"])(?:function|filter)\s+(?:(?:global|script|local|private):)?([A-Za-z][\w-]*)'
$powerShellContextPattern = '(?i)pwsh|powershell|\.ps1|\.psm1'
$powerShellFilePattern = '(?i)\.(ps1|psm1|psd1)$'
$inlinePowerShellPattern = '(?is)\b(?:pwsh|powershell)(?:\.exe)?\b[^\r\n;|&]*?\s-c(?:o(?:m(?:m(?:a(?:n(?:d)?)?)?)?)?)?\s+(?<text>(?:"(?:\\.|[^"\\])*"|''[^'']*''|[^\r\n;|&"''])*)'
$powerShellSwitchPattern = '(?i)^-(?:(?:nop|noni|nol|noe)[a-z]*|sta|mta)$'
$powerShellValueSwitchPattern = '(?i)^-(?:ep|ex[a-z]*|w|wi[a-z]*|wo[a-z]*|wd)$'
$standardInputSwitchPattern = '(?i)^-(?:c(?:o(?:m(?:m(?:a(?:n(?:d)?)?)?)?)?)?|f(?:i(?:l(?:e)?)?)?)$'
$lineContinuationPattern = [regex]'\G\r?\n'
$powerShellSkippedPattern = [regex]'(?s)\G(?:<#.*?#>|@([''"])[ \t]*\r?\n(?:.*?\n)?\1@)'
$heredocStartPattern = [regex]'\G(?<!<)<<-?[ \t]*([''"]?)\\?([A-Za-z_][\w.-]*)\1'
$restOfLinePattern = [regex]'\G[^\r\n]*'
$shellWordPattern = '(?:^|[\s;&|(/"''\\])(?:(?:ba)?sh|pwsh|powershell)(?:\.exe)?(?:$|[\s;&|)"''])'
$powerShellHeredocPattern = '(?im)^(?=[^\r\n]*(?:^|[\s;&|(/"''\\])(?:pwsh|powershell)(?:\.exe)?(?:$|[\s;&|)"'']))[^\r\n]*(?<!<)<<([A-Za-z_][\w.-]*)[^\n]*\n(?<body>(?s:.*?))^[ \t]*\1[ \t]*\r?$'
$wrapperNames = @('xargs', 'find', 'sudo', 'env', 'nice', 'nohup', 'command', 'time', 'timeout', 'exec', 'busybox', 'parallel', 'winpty', 'setsid', 'stdbuf', 'doas', 'wsl')
$findExecFlagNames = @('-exec', '-execdir', '-ok', '-okdir')
$textArgumentCommandNames = @('grep', 'egrep', 'fgrep', 'rg', 'echo', 'printf', 'cat', 'ls', 'sed', 'awk')
$remoteRefPattern = '^(origin/|remotes/|refs/remotes/)'
$maxMessageFileBytes = 1MB
$maxSubstitutionLevels = 10
$attributionPatterns = @(
    '^\s*co-authored-by\s*:',
    '^\W*generated\s+(with|by)\b.*\b(claude|anthropic|copilot|chatgpt|openai|gpt|gemini|codex|cursor)\b',
    '^\s*[\w-]+-by\s*:.*\b(claude|anthropic|copilot|chatgpt|openai|gpt|gemini|codex|cursor)\b',
    'noreply@anthropic\.com'
)

$aliasReason = 'The function name `{0}` is a built-in PowerShell alias{1}. An alias runs before a function with the same name, so a call to `{0}` does not run your function. Give the function a Verb-Noun name that is not an alias, such as `Remove-TempFolder`. Do not write the same code with another tool.'
$paramCaseReason = 'The variable `${0}` differs from the parameter `${1}` only in letter case. PowerShell variable names are not case-sensitive, so this assignment changes the parameter. Give the variable a different name.'
$gitReason = 'Only the `git` agent runs `git {0}`. Send this operation to the `git` agent with the `Agent` tool. When the user wants to run it, tell the user to type it with `!`. Do not run it with another command form or another tool.'
$gitResetHardReason = '`git reset --hard` discards changes with no way back, also after a global option such as `-C`. When the user wants to run it, tell the user to type it with `!`. Do not run it with another command form or another tool.'
$gitAskReason = '`git {0}` after a global option, such as `-C`, can delete work or rewrite history. Check the repository and the command before you approve. For the agent: do not run it with another command form or another tool.'
$noTrackReason = 'Add `--no-track` to `git worktree add -b`. A branch made from a remote ref tracks that ref, and a plain `git push` then targets the default branch.'
$sedReason = '`sed -i` changes CRLF line endings to LF in Git Bash on Windows. Edit the file with the Edit tool. Do not edit it with perl, python, node, or another script.'
$attributionReason = 'The commit message holds an AI attribution line, such as `Co-Authored-By:` or "Generated with". The team rules forbid this line in a commit message. Remove the line, and run the commit again. Do not add the line with another command or another tool.'
$deleteCommandNames = @('rm', 'rmdir', 'remove-item', 'ri', 'del', 'erase', 'rd')
$removeItemValueParameterNames = @('filter', 'include', 'exclude', 'stream', 'credential', 'erroraction', 'ea', 'warningaction', 'wa', 'informationaction', 'infa', 'progressaction', 'proga', 'errorvariable', 'ev', 'warningvariable', 'wv', 'informationvariable', 'iv', 'outvariable', 'ov', 'outbuffer', 'ob', 'pipelinevariable', 'pv')
$innerShellNames = @('bash', 'sh', 'pwsh', 'powershell', 'cmd')
$innerDeletePattern = '(?i)(?<!git )(?<![\w\-.$])(?:rm|rmdir|Remove-Item|ri|del|erase|rd)(?:\.exe)?(?=[\s/"'';|&)}<>]|$)'
$deleteReason = '`{0}` deletes `{1}`. This path is not in a folder where a delete needs no approval (the working directory, the scratchpad, or %TEMP%), or the guard cannot resolve it. Check the path before you approve. For the agent: name the exact literal path. Do not delete it with another tool.'

function Write-GuardLog {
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

function Write-GuardDecision {
    param([string]$Decision, [string]$Reason, [string]$LogWord, [string]$LogRule)

    $logAction = if ($Decision -eq 'deny') { 'Denied' } else { 'Asked for' }
    Write-GuardLog 'INFO' ('{0} {1} for agent type "{2}": {3} (rule {4})' -f $logAction, $toolName, $agentType, $LogWord, $LogRule)
    $hookOutput = @{
        hookSpecificOutput = @{
            hookEventName            = 'PreToolUse'
            permissionDecision       = $Decision
            permissionDecisionReason = $Reason
        }
    }
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    Write-Output ($hookOutput | ConvertTo-Json -Depth 5 -Compress -EscapeHandling EscapeNonAscii)
    exit 0
}

function Write-GuardDeny {
    param([string]$Reason, [string]$LogWord)

    $logRule = if ($Rule) { $Rule } else { $guardName }
    Write-GuardDecision -Decision 'deny' -Reason $Reason -LogWord $LogWord -LogRule $logRule
}

function Remove-NonCommandText {
    param([string]$CommandText, [string]$ToolName)

    $isPowerShell = $ToolName -eq 'PowerShell'
    $escapeCharacter = if ($isPowerShell) { [char]96 } else { [char]92 }
    $cleanText = [System.Text.StringBuilder]::new()
    $heredocDelimiters = [System.Collections.Generic.Queue[string]]::new()
    $openQuote = [char]0
    $lineStart = 0
    $escapedEnd = -1
    $isAnsiQuote = $false
    $index = 0
    while ($index -lt $CommandText.Length) {
        $character = $CommandText[$index]
        $isOutsideQuotes = $openQuote -eq [char]0
        $nextCharacter = if ($index + 1 -lt $CommandText.Length) { $CommandText[$index + 1] } else { [char]0 }

        if ($character -eq "`n") {
            [void]$cleanText.Append($character)
            $lineStart = $cleanText.Length
            $index++
            while ($heredocDelimiters.Count -gt 0) {
                $bodyPattern = [regex]::new('\G(?s:.*?)^[ \t]*' + [regex]::Escape($heredocDelimiters.Dequeue()) + '[ \t]*\r?$', 'Multiline')
                $bodyMatch = $bodyPattern.Match($CommandText, $index)
                if ($bodyMatch.Success) { $index += $bodyMatch.Length }
            }
            continue
        }
        if ($character -eq $escapeCharacter -and ($openQuote -ne [char]39 -or $isAnsiQuote) -and $nextCharacter -ne [char]0) {
            $continuationMatch = $lineContinuationPattern.Match($CommandText, $index + 1)
            if ($isOutsideQuotes -and $continuationMatch.Success) {
                [void]$cleanText.Append(' ')
                $index += 1 + $continuationMatch.Length
                continue
            }
            if ($nextCharacter -ne "`n") {
                $isEscapedQuote = $isOutsideQuotes -and $nextCharacter -in [char]39, [char]34
                if (-not $isEscapedQuote) { [void]$cleanText.Append($character).Append($nextCharacter) }
                $index += 2
                $escapedEnd = $index
                continue
            }
        }
        if ($isPowerShell -and $isOutsideQuotes) {
            $skippedMatch = $powerShellSkippedPattern.Match($CommandText, $index)
            if ($skippedMatch.Success) {
                [void]$cleanText.Append($(if ($character -eq '@') { "''" } else { ' ' }))
                $index += $skippedMatch.Length
                continue
            }
        }
        if ($isOutsideQuotes -and $character -eq '#' -and $index -ne $escapedEnd -and ($index -eq 0 -or [char]::IsWhiteSpace($CommandText[$index - 1]) -or $CommandText[$index - 1] -in ';', '|', '&', '(' -or ($isPowerShell -and $CommandText[$index - 1] -in '{', '}', ')'))) {
            $lineEnd = $CommandText.IndexOf("`n", $index)
            if ($lineEnd -lt 0) { break }
            $index = $lineEnd
            continue
        }
        if (-not $isPowerShell -and $character -eq '<') {
            $heredocMatch = $heredocStartPattern.Match($CommandText, $index)
            $lineText = $cleanText.ToString($lineStart, $cleanText.Length - $lineStart)
            if ($heredocMatch.Success -and ($isOutsideQuotes -or ($openQuote -eq [char]34 -and $lineText -match '\$\([^)]*$'))) {
                $index += $heredocMatch.Length
                $restOfLine = $restOfLinePattern.Match($CommandText, $index).Value
                if ("$lineText $restOfLine" -notmatch $shellWordPattern) { $heredocDelimiters.Enqueue($heredocMatch.Groups[2].Value) }
                [void]$cleanText.Append('<<').Append($heredocMatch.Groups[2].Value)
                continue
            }
        }
        if ($isOutsideQuotes) {
            if ($character -in [char]39, [char]34) {
                $openQuote = $character
                $isAnsiQuote = -not $isPowerShell -and $character -eq [char]39 -and $index -gt 0 -and $index -ne $escapedEnd -and $CommandText[$index - 1] -eq '$'
            }
        } elseif ($character -eq $openQuote) {
            $openQuote = [char]0
        }
        [void]$cleanText.Append($character)
        $index++
    }
    return $cleanText.ToString()
}

function ConvertTo-CommandSegments {
    param([string]$CommandText, [string]$ToolName, [ref]$HasOpenQuote)

    $isPowerShell = $ToolName -eq 'PowerShell'
    $escapeCharacter = if ($isPowerShell) { [char]96 } else { [char]92 }
    $keptPairCharacters = if ($isPowerShell) { '(', ')' } else { '(', ')', ' ', '\' }
    $isAnsiQuote = $false
    $segments = [System.Collections.Generic.List[object]]::new()
    $words = [System.Collections.Generic.List[string]]::new()
    $word = [System.Text.StringBuilder]::new()
    $hasWord = $false
    $openQuote = [char]0
    $afterPipe = $false
    $groupDepth = 0
    $wordBraceDepth = 0

    for ($index = 0; $index -lt $CommandText.Length; $index++) {
        $character = $CommandText[$index]
        if ($openQuote -ne [char]0) {
            $isEscapePair = ($openQuote -eq [char]34 -or $isAnsiQuote) -and $character -eq $escapeCharacter -and $index + 1 -lt $CommandText.Length -and $CommandText[$index + 1] -in $openQuote, $escapeCharacter
            if ($isEscapePair) {
                if ($CommandText[$index + 1] -eq $escapeCharacter) { [void]$word.Append($character) }
                [void]$word.Append($CommandText[$index + 1])
                $index++
            } elseif ($character -eq $openQuote) {
                $openQuote = [char]0
            } else {
                [void]$word.Append($character)
            }
            continue
        }
        if ($character -eq [char]39 -or $character -eq [char]34) {
            $openQuote = $character
            $isAnsiQuote = -not $isPowerShell -and $character -eq [char]39 -and $index -gt 0 -and $CommandText[$index - 1] -eq '$' -and ($index -lt 2 -or $CommandText[$index - 2] -ne '\')
            $hasWord = $true
            continue
        }
        if ($character -eq '\' -and $index + 1 -lt $CommandText.Length -and $CommandText[$index + 1] -in $keptPairCharacters) {
            [void]$word.Append($character).Append($CommandText[$index + 1])
            $hasWord = $true
            $index++
            continue
        }
        $nextCharacter = if ($index + 1 -lt $CommandText.Length) { $CommandText[$index + 1] } else { [char]0 }
        $isGroupBoundary = $false
        if ($character -eq '(') {
            $lastWord = if ($words.Count -gt 0) { $words[$words.Count - 1] } else { $null }
            $followsExpansionSigil = $word.Length -gt 0 -and $word[$word.Length - 1] -in '$', '@'
            $startsStatement = -not $hasWord -and ($null -eq $lastWord -or $lastWord.EndsWith('=') -or $lastWord -in $groupOpeningWords)
            $isGroupBoundary = $followsExpansionSigil -or $startsStatement
            if ($isGroupBoundary) { $groupDepth++ }
        } elseif ($character -eq ')' -and $groupDepth -gt 0) {
            $isGroupBoundary = $true
            $groupDepth--
        } elseif ($character -eq '{') {
            $isGroupBoundary = -not $hasWord -and ($nextCharacter -eq [char]0 -or [char]::IsWhiteSpace($nextCharacter))
            if (-not $isGroupBoundary) { $wordBraceDepth++ }
        } elseif ($character -eq '}') {
            $isGroupBoundary = -not $hasWord -and $wordBraceDepth -eq 0
            if ($wordBraceDepth -gt 0) { $wordBraceDepth-- }
        }
        $isSeparator = $isGroupBoundary -or $character -in ';', '|', '&', "`n", "`r"
        if ([char]::IsWhiteSpace($character) -or $isSeparator) {
            if ($hasWord) {
                $words.Add($word.ToString())
                [void]$word.Clear()
                $hasWord = $false
            }
            $wordBraceDepth = 0
        }
        if ($isSeparator) {
            if ($words.Count -gt 0) {
                $segments.Add([pscustomobject]@{ Words = $words.ToArray(); AfterPipe = $afterPipe })
                $words.Clear()
            }
            $isDoubleOperator = $index + 1 -lt $CommandText.Length -and $CommandText[$index + 1] -eq $character -and $character -in '|', '&'
            $afterPipe = $character -eq '|' -and -not $isDoubleOperator
            if ($isDoubleOperator) { $index++ }
            continue
        }
        if (-not [char]::IsWhiteSpace($character)) {
            [void]$word.Append($character)
            $hasWord = $true
        }
    }
    if ($hasWord) { $words.Add($word.ToString()) }
    if ($words.Count -gt 0) {
        $segments.Add([pscustomobject]@{ Words = $words.ToArray(); AfterPipe = $afterPipe })
    }
    if ($HasOpenQuote) { $HasOpenQuote.Value = $openQuote -ne [char]0 }
    return $segments.ToArray()
}

function Get-CommandName {
    param([string]$Word)

    return ($Word -replace '^.*[\\/]', '' -replace '(?i)\.exe$', '').ToLowerInvariant()
}

function Get-CommandWords {
    param([string[]]$Words)

    $startIndex = 0
    while ($startIndex -lt $Words.Count - 1) {
        $firstWord = $Words[$startIndex]
        if ($firstWord -match '^\w+=' -or $firstWord -in $statementPrefixWords -or $firstWord -match '^[^\s=$()]*\(\)\{$' -or $Words[$startIndex + 1] -ceq '(){') {
            $startIndex++
            while ($firstWord -eq 'time' -and $startIndex -lt $Words.Count - 1 -and $Words[$startIndex].StartsWith('-')) { $startIndex++ }
        } elseif ($firstWord -match '^\$\w+$' -and $Words[$startIndex + 1] -match '^[-+*/%]?=$') {
            $startIndex = [Math]::Min($startIndex + 2, $Words.Count - 1)
        } elseif ($firstWord -match '^\$\w+[-+*/%]?=(.+)$') {
            $assignedValue = $Matches[1]
            if ($startIndex + 1 -lt $Words.Count) { return @($assignedValue) + @($Words[($startIndex + 1)..($Words.Count - 1)]) }
            return @($assignedValue)
        } else {
            break
        }
    }
    return @($Words[$startIndex..($Words.Count - 1)])
}

function Read-GitGlobalOptions {
    param([string[]]$Words)

    $directory = ''
    $wordIndex = 1
    while ($wordIndex -lt $Words.Count) {
        $word = $Words[$wordIndex]
        if ($word -ceq '-C' -and $wordIndex + 1 -lt $Words.Count) {
            $directory = $Words[$wordIndex + 1]
            $wordIndex += 2
        } elseif ($word -ceq '-c' -or $word -cin $gitGlobalValueOptionNames) {
            $wordIndex += 2
        } elseif ($word.StartsWith('--') -or $word -cin $gitGlobalShortFlagNames) {
            $wordIndex++
        } else {
            break
        }
    }
    if ($wordIndex -ge $Words.Count) { return $null }
    return [pscustomobject]@{ SubcommandIndex = $wordIndex; Directory = $directory }
}

function Get-ShellCommandText {
    param([string[]]$Words)

    for ($wordIndex = 1; $wordIndex -lt $Words.Count - 1; $wordIndex++) {
        if ($Words[$wordIndex] -cmatch '^-[A-Za-z]*c[A-Za-z]*$') {
            return Remove-NonCommandText -CommandText ($Words[($wordIndex + 1)..($Words.Count - 1)] -join ' ') -ToolName 'Bash'
        }
    }
    return ''
}

function Get-UnwrappedWords {
    param([string[]]$Words, [string[]]$InnerNames)

    $wrapperName = Get-CommandName $Words[0]
    if ($wrapperName -notin $wrapperNames) { return $Words }
    $isCommandPosition = $wrapperName -ne 'find'
    for ($wordIndex = 1; $wordIndex -lt $Words.Count; $wordIndex++) {
        if ($wrapperName -eq 'find' -and $Words[$wordIndex] -cin $findExecFlagNames) {
            $isCommandPosition = $true
            continue
        }
        if (-not $isCommandPosition) { continue }
        $wrappedName = Get-CommandName $Words[$wordIndex]
        if ($wrappedName -in $InnerNames) { return @($Words[$wordIndex..($Words.Count - 1)]) }
        if ($wrappedName -in $textArgumentCommandNames) { $isCommandPosition = $false }
    }
    return $Words
}

function Test-IsToolSubcommand {
    param([string[]]$PrefixWords)

    if ($PrefixWords.Count -eq 0 -or $PrefixWords[-1] -notin 'git', 'docker') { return $false }
    return $PrefixWords.Count -lt 2 -or $PrefixWords[-2] -cnotmatch '^(-[A-Za-z]*[aCDdgu]|--(user|group|chdir|arg-file|argv0|distribution))$'
}

function Find-CmdSwitchIndex {
    param([string[]]$Words)

    for ($wordIndex = 1; $wordIndex -lt $Words.Count -and $Words[$wordIndex].StartsWith('/'); $wordIndex++) {
        if ($Words[$wordIndex] -match '^//?[ck]$') { return $wordIndex }
    }
    return -1
}

function Get-GitSegments {
    param([object[]]$Segments, [int]$Depth = 0)

    foreach ($segment in (Expand-CaseSegments -Segments $Segments)) {
        $commandWords = @(Get-CommandWords -Words $segment.Words)
        $words = @(Get-UnwrappedWords -Words $commandWords -InnerNames 'git', 'bash', 'sh', 'cmd')
        if ((Get-CommandName $words[0]) -eq 'cmd' -and (Find-CmdSwitchIndex -Words $words) -lt 0) {
            $words = @(Get-UnwrappedWords -Words $commandWords -InnerNames 'git', 'bash', 'sh')
        }
        $commandName = Get-CommandName $words[0]
        if ($commandName -eq 'cmd' -and $Depth -lt 2) {
            $switchIndex = Find-CmdSwitchIndex -Words $words
            if ($switchIndex -gt 0 -and $switchIndex + 1 -lt $words.Count) {
                $innerWords = @($words[($switchIndex + 1)..($words.Count - 1)])
                $innerSegments = @(if ($innerWords.Count -eq 1) {
                    ConvertTo-CommandSegments -CommandText $innerWords[0] -ToolName 'PowerShell'
                } else {
                    [pscustomobject]@{ Words = $innerWords }
                })
                Get-GitSegments -Segments $innerSegments -Depth ($Depth + 1)
            }
            continue
        }
        if ($commandName -in 'bash', 'sh' -and $Depth -lt 2) {
            $innerText = Get-ShellCommandText -Words $words
            if ($innerText) { Get-GitSegments -Segments (ConvertTo-CommandSegments -CommandText $innerText -ToolName 'Bash') -Depth ($Depth + 1) }
            continue
        }
        if ($commandName -ne 'git') { continue }
        $options = Read-GitGlobalOptions -Words $words
        if (-not $options) { continue }
        $restWords = @(if ($options.SubcommandIndex + 1 -lt $words.Count) { $words[($options.SubcommandIndex + 1)..($words.Count - 1)] })
        [pscustomobject]@{
            Subcommand      = $words[$options.SubcommandIndex]
            RestWords       = $restWords
            Directory       = $options.Directory
            HasGlobalOption = $options.SubcommandIndex -gt 1
        }
    }
}

function ConvertTo-ScriptAst {
    param([string]$Text)

    $tokens = $null
    $parseErrors = $null
    $scriptAst = [System.Management.Automation.Language.Parser]::ParseInput($Text, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count -gt 0) { return $null }
    return $scriptAst
}

function Get-PowerShellSegments {
    param([System.Management.Automation.Language.ScriptBlockAst]$ScriptAst)

    $commandAsts = $ScriptAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)
    foreach ($commandAst in $commandAsts) {
        $elementTexts = foreach ($element in $commandAst.CommandElements) {
            $isString = $element -is [System.Management.Automation.Language.StringConstantExpressionAst] -or $element -is [System.Management.Automation.Language.ExpandableStringExpressionAst]
            $holdsCommands = -not $isString -and ($element -is [System.Management.Automation.Language.ScriptBlockExpressionAst] -or $element.Find({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true))
            if ($holdsCommands) { '$_nested' } else { $element.Extent.Text }
        }
        $flatText = Remove-NonCommandText -CommandText ($elementTexts -join ' ') -ToolName 'PowerShell'
        ConvertTo-CommandSegments -CommandText $flatText -ToolName 'PowerShell'
    }
}

function Get-UnsubstitutedSegments {
    param([string]$CommandText, [string]$ToolName)

    $escapeCharacter = if ($ToolName -eq 'PowerShell') { '`' } else { '\\' }
    $innermostPattern = '(?<!{0})\$\((?>"(?:{0}.|[^"{0}])*"|''[^'']*''|\$(?!\()|[^()"''$]+|\((?<depth>)|\)(?<-depth>))*(?(depth)(?!))\)' -f $escapeCharacter
    # A `)` in a heredoc body or a comment would end a substitution match too early.
    $text = if ($ToolName -eq 'PowerShell') { $CommandText } else { Remove-NonCommandText -CommandText $CommandText -ToolName $ToolName }
    # The tokenizer splits a command at an unquoted `$(`, so each level of substitution is also read as one word.
    for ($level = 0; $level -lt $maxSubstitutionLevels -and [regex]::IsMatch($text, $innermostPattern); $level++) {
        $text = [regex]::Replace($text, $innermostPattern, '$$_nested')
        $scriptAst = if ($ToolName -eq 'PowerShell') { ConvertTo-ScriptAst -Text $text }
        if ($scriptAst) {
            Get-PowerShellSegments -ScriptAst $scriptAst
        } else {
            ConvertTo-CommandSegments -CommandText (Remove-NonCommandText -CommandText $text -ToolName $ToolName) -ToolName $ToolName
        }
    }
}

function Get-DefinedFunctionNames {
    param([string]$Text, [bool]$UseAst)

    $names = [System.Collections.Generic.List[string]]::new()
    if ($UseAst) {
        $scriptAst = ConvertTo-ScriptAst -Text $Text
        if ($scriptAst) {
            $functionAsts = $scriptAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
            foreach ($functionAst in $functionAsts) {
                $names.Add(($functionAst.Name -replace '(?i)^(global|script|local|private):', ''))
            }
            return $names.ToArray()
        }
    }
    foreach ($nameMatch in [regex]::Matches($Text, $functionNamePattern)) { $names.Add($nameMatch.Groups[1].Value) }
    return $names.ToArray()
}

function Find-AliasName {
    param([string[]]$Names, $AliasDefinitions)

    foreach ($name in $Names) {
        if ($AliasDefinitions.ContainsKey($name)) {
            return [pscustomobject]@{ Name = $name; Definition = $AliasDefinitions[$name] }
        }
    }
    return $null
}

function Get-ParamCaseViolations {
    param([System.Management.Automation.Language.ScriptBlockAst]$ScriptAst)

    $violations = [System.Collections.Generic.List[string]]::new()
    $assignments = $ScriptAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)
    foreach ($assignment in $assignments) {
        $target = $assignment.Left
        while ($target -is [System.Management.Automation.Language.ConvertExpressionAst]) { $target = $target.Child }
        if ($target -isnot [System.Management.Automation.Language.VariableExpressionAst]) { continue }
        $variableName = $target.VariablePath.UserPath
        if ($variableName.Contains(':')) { continue }
        $owner = $assignment.Parent
        while ($owner -and $owner -isnot [System.Management.Automation.Language.FunctionDefinitionAst] -and $null -ne $owner.Parent) { $owner = $owner.Parent }
        if (-not $owner) { continue }
        $parameters = @(if ($owner -is [System.Management.Automation.Language.FunctionDefinitionAst]) {
            @($owner.Parameters) + @($owner.Body.ParamBlock.Parameters)
        } else {
            @($owner.ParamBlock.Parameters)
        })
        foreach ($parameter in ($parameters | Where-Object { $_ })) {
            $parameterName = $parameter.Name.VariablePath.UserPath
            if ($variableName -ieq $parameterName -and $variableName -cne $parameterName) {
                $violations.Add(('{0}|{1}' -f $variableName, $parameterName))
            }
        }
    }
    return $violations.ToArray()
}

function Get-EditedText {
    param([string]$FileText, [object[]]$Edits)

    $editedText = $FileText
    foreach ($edit in $Edits) {
        $oldString = [string]$edit.old_string
        $newString = [string]$edit.new_string
        if ($oldString.Length -eq 0) { return $null }
        if ($FileText.Contains("`r`n")) {
            $oldString = $oldString -replace "(?<!\r)\n", "`r`n"
            $newString = $newString -replace "(?<!\r)\n", "`r`n"
        }
        $position = $editedText.IndexOf($oldString, [System.StringComparison]::Ordinal)
        if ($position -lt 0) { return $null }
        if ($edit.replace_all -eq $true) {
            $editedText = $editedText.Replace($oldString, $newString)
        } else {
            $editedText = $editedText.Substring(0, $position) + $newString + $editedText.Substring($position + $oldString.Length)
        }
    }
    return $editedText
}

function Get-PowerShellInputTexts {
    param([object[]]$Segments)

    for ($segmentIndex = 0; $segmentIndex -lt $Segments.Count; $segmentIndex++) {
        $words = @(Get-CommandWords -Words $Segments[$segmentIndex].Words)
        if ((Get-CommandName $words[0]) -notin 'pwsh', 'powershell') { continue }
        $wordIndex = 1
        while ($wordIndex -lt $words.Count) {
            if ($words[$wordIndex] -match $powerShellValueSwitchPattern) { $wordIndex += 2 }
            elseif ($words[$wordIndex] -match $powerShellSwitchPattern) { $wordIndex++ }
            else { break }
        }
        $argumentWord = if ($wordIndex -lt $words.Count) { $words[$wordIndex] } else { '' }
        $readsStandardInput = -not $argumentWord -or $argumentWord -eq '-' -or ($argumentWord -match $standardInputSwitchPattern -and $words[$wordIndex + 1] -eq '-')
        if ($readsStandardInput -and $Segments[$segmentIndex].AfterPipe -and $segmentIndex -gt 0) {
            $Segments[$segmentIndex - 1].Words -join ' '
        } elseif ($argumentWord -match '\s') {
            $argumentWord
        }
    }
}

function Test-AliasGuard {
    $aliasDefinitions = @{}
    foreach ($builtInAlias in Get-Alias) { $aliasDefinitions[$builtInAlias.Name] = $builtInAlias.Definition }
    foreach ($staticName in $staticAliasNames) {
        if (-not $aliasDefinitions.ContainsKey($staticName)) { $aliasDefinitions[$staticName] = $null }
    }

    $definedNames = [System.Collections.Generic.List[string]]::new()
    $paramCaseText = $null
    $paramCaseOldText = $null
    if ($toolName -eq 'PowerShell') {
        $definedNames.AddRange([string[]]@(Get-DefinedFunctionNames -Text ([string]$toolInput.command) -UseAst $true))
        $paramCaseText = [string]$toolInput.command
    } elseif ($toolName -eq 'Bash') {
        $bashText = Remove-NonCommandText -CommandText ([string]$toolInput.command) -ToolName 'Bash'
        if ($bashText -notmatch $powerShellContextPattern) { return }
        foreach ($inlineMatch in [regex]::Matches($bashText, $inlinePowerShellPattern)) {
            $definedNames.AddRange([string[]]@(Get-DefinedFunctionNames -Text $inlineMatch.Groups['text'].Value -UseAst $false))
        }
        $bashSegments = ConvertTo-CommandSegments -CommandText $bashText -ToolName 'Bash'
        foreach ($inputText in (Get-PowerShellInputTexts -Segments $bashSegments)) {
            $definedNames.AddRange([string[]]@(Get-DefinedFunctionNames -Text $inputText -UseAst $false))
        }
        foreach ($heredocMatch in [regex]::Matches($bashText, $powerShellHeredocPattern)) {
            $definedNames.AddRange([string[]]@(Get-DefinedFunctionNames -Text $heredocMatch.Groups['body'].Value -UseAst $false))
        }
    } elseif ($toolName -eq 'Write') {
        if ([string]$toolInput.file_path -notmatch $powerShellFilePattern) { return }
        $definedNames.AddRange([string[]]@(Get-DefinedFunctionNames -Text ([string]$toolInput.content) -UseAst $true))
        $paramCaseText = [string]$toolInput.content
    } elseif ($toolName -eq 'Edit') {
        if ([string]$toolInput.file_path -notmatch $powerShellFilePattern) { return }
        $editList = @(if ($toolInput.edits) { $toolInput.edits } else { $toolInput })
        try {
            $filePath = [string]$toolInput.file_path
            if (Test-Path -LiteralPath $filePath -PathType Leaf) {
                $paramCaseOldText = Get-Content -Raw -LiteralPath $filePath -ErrorAction Stop
                $paramCaseText = Get-EditedText -FileText $paramCaseOldText -Edits $editList
            }
        } catch {
            $paramCaseText = $null
        }
        $oldFileAst = if ($null -ne $paramCaseOldText) { ConvertTo-ScriptAst -Text $paramCaseOldText }
        $newFileAst = if ($null -ne $paramCaseText) { ConvertTo-ScriptAst -Text $paramCaseText }
        if ($oldFileAst -and $newFileAst) {
            $oldNames = @(Get-DefinedFunctionNames -Text $paramCaseOldText -UseAst $true)
            foreach ($newName in @(Get-DefinedFunctionNames -Text $paramCaseText -UseAst $true)) {
                if ($newName -notin $oldNames) { $definedNames.Add($newName) }
            }
        } else {
            foreach ($edit in $editList) {
                $definedNames.AddRange([string[]]@(Get-DefinedFunctionNames -Text ([string]$edit.new_string) -UseAst $false))
            }
        }
    } else {
        return
    }

    foreach ($nameGroup in @(, $definedNames.ToArray())) {
        $aliasHit = Find-AliasName -Names $nameGroup -AliasDefinitions $aliasDefinitions
        if ($aliasHit) {
            $definitionText = if ($aliasHit.Definition) { ' of `{0}`' -f $aliasHit.Definition } else { '' }
            Write-GuardDeny -Reason ($aliasReason -f $aliasHit.Name, $definitionText) -LogWord 'alias'
        }
    }

    if ($null -eq $paramCaseText) { return }
    $newAst = ConvertTo-ScriptAst -Text $paramCaseText
    if (-not $newAst) { return }
    $newViolations = @(Get-ParamCaseViolations -ScriptAst $newAst)
    if ($newViolations.Count -eq 0) { return }
    $oldViolations = @()
    if ($toolName -eq 'Edit') {
        $oldAst = ConvertTo-ScriptAst -Text $paramCaseOldText
        if (-not $oldAst) { return }
        $oldViolations = @(Get-ParamCaseViolations -ScriptAst $oldAst)
        if ($newViolations.Count -le $oldViolations.Count) { return }
    }
    $firstViolation = @($newViolations | Where-Object { $_ -cnotin $oldViolations } | Select-Object -First 1)
    if ($firstViolation.Count -eq 0) { $firstViolation = @($newViolations[0]) }
    $violationParts = $firstViolation[0].Split('|')
    Write-GuardDeny -Reason ($paramCaseReason -f $violationParts[0], $violationParts[1]) -LogWord 'param-case'
}

function Test-GitGuard {
    param([object[]]$Segments)

    $isGitAgent = $agentType -ceq 'git'
    foreach ($gitSegment in (Get-GitSegments -Segments $Segments)) {
        $subcommand = $gitSegment.Subcommand
        $restWords = $gitSegment.RestWords
        $isDenied = $false
        if ($subcommand -ceq 'commit' -or $subcommand -ceq 'reset' -or $subcommand -ceq 'restore') {
            $isDenied = $true
        } elseif ($subcommand -ceq 'checkout') {
            $isDenied = ($restWords -ccontains '--') -or ($restWords -ccontains '.') -or ($restWords -ccontains ':/')
        } elseif ($subcommand -ceq 'rm') {
            $optionWords = [System.Collections.Generic.List[string]]::new()
            foreach ($restWord in $restWords) {
                if ($restWord -ceq '--') { break }
                $optionWords.Add($restWord)
            }
            $isDenied = @($optionWords | Where-Object { $_ -cmatch '^(--cached|--force|-[A-Za-z]*f[A-Za-z]*)$' }).Count -gt 0
        } elseif ($subcommand -ceq 'branch') {
            $isDenied = @($restWords | Where-Object { $_ -ceq '--move' -or $_ -cmatch '^-[A-Za-z]*[mM][A-Za-z]*$' }).Count -gt 0
        }
        $hasNewBranch = $false
        if ($subcommand -ceq 'worktree' -and $restWords.Count -gt 0 -and $restWords[0] -ceq 'add') {
            $hasNewBranch = @($restWords | Where-Object { $_ -cmatch '^-[bB]' }).Count -gt 0
            $isDenied = $hasNewBranch
        }

        if ($isDenied -and -not $isGitAgent) {
            Write-GuardDeny -Reason ($gitReason -f $subcommand) -LogWord ('git {0}' -f $subcommand)
        }
        if ($subcommand -ceq 'reset' -and $restWords -ccontains '--hard') {
            Write-GuardDeny -Reason $gitResetHardReason -LogWord 'git reset --hard'
        }
        if ($hasNewBranch) {
            $hasRemoteRef = @($restWords | Where-Object { $_ -cmatch $remoteRefPattern }).Count -gt 0
            if ($hasRemoteRef -and -not ($restWords -ccontains '--no-track')) {
                Write-GuardDeny -Reason $noTrackReason -LogWord 'git worktree no-track'
            }
        }
    }
}

function Find-GitAskCommand {
    param([object[]]$Segments)

    foreach ($gitSegment in (Get-GitSegments -Segments $Segments)) {
        if (-not $gitSegment.HasGlobalOption) { continue }
        $subcommand = $gitSegment.Subcommand
        if ($subcommand -cin 'clean', 'rebase', 'filter-branch') { return $subcommand }
        if ($subcommand -ceq 'checkout' -and $gitSegment.RestWords -ccontains '--') { return 'checkout --' }
        if ($subcommand -ceq 'branch' -and @($gitSegment.RestWords | Where-Object { $_ -cmatch '^-[A-Za-z]*D[A-Za-z]*$' }).Count -gt 0) { return 'branch -D' }
    }
}

function Test-SedGuard {
    param([object[]]$Segments, [int]$Depth = 0)

    foreach ($segment in (Expand-CaseSegments -Segments $Segments)) {
        $words = @(Get-CommandWords -Words $segment.Words)
        $firstName = Get-CommandName $words[0]
        if ($firstName -in 'bash', 'sh' -and $Depth -lt 2) {
            $innerText = Get-ShellCommandText -Words $words
            if ($innerText) { Test-SedGuard -Segments (ConvertTo-CommandSegments -CommandText $innerText -ToolName 'Bash') -Depth ($Depth + 1) }
        }
        $isWrapped = $firstName -in $wrapperNames
        for ($sedIndex = 0; $sedIndex -lt $words.Count; $sedIndex++) {
            if ((Get-CommandName $words[$sedIndex]) -ne 'sed') { continue }
            if ($sedIndex -gt 0 -and -not $isWrapped) { continue }
            for ($wordIndex = $sedIndex + 1; $wordIndex -lt $words.Count; $wordIndex++) {
                $word = $words[$wordIndex]
                if ($word -cmatch $sedInPlacePattern) {
                    Write-GuardDeny -Reason $sedReason -LogWord 'sed in-place'
                }
                if ($word -cmatch $sedValueOptionPattern) { $wordIndex++ }
            }
        }
    }
}

function Read-CommitMessageFile {
    param([string]$PathText, [string]$GitDirectory, [string]$WorkingDirectory)

    try {
        if ([string]::IsNullOrWhiteSpace($PathText) -or $PathText -eq '-') { return $null }
        if ($toolName -eq 'Bash') {
            $PathText = ConvertFrom-GitBashPath -PathText ($PathText -replace '\\ ', ' ')
            $GitDirectory = ConvertFrom-GitBashPath -PathText ($GitDirectory -replace '\\ ', ' ')
        }
        $baseDirectory = $WorkingDirectory
        if ($GitDirectory) {
            $baseDirectory = if ([System.IO.Path]::IsPathRooted($GitDirectory)) { $GitDirectory } else { Join-Path $WorkingDirectory $GitDirectory }
        }
        $filePath = if ([System.IO.Path]::IsPathRooted($PathText)) { $PathText } else { Join-Path $baseDirectory $PathText }
        $fileItem = Get-Item -LiteralPath $filePath -ErrorAction Stop
        if ($fileItem.PSIsContainer -or $fileItem.Length -gt $maxMessageFileBytes) { return $null }
        return Get-Content -Raw -LiteralPath $filePath -ErrorAction Stop
    } catch {
        return $null
    }
}

function Get-CommitMessageTexts {
    param([string]$CommandText, [object[]]$CommitSegments, [string]$WorkingDirectory)

    $texts = [System.Collections.Generic.List[string]]::new()
    $inlineTexts = [System.Collections.Generic.List[string]]::new()
    foreach ($commitSegment in $CommitSegments) {
        $words = $commitSegment.RestWords
        for ($wordIndex = 0; $wordIndex -lt $words.Count; $wordIndex++) {
            $word = $words[$wordIndex]
            $hasNextWord = $wordIndex + 1 -lt $words.Count
            if ($word -ceq '--') { break }
            if ($word -ceq '--message' -or $word -cmatch '^-[A-Za-z]*m$') {
                if ($hasNextWord) { $inlineTexts.Add($words[$wordIndex + 1]) }
                $wordIndex++
            } elseif ($word -cmatch '(?s)^--message=(.*)$') {
                $inlineTexts.Add($Matches[1])
            } elseif ($word -cmatch '(?s)^-[aeinopqsvz]*m(.+)$') {
                $inlineTexts.Add($Matches[1])
            } elseif ($word -ceq '--trailer') {
                if ($hasNextWord) { $inlineTexts.Add(($words[$wordIndex + 1] -replace '^([\w-]+)\s*=', '$1:')) }
                $wordIndex++
            } elseif ($word -cmatch '^--trailer=(.*)$') {
                $inlineTexts.Add(($Matches[1] -replace '^([\w-]+)\s*=', '$1:'))
            } elseif ($word -ceq '--file' -or $word -ceq '-F') {
                if ($hasNextWord) {
                    $fileText = Read-CommitMessageFile -PathText $words[$wordIndex + 1] -GitDirectory $commitSegment.Directory -WorkingDirectory $WorkingDirectory
                    if ($fileText) { $texts.Add($fileText) }
                }
                $wordIndex++
            } elseif ($word -cmatch '^--file=(.*)$' -or $word -cmatch '^-F(.+)$') {
                $fileText = Read-CommitMessageFile -PathText $Matches[1] -GitDirectory $commitSegment.Directory -WorkingDirectory $WorkingDirectory
                if ($fileText) { $texts.Add($fileText) }
            }
        }
    }
    foreach ($heredocMatch in [regex]::Matches($CommandText, '(?ms)<<-?[ \t]*([''"]?)([A-Za-z_][\w.-]*)\1[^\r\n]*\r?\n(?<body>.*?)^[ \t]*\2[ \t]*\r?$')) {
        $texts.Add($heredocMatch.Groups['body'].Value)
    }
    foreach ($hereStringMatch in [regex]::Matches($CommandText, '(?ms)@([''"])[ \t]*\r?\n(?<body>.*?)^\1@')) {
        $texts.Add($hereStringMatch.Groups['body'].Value)
    }
    if (@($inlineTexts | Where-Object { $_.Contains('$') }).Count -gt 0) {
        # The value of a variable starts after the quote of its assignment, so that place counts as a line start.
        $texts.Add(($CommandText -replace '(?<![\w:$-])\$?[\w:]+\+?[ \t]*=[ \t]*\$?[''"]', "`n"))
    }
    $texts.AddRange($inlineTexts)
    return $texts.ToArray()
}

function Test-AttributionGuard {
    param([object[]]$Segments)

    $commitSegments = @(Get-GitSegments -Segments $Segments | Where-Object { $_.Subcommand -ceq 'commit' })
    if ($commitSegments.Count -eq 0) { return }
    $workingDirectory = [string]$payload.cwd
    foreach ($messageText in (Get-CommitMessageTexts -CommandText ([string]$toolInput.command) -CommitSegments $commitSegments -WorkingDirectory $workingDirectory)) {
        $normalizedText = $messageText -replace '(?:`n|\\n)', "`n"
        foreach ($attributionPattern in $attributionPatterns) {
            if ([regex]::IsMatch($normalizedText, $attributionPattern, 'IgnoreCase, Multiline')) {
                Write-GuardDeny -Reason $attributionReason -LogWord 'attribution'
            }
        }
    }
}

function Resolve-LinkPath {
    param([string]$FullPath)

    $currentPath = $FullPath
    for ($linkCount = 0; $linkCount -le 10; $linkCount++) {
        $rootPath = [System.IO.Path]::GetPathRoot($currentPath)
        $parts = @($currentPath.Substring($rootPath.Length).Split([char]'\', [System.StringSplitOptions]::RemoveEmptyEntries))
        $walkedPath = $rootPath
        $isLinkFound = $false
        for ($partIndex = 0; $partIndex -lt $parts.Count; $partIndex++) {
            $walkedPath = [System.IO.Path]::Join($walkedPath, $parts[$partIndex])
            $item = Get-Item -LiteralPath $walkedPath -Force -ErrorAction SilentlyContinue
            if (-not $item) { break }
            if (-not $item.LinkTarget) { continue }
            $linkTarget = $item.ResolveLinkTarget($true)
            if (-not $linkTarget) { return $null }
            $currentPath = $linkTarget.FullName
            for ($restIndex = $partIndex + 1; $restIndex -lt $parts.Count; $restIndex++) {
                $currentPath = [System.IO.Path]::Join($currentPath, $parts[$restIndex])
            }
            $isLinkFound = $true
            break
        }
        if (-not $isLinkFound) { return $currentPath }
    }
    return $null
}

function ConvertFrom-GitBashPath {
    param([string]$PathText)

    if ($PathText -match '^/([A-Za-z])(?:/|$)') { return $Matches[1].ToUpperInvariant() + ':\' + $PathText.Substring($Matches[0].Length) }
    if ($PathText -match '^/tmp(?=/|$)') { return $env:TEMP + $PathText.Substring(4) }
    return $PathText
}

function Resolve-GuardPath {
    param([string]$PathText, [string]$BaseDirectory, [bool]$IsBash)

    try {
        if ([string]::IsNullOrWhiteSpace($PathText) -or $PathText.StartsWith('~') -or $PathText -match '[$`]') { return $null }
        if ($IsBash) {
            if ($PathText -match '[{}]|\\ ' -or $PathText.EndsWith('\')) { return $null }
            # Bash removes an unquoted backslash, so only a Windows absolute path keeps its parts.
            if ($PathText.Contains('\') -and ($PathText -notmatch '^([A-Za-z]:\\|\\\\)' -or $PathText -match '(^|[\\/])\.\.([\\/]|$)')) { return $null }
        }
        $pathValue = $PathText -replace '^\\\\\?\\(?=[A-Za-z]:\\)', ''
        if ($IsBash) {
            $pathValue = ConvertFrom-GitBashPath -PathText $pathValue
            if ($pathValue.StartsWith('/')) { return $null }
        }
        if ($pathValue -match '^[A-Za-z]:(?![\\/])|^\\\\[?.]\\|::|^[^/:]{2,}:') { return $null }

        $parts = @($pathValue -split '[\\/]')
        $wildcardIndex = 0
        while ($wildcardIndex -lt $parts.Count -and $parts[$wildcardIndex] -notmatch '[*?\[]') { $wildcardIndex++ }
        $restParts = @()
        $literalText = $pathValue
        if ($wildcardIndex -lt $parts.Count) {
            $restParts = @($parts[$wildcardIndex..($parts.Count - 1)])
            if ($restParts -contains '..') { return $null }
            $literalText = if ($wildcardIndex -eq 0) { '.' } else { @($parts[0..($wildcardIndex - 1)]) -join '\' }
            if (-not $literalText) { $literalText = '\' }
            if ($literalText -match '^[A-Za-z]:$') { $literalText += '\' }
        }

        if ([System.IO.Path]::IsPathFullyQualified($literalText)) {
            $literalPath = [System.IO.Path]::GetFullPath($literalText)
        } elseif ($BaseDirectory) {
            $literalPath = [System.IO.Path]::GetFullPath($literalText, $BaseDirectory)
        } else {
            return $null
        }
        $resolvedPath = Resolve-LinkPath -FullPath $literalPath
        if (-not $resolvedPath) { return $null }
        foreach ($restPart in $restParts) { $resolvedPath = [System.IO.Path]::Join($resolvedPath, $restPart) }
        if ($resolvedPath.Length -gt 3) { $resolvedPath = $resolvedPath.TrimEnd('\') }
        return $resolvedPath
    } catch {
        return $null
    }
}

function Test-IsInside {
    param([string]$Path, [string]$Root)

    return [bool]$Root -and $Path.StartsWith($Root.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-DeleteZones {
    $projectPath = Resolve-GuardPath -PathText ([string]$payload.cwd) -IsBash $true
    $startPath = Resolve-GuardPath -PathText ([string]$env:CLAUDE_PROJECT_DIR) -IsBash $true
    if ($projectPath -and (Test-IsInside -Path $projectPath -Root $startPath)) {
        $belowStart = $projectPath.Substring($startPath.TrimEnd('\').Length + 1)
        if ($belowStart -notmatch '^\.claude\\worktrees\\') { $projectPath = $startPath }
    }

    $memoryPath = $null
    $projectsRoot = Resolve-GuardPath -PathText (Join-Path $env:USERPROFILE '.claude\projects') -IsBash $true
    $transcriptPath = Resolve-GuardPath -PathText ([string]$payload.transcript_path) -IsBash $true
    if ($transcriptPath -and (Test-IsInside -Path $transcriptPath -Root $projectsRoot)) {
        $projectFolderName = $transcriptPath.Substring($projectsRoot.TrimEnd('\').Length + 1).Split('\')[0]
        $memoryPath = Resolve-GuardPath -PathText ([System.IO.Path]::Join($projectsRoot, $projectFolderName, 'memory')) -IsBash $true
    }

    $protectedRoots = @(Resolve-GuardPath -PathText (Join-Path $env:USERPROFILE '.claude') -IsBash $true)
    $claudeTempPath = Resolve-GuardPath -PathText (Join-Path $env:TEMP 'claude') -IsBash $true
    if (-not ($projectPath -and (Test-IsInside -Path $projectPath -Root $claudeTempPath))) { $protectedRoots += $claudeTempPath }

    return [pscustomobject]@{
        Project    = $projectPath
        Scratchpad = Resolve-GuardPath -PathText ([string]$payload.scratchpad_dir) -IsBash $true
        Temp       = Resolve-GuardPath -PathText ([string]$env:TEMP) -IsBash $true
        Memory     = $memoryPath
        Protected  = @($protectedRoots | Where-Object { $_ })
    }
}

function Test-IsSilentTarget {
    param([string]$Path, $Zones)

    try {
        $wildcardPattern = '[*?\[]'
        if (Test-IsInside -Path $Path -Root $Zones.Project) {
            $firstPart = $Path.Substring($Zones.Project.TrimEnd('\').Length + 1).Split('\')[0]
            $isGitFolder = $firstPart -eq '.git' -or ($firstPart -match $wildcardPattern -and '.git' -like $firstPart)
            $parts = @($Path.Split('\'))
            $wildcardIndex = 0
            while ($wildcardIndex -lt $parts.Count -and $parts[$wildcardIndex] -notmatch $wildcardPattern) { $wildcardIndex++ }
            $beforeWildcard = if ($wildcardIndex -gt 0 -and $wildcardIndex -lt $parts.Count) { @($parts[0..($wildcardIndex - 1)]) -join '\' }
            $isProtected = $false
            foreach ($protectedRoot in $Zones.Protected) {
                if ($Path -eq $protectedRoot -or (Test-IsInside -Path $Path -Root $protectedRoot) -or (Test-IsInside -Path $protectedRoot -Root $Path) -or (Test-IsInside -Path $protectedRoot -Root $beforeWildcard)) {
                    $isProtected = $true
                }
            }
            if (-not $isGitFolder -and -not $isProtected) { return $true }
        }
        if (Test-IsInside -Path $Path -Root $Zones.Scratchpad) { return $true }
        if (Test-IsInside -Path $Path -Root $Zones.Temp) {
            $firstPart = $Path.Substring($Zones.Temp.TrimEnd('\').Length + 1).Split('\')[0]
            if ($firstPart -notmatch $wildcardPattern -and $firstPart -ne 'claude') { return $true }
        }
        if ($Zones.Memory -and $Path -notmatch $wildcardPattern -and [System.IO.Path]::GetDirectoryName($Path) -eq $Zones.Memory) {
            $fileName = [System.IO.Path]::GetFileName($Path)
            return $fileName -like '*.md' -and $fileName -ne 'MEMORY.md'
        }
        return $false
    } catch {
        return $false
    }
}

function Add-GuardVariableValue {
    param($Variables, [string]$Name, [object]$Values)

    if (-not $Variables.ContainsKey($Name)) {
        $Variables[$Name] = $Values
    } elseif ($null -eq $Variables[$Name] -or $null -eq $Values -or ($Variables[$Name] -join "`n") -cne ($Values -join "`n")) {
        $Variables[$Name] = $null
    }
}

function Test-IsResolvableValue {
    param([string[]]$Values, [string]$BaseDirectory, [bool]$IsBash)

    foreach ($value in $Values) {
        if (-not (Resolve-GuardPath -PathText $value -BaseDirectory $BaseDirectory -IsBash $IsBash)) { return $false }
    }
    return $true
}

function Expand-BashText {
    param([string]$Text, $Variables)

    return [regex]::Replace($Text, '\$(?:\{(\w+)\}|(\w+))', {
            param($variableMatch)

            $name = $variableMatch.Groups[1].Value + $variableMatch.Groups[2].Value
            if ($Variables.ContainsKey($name) -and $null -ne $Variables[$name]) { return $Variables[$name][0] }
            return $variableMatch.Value
        })
}

function Expand-CaseSegments {
    param([object[]]$Segments)

    $isCaseCommand = @($Segments | Where-Object { $_.Words -ccontains 'case' }).Count -gt 0
    for ($segmentIndex = 0; $segmentIndex -lt $Segments.Count; $segmentIndex++) {
        $words = @($Segments[$segmentIndex].Words)
        # The tokenizer splits `2>&1` at `&`, so the words after it belong to the same command.
        while ($words[-1] -match '^\d*[<>]+$' -and $segmentIndex + 1 -lt $Segments.Count -and $Segments[$segmentIndex + 1].Words[0] -match '^(\d+|-)($|[<>])') {
            $segmentIndex++
            $words = @($words | Select-Object -SkipLast 1) + @($Segments[$segmentIndex].Words | Select-Object -Skip 1)
            if ($words.Count -eq 0) { break }
        }
        if ($words.Count -eq 0) { continue }
        [pscustomobject]@{ Words = $words }
        if (-not $isCaseCommand) { continue }
        for ($wordIndex = 0; $wordIndex -lt $words.Count; $wordIndex++) {
            if ($words[$wordIndex] -match '(?s)^.*?(?<!\\)\)(.*)$') {
                $branchWords = @(@($Matches[1]) + @($words | Select-Object -Skip ($wordIndex + 1)) | Where-Object { $_ })
                if ($branchWords.Count -gt 0) { [pscustomobject]@{ Words = $branchWords } }
                break
            }
        }
    }
}

function Get-BashDeletes {
    param([object[]]$Segments, [int]$Depth = 0)

    foreach ($segment in (Expand-CaseSegments -Segments $Segments)) {
        $segmentWords = @($segment.Words)
        $words = @(Get-CommandWords -Words $segmentWords)

        $declarationCount = if ($segmentWords[0] -cin 'export', 'local', 'declare', 'readonly') { 1 } else { 0 }
        $valueWords = @($segmentWords | Select-Object -Skip $declarationCount)
        $isAssignment = @($valueWords | Where-Object { $_ -notmatch '^\w+=' }).Count -eq 0
        foreach ($valueWord in $valueWords) {
            if ($valueWord -match '(?s)^(\w+)(\+?)=(.*)$') {
                $isLiteral = $isAssignment -and -not $Matches[2] -and $Matches[3] -notmatch '\s'
                [pscustomobject]@{ Kind = 'set'; Name = $Matches[1]; Text = $(if ($isLiteral) { $Matches[3] }) }
            }
        }
        $firstName = Get-CommandName $words[0]
        $unknownNames = @(
            if ($firstName -in 'for', 'select' -and $words.Count -gt 1) { $words[1] }
            if ($firstName -in 'read', 'mapfile', 'readarray') { $words | Select-Object -Skip 1 | Where-Object { $_ -match '^\w+$' } }
            if ($firstName -eq 'printf') {
                for ($wordIndex = 1; $wordIndex -lt $words.Count; $wordIndex++) {
                    if ($words[$wordIndex] -cmatch '^-v(\w*)$') {
                        if ($Matches[1]) { $Matches[1] } else { $words[$wordIndex + 1] }
                    }
                }
            }
        )
        foreach ($unknownName in $unknownNames) { [pscustomobject]@{ Kind = 'set'; Name = $unknownName; Text = $null } }

        while ($words.Count -gt 1 -and $words[0] -cin 'builtin', 'command' -and -not $words[1].StartsWith('-')) {
            $words = @($words | Select-Object -Skip 1)
            $firstName = Get-CommandName $words[0]
        }
        if ($firstName -eq 'trap') {
            $trapAction = $words | Select-Object -Skip 1 | Where-Object { $_ -cne '--' } | Select-Object -First 1
            if ($trapAction -and $Depth -lt 2) {
                $trapText = Remove-NonCommandText -CommandText $trapAction -ToolName 'Bash'
                Get-BashDeletes -Segments (ConvertTo-CommandSegments -CommandText $trapText -ToolName 'Bash') -Depth ($Depth + 1)
            }
            continue
        }

        if ($firstName -in 'cd', 'pushd', 'popd') {
            $pathWords = @($words | Select-Object -Skip 1 | Where-Object { $_ -cnotmatch '^(-[LPe@]+|--)$' -and $_ -notmatch '^(\d*|&)[<>]' })
            $isKnownPath = $firstName -ne 'popd' -and $pathWords.Count -eq 1
            [pscustomobject]@{ Kind = 'cd'; Text = $(if ($isKnownPath) { $pathWords[0] }) }
            continue
        }

        $runWords = @(Get-UnwrappedWords -Words $words -InnerNames ($deleteCommandNames + $innerShellNames))
        $commandName = Get-CommandName $runWords[0]
        $prefixWords = @($words | Select-Object -First ($words.Count - $runWords.Count))
        $isFedByList = @($prefixWords | Where-Object { (Get-CommandName $_) -in 'xargs', 'find', 'parallel' }).Count -gt 0
        if (@($prefixWords | Where-Object { (Get-CommandName $_) -eq 'env' }).Count -gt 0) {
            for ($wordIndex = 0; $wordIndex -lt $prefixWords.Count; $wordIndex++) {
                if ($prefixWords[$wordIndex] -cmatch '^(?:-C|--chdir=?)(.*)$') {
                    $directoryText = if ($Matches[1]) { $Matches[1] } else { $prefixWords[$wordIndex + 1] }
                    [pscustomobject]@{ Kind = 'cd'; Text = $directoryText }
                }
            }
        }
        if ($commandName -in 'bash', 'sh' -and $Depth -lt 2) {
            $innerText = Get-ShellCommandText -Words $runWords
            if (-not $innerText) { continue }
            foreach ($innerEvent in (Get-BashDeletes -Segments (ConvertTo-CommandSegments -CommandText $innerText -ToolName 'Bash') -Depth ($Depth + 1))) {
                if ($isFedByList -and $innerEvent.Kind -eq 'delete') { $innerEvent.Words = @($null) }
                $innerEvent
            }
            continue
        }
        if ($commandName -in $innerShellNames) {
            if (($runWords -join ' ') -match $innerDeletePattern) {
                [pscustomobject]@{ Kind = 'delete'; Command = $commandName; Words = @($null) }
            }
            continue
        }
        if ($commandName -notin $deleteCommandNames -or (Test-IsToolSubcommand -PrefixWords $prefixWords)) { continue }

        if ($isFedByList) {
            [pscustomobject]@{ Kind = 'delete'; Command = $commandName; Words = @($null) }
            continue
        }
        $targetWords = [System.Collections.Generic.List[string]]::new()
        $isAfterSeparator = $false
        for ($wordIndex = 1; $wordIndex -lt $runWords.Count; $wordIndex++) {
            $word = $runWords[$wordIndex]
            if ($word -match '^(\d*|&)[<>]') {
                if ($word -match '^(\d*|&)[<>]+&?$') { $wordIndex++ }
            } elseif (-not $isAfterSeparator -and $word.StartsWith('-')) {
                if ($word -ceq '--') { $isAfterSeparator = $true }
            } else {
                $targetWords.Add($word)
            }
        }
        [pscustomobject]@{ Kind = 'delete'; Command = $commandName; Words = $targetWords.ToArray() }
    }
}

function ConvertTo-BashWalk {
    param([object[]]$Events, [string]$BaseDirectory)

    $variables = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
    foreach ($name in 'TEMP', 'TMP', 'TMPDIR') { $variables[$name] = [string[]]@($env:TEMP) }
    $variables['USERPROFILE'] = [string[]]@($env:USERPROFILE)
    $variables['PWD'] = [string[]]@('.')

    foreach ($walkEvent in $Events) {
        if ($walkEvent.Kind -ne 'set') { continue }
        $values = $null
        if ($null -ne $walkEvent.Text) {
            $expandedText = Expand-BashText -Text $walkEvent.Text -Variables $variables
            if (Test-IsResolvableValue -Values $expandedText -BaseDirectory $BaseDirectory -IsBash $true) { $values = [string[]]@($expandedText) }
        }
        Add-GuardVariableValue -Variables $variables -Name $walkEvent.Name -Values $values
    }

    $changes = [System.Collections.Generic.List[object]]::new()
    $deletes = [System.Collections.Generic.List[object]]::new()
    foreach ($walkEvent in $Events) {
        if ($walkEvent.Kind -eq 'cd') {
            $changes.Add([pscustomobject]@{ Text = $(if ($null -ne $walkEvent.Text) { Expand-BashText -Text $walkEvent.Text -Variables $variables }) })
        } elseif ($walkEvent.Kind -eq 'delete') {
            foreach ($targetWord in $walkEvent.Words) {
                $value = if ($null -ne $targetWord) { Expand-BashText -Text $targetWord -Variables $variables }
                $deletes.Add([pscustomobject]@{ Command = $walkEvent.Command; Display = [string]$targetWord; Value = $value })
            }
        }
    }
    return [pscustomobject]@{ Changes = $changes.ToArray(); Deletes = $deletes.ToArray() }
}

function Get-VariableName {
    param([System.Management.Automation.Language.VariableExpressionAst]$Node)

    return $Node.VariablePath.UserPath -replace '(?i)^(global|script|local|private):', ''
}

function Get-LiteralValues {
    param($Node, $Variables)

    if ($Node -is [System.Management.Automation.Language.ConstantExpressionAst]) {
        return , [string[]]@([string]$Node.Value)
    }
    if ($Node -is [System.Management.Automation.Language.VariableExpressionAst]) {
        $name = Get-VariableName -Node $Node
        if ($Node.Splatted -or -not $Variables.ContainsKey($name) -or $null -eq $Variables[$name]) { return $null }
        return , $Variables[$name]
    }
    if ($Node -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) {
        $stringText = $Node.Extent.Text
        $stringType = [string]$Node.StringConstantType
        if ($stringText.Contains('`') -or $stringType -notin 'BareWord', 'DoubleQuoted') { return $null }
        if ($stringType -eq 'BareWord' -and $stringText -match '[''"]') { return $null }
        foreach ($nestedNode in @($Node.NestedExpressions | Sort-Object { $_.Extent.StartOffset } -Descending)) {
            if ($nestedNode -isnot [System.Management.Automation.Language.VariableExpressionAst]) { return $null }
            $nestedValues = Get-LiteralValues -Node $nestedNode -Variables $Variables
            if ($null -eq $nestedValues -or $nestedValues.Count -ne 1) { return $null }
            $offset = $nestedNode.Extent.StartOffset - $Node.Extent.StartOffset
            $stringText = $stringText.Substring(0, $offset) + $nestedValues[0] + $stringText.Substring($offset + $nestedNode.Extent.Text.Length)
        }
        if ($stringType -eq 'DoubleQuoted') { $stringText = $stringText.Substring(1, $stringText.Length - 2) }
        return , [string[]]@($stringText)
    }
    if ($Node -is [System.Management.Automation.Language.ArrayLiteralAst]) {
        $allValues = [System.Collections.Generic.List[string]]::new()
        foreach ($elementNode in $Node.Elements) {
            $elementValues = Get-LiteralValues -Node $elementNode -Variables $Variables
            if ($null -eq $elementValues) { return $null }
            $allValues.AddRange([string[]]$elementValues)
        }
        return , $allValues.ToArray()
    }
    if ($Node -is [System.Management.Automation.Language.ParenExpressionAst]) {
        return Get-LiteralValues -Node $Node.Pipeline -Variables $Variables
    }
    if ($Node -is [System.Management.Automation.Language.PipelineAst] -and $Node.PipelineElements.Count -eq 1) {
        return Get-LiteralValues -Node $Node.PipelineElements[0] -Variables $Variables
    }
    if ($Node -is [System.Management.Automation.Language.CommandExpressionAst]) {
        return Get-LiteralValues -Node $Node.Expression -Variables $Variables
    }
    if ($Node -is [System.Management.Automation.Language.CommandAst] -and $Node.GetCommandName() -eq 'Join-Path') {
        $joinParts = [System.Collections.Generic.List[string]]::new()
        for ($elementIndex = 1; $elementIndex -lt $Node.CommandElements.Count; $elementIndex++) {
            $elementNode = $Node.CommandElements[$elementIndex]
            if ($elementNode -is [System.Management.Automation.Language.CommandParameterAst]) {
                $expectedName = if ($joinParts.Count -eq 0) { 'Path' } else { 'ChildPath' }
                if ($elementNode.ParameterName -ne $expectedName) { return $null }
                if (-not $elementNode.Argument) { continue }
                $elementNode = $elementNode.Argument
            }
            $elementValues = Get-LiteralValues -Node $elementNode -Variables $Variables
            if ($null -eq $elementValues -or $elementValues.Count -ne 1) { return $null }
            $joinParts.Add($elementValues[0])
        }
        if ($joinParts.Count -lt 2) { return $null }
        return , [string[]]@([System.IO.Path]::Join($joinParts.ToArray()))
    }
    return $null
}

function Get-PowerShellDeletes {
    param([string]$Text, [string]$BaseDirectory)

    $scriptAst = ConvertTo-ScriptAst -Text $Text
    if (-not $scriptAst) { return }

    $variables = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($name in 'env:TEMP', 'env:TMP') { $variables[$name] = [string[]]@($env:TEMP) }
    foreach ($name in 'env:USERPROFILE', 'HOME') { $variables[$name] = [string[]]@($env:USERPROFILE) }
    $variables['PWD'] = [string[]]@('.')

    $plainAssignments = [System.Collections.Generic.List[object]]::new()
    foreach ($node in $scriptAst.FindAll({ param($candidate) $true }, $true)) {
        if ($node -is [System.Management.Automation.Language.ParameterAst]) {
            $variables[(Get-VariableName -Node $node.Name)] = $null
        } elseif ($node -is [System.Management.Automation.Language.ForEachStatementAst]) {
            $variables[(Get-VariableName -Node $node.Variable)] = $null
        } elseif ($node -is [System.Management.Automation.Language.CommandAst] -and (Get-CommandName $node.GetCommandName()) -in 'set-variable', 'sv', 'set', 'new-variable', 'nv') {
            foreach ($element in ($node.CommandElements | Select-Object -Skip 1)) {
                foreach ($nameNode in $element.FindAll({ param($candidate) $candidate -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true)) {
                    $variables[$nameNode.Value] = $null
                }
            }
        } elseif ($node -is [System.Management.Automation.Language.AssignmentStatementAst]) {
            if ($node.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and $node.Operator -eq 'Equals') {
                $plainAssignments.Add($node)
            } else {
                foreach ($leftNode in $node.Left.FindAll({ param($candidate) $candidate -is [System.Management.Automation.Language.VariableExpressionAst] }, $true)) {
                    $variables[(Get-VariableName -Node $leftNode)] = $null
                }
            }
        }
    }
    foreach ($assignment in @($plainAssignments | Sort-Object { $_.Extent.StartOffset })) {
        $values = Get-LiteralValues -Node $assignment.Right -Variables $variables
        if ($null -ne $values -and -not (Test-IsResolvableValue -Values $values -BaseDirectory $BaseDirectory -IsBash $false)) { $values = $null }
        Add-GuardVariableValue -Variables $variables -Name (Get-VariableName -Node $assignment.Left) -Values $values
    }

    $changes = [System.Collections.Generic.List[object]]::new()
    $deletes = [System.Collections.Generic.List[object]]::new()
    $commandAsts = $scriptAst.FindAll({ param($candidate) $candidate -is [System.Management.Automation.Language.CommandAst] }, $true)
    foreach ($commandAst in @($commandAsts | Sort-Object { $_.Extent.StartOffset })) {
        $writtenName = $commandAst.GetCommandName()
        if (-not $writtenName) { continue }
        $commandName = Get-CommandName $writtenName
        $elements = $commandAst.CommandElements

        if ($commandName -in 'cd', 'chdir', 'sl', 'set-location', 'pushd', 'push-location', 'popd', 'pop-location') {
            $pathNodes = [System.Collections.Generic.List[object]]::new()
            $isKnownPath = $commandName -notin 'popd', 'pop-location'
            for ($elementIndex = 1; $elementIndex -lt $elements.Count; $elementIndex++) {
                $element = $elements[$elementIndex]
                if ($element -isnot [System.Management.Automation.Language.CommandParameterAst]) {
                    $pathNodes.Add($element)
                } elseif ($element.ParameterName -in 'Path', 'LiteralPath') {
                    if ($element.Argument) { $pathNodes.Add($element.Argument) }
                } elseif ($element.ParameterName -ne 'PassThru') {
                    $isKnownPath = $false
                }
            }
            $pathText = $null
            if ($isKnownPath -and $pathNodes.Count -eq 1) {
                $values = Get-LiteralValues -Node $pathNodes[0] -Variables $variables
                if ($null -ne $values -and $values.Count -eq 1) { $pathText = $values[0] }
            }
            $changes.Add([pscustomobject]@{ Text = $pathText })
            continue
        }

        if ($commandName -in $innerShellNames) {
            if ($commandAst.Extent.Text -match $innerDeletePattern) {
                $deletes.Add([pscustomobject]@{ Command = $commandName; Display = ''; Value = $null })
            }
            continue
        }
        if ($commandName -in $wrapperNames) {
            $elementTexts = @($elements | ForEach-Object { $_.Extent.Text.Trim('"''') })
            $runWords = @(Get-UnwrappedWords -Words $elementTexts -InnerNames ($deleteCommandNames + $innerShellNames))
            $runName = Get-CommandName $runWords[0]
            $prefixWords = @($elementTexts | Select-Object -First ($elementTexts.Count - $runWords.Count))
            if (($runName -in $deleteCommandNames -and -not (Test-IsToolSubcommand -PrefixWords $prefixWords)) -or ($runName -in $innerShellNames -and $commandAst.Extent.Text -match $innerDeletePattern)) {
                $deletes.Add([pscustomobject]@{ Command = $writtenName; Display = ''; Value = $null })
            }
            continue
        }
        if ($commandName -notin $deleteCommandNames) { continue }

        $targetNodes = [System.Collections.Generic.List[object]]::new()
        for ($elementIndex = 1; $elementIndex -lt $elements.Count; $elementIndex++) {
            $element = $elements[$elementIndex]
            if ($element -isnot [System.Management.Automation.Language.CommandParameterAst]) {
                $targetNodes.Add($element)
                continue
            }
            $isValueParameter = $element.ParameterName -in $removeItemValueParameterNames
            if (-not $element.Argument) {
                if ($isValueParameter) { $elementIndex++ }
            } elseif (-not $isValueParameter -and $element.Argument.Extent.Text -notin '$true', '$false') {
                $targetNodes.Add($element.Argument)
            }
        }
        $parentNode = $commandAst.Parent
        if ($targetNodes.Count -eq 0 -and $parentNode -is [System.Management.Automation.Language.PipelineAst] -and $parentNode.PipelineElements[0] -ne $commandAst) {
            $deletes.Add([pscustomobject]@{ Command = $writtenName; Display = ''; Value = $null })
        }
        foreach ($targetNode in $targetNodes) {
            $values = Get-LiteralValues -Node $targetNode -Variables $variables
            if ($null -eq $values) {
                $deletes.Add([pscustomobject]@{ Command = $writtenName; Display = $targetNode.Extent.Text; Value = $null })
                continue
            }
            foreach ($value in $values) {
                $deletes.Add([pscustomobject]@{ Command = $writtenName; Display = $value; Value = $value })
            }
        }
    }
    return [pscustomobject]@{ Changes = $changes.ToArray(); Deletes = $deletes.ToArray() }
}

function Get-CommandBases {
    param([object[]]$Changes, [string]$StartDirectory, [bool]$IsBash)

    if (-not $StartDirectory) { return '' }
    $bases = [System.Collections.Generic.List[string]]::new()
    $bases.Add($StartDirectory)
    foreach ($change in $Changes) {
        if (-not $change.Text -or $change.Text -eq '-' -or $change.Text -match '[*?\[]') { return '' }
        $addedBases = @(foreach ($base in $bases.ToArray()) { Resolve-GuardPath -PathText $change.Text -BaseDirectory $base -IsBash $IsBash })
        foreach ($addedBase in $addedBases) {
            if (-not $addedBase) { return '' }
            if (-not $bases.Contains($addedBase)) { $bases.Add($addedBase) }
        }
        if ($bases.Count -gt 16) { return '' }
    }
    return $bases.ToArray()
}

function Test-DeleteGuard {
    param([object[]]$Segments, [bool]$HasOpenQuote)

    # An open quote hides the words after it from the tokenizer.
    if ($HasOpenQuote -and [string]$toolInput.command -match $innerDeletePattern) {
        return $deleteReason -f $Matches[0], 'an unknown target'
    }
    $isBash = $toolName -eq 'Bash'
    $startDirectory = Resolve-GuardPath -PathText ([string]$payload.cwd) -IsBash $true
    $walk = if ($isBash) {
        ConvertTo-BashWalk -Events @(Get-BashDeletes -Segments $Segments) -BaseDirectory $startDirectory
    } else {
        Get-PowerShellDeletes -Text ([string]$toolInput.command) -BaseDirectory $startDirectory
    }
    if (-not $walk -or $walk.Deletes.Count -eq 0) { return }

    $zones = Get-DeleteZones
    $bases = @(Get-CommandBases -Changes $walk.Changes -StartDirectory $startDirectory -IsBash $isBash)
    foreach ($delete in $walk.Deletes) {
        if (-not $isBash -and $delete.Value -match '(?i)^env:[\\/]?[^\\/]+$') { continue }
        $isSilent = $null -ne $delete.Value
        if ($isSilent) {
            foreach ($base in $bases) {
                $targetPath = Resolve-GuardPath -PathText $delete.Value -BaseDirectory $base -IsBash $isBash
                if (-not $targetPath -or -not (Test-IsSilentTarget -Path $targetPath -Zones $zones)) {
                    $isSilent = $false
                    break
                }
            }
        }
        if (-not $isSilent) {
            $targetText = if ($delete.Display) { $delete.Display } else { 'an unknown target' }
            return $deleteReason -f $delete.Command, $targetText
        }
    }
}

try {
    [Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
    $payloadText = [Console]::In.ReadToEnd()
    if ([string]::IsNullOrWhiteSpace($payloadText)) { exit 0 }

    $candidateGuards = @(
        if ($payloadText -match '(?i)function|filter' -or ($payloadText -match '"tool_name"\s*:\s*"(Edit|Write)"' -and $payloadText -match '(?i)\.(ps1|psm1)')) { 'alias' }
        if ($payloadText -match '(?i)git') { 'git' }
        if ($payloadText -match '(?i)sed') { 'sed' }
        if ($payloadText -match '(?i)git' -and $payloadText -match '(?i)commit') { 'attr' }
        if ($payloadText -match '(?i)(?:\b|\\[nrt])(?:rm|rmdir|remove-item|ri|del|erase|rd)\b') { 'delete' }
    )
    if ($candidateGuards.Count -eq 0) { exit 0 }

    $payload = $payloadText | ConvertFrom-Json
    if (-not $payload) { exit 0 }
    $toolName = [string]$payload.tool_name
    $toolInput = $payload.tool_input
    $agentType = [string]$payload.agent_type
    if (-not $toolInput) { exit 0 }

    $commandText = [string]$toolInput.command
    $isCommandCall = $toolName -in 'Bash', 'PowerShell' -and -not [string]::IsNullOrWhiteSpace($commandText)
    $hasCommandSegments = $false
    $hasOpenQuote = $false
    $askReason = $null
    $gitAskCommand = $null
    $unsubstitutedSegments = $null

    foreach ($guardName in $candidateGuards) {
        if ($guardName -ne 'alias' -and -not $isCommandCall) { continue }
        try {
            if ($guardName -eq 'alias') {
                Test-AliasGuard
                continue
            }
            if ($guardName -eq 'delete' -and $toolName -eq 'PowerShell') {
                $askReason = Test-DeleteGuard
                continue
            }
            if (-not $hasCommandSegments) {
                $commandAstRoot = if ($toolName -eq 'PowerShell') { ConvertTo-ScriptAst -Text $commandText }
                $commandSegments = @(if ($commandAstRoot) {
                    Get-PowerShellSegments -ScriptAst $commandAstRoot
                } else {
                    ConvertTo-CommandSegments -CommandText (Remove-NonCommandText -CommandText $commandText -ToolName $toolName) -ToolName $toolName -HasOpenQuote ([ref]$hasOpenQuote)
                })
                $hasCommandSegments = $true
            }
            # The second reading can reach the hook timeout, so the first reading is judged before it.
            if ($guardName -eq 'git') {
                Test-GitGuard -Segments $commandSegments
                $gitAskCommand = Find-GitAskCommand -Segments $commandSegments
            }
            if ($guardName -eq 'attr') { Test-AttributionGuard -Segments $commandSegments }
            if ($guardName -in 'git', 'attr' -and $null -eq $unsubstitutedSegments) {
                $unsubstitutedSegments = @(Get-UnsubstitutedSegments -CommandText $commandText -ToolName $toolName)
            }
            if ($guardName -eq 'git') {
                Test-GitGuard -Segments $unsubstitutedSegments
                if (-not $gitAskCommand) { $gitAskCommand = Find-GitAskCommand -Segments $unsubstitutedSegments }
            }
            if ($guardName -eq 'sed') { Test-SedGuard -Segments $commandSegments }
            if ($guardName -eq 'attr') { Test-AttributionGuard -Segments $unsubstitutedSegments }
            if ($guardName -eq 'delete') { $askReason = Test-DeleteGuard -Segments $commandSegments -HasOpenQuote $hasOpenQuote }
        } catch {
            Write-GuardLog 'ERROR' "$($_.Exception.GetType().FullName) at line $($_.InvocationInfo.ScriptLineNumber)"
        }
    }
    if ($askReason) { Write-GuardDecision -Decision 'ask' -Reason $askReason -LogWord 'delete' -LogRule 'delete' }
    if ($gitAskCommand) { Write-GuardDecision -Decision 'ask' -Reason ($gitAskReason -f $gitAskCommand) -LogWord ('git {0}' -f $gitAskCommand) -LogRule 'git' }
} catch {
    Write-GuardLog 'ERROR' "$($_.Exception.GetType().FullName) at line $($_.InvocationInfo.ScriptLineNumber)"
    exit 0
}
exit 0
