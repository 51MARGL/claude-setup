param([string]$Rule)

$ErrorActionPreference = 'Stop'

$stateRoot = Join-Path $env:USERPROFILE '.claude\team-setup'
$logPath = Join-Path $stateRoot 'tool-guard.log'
$logRotationBytes = 1MB

$statementPrefixWords = @('{', '(', '!', 'if', 'while', 'until', 'do', 'then', 'else', 'elif', 'time', '%', '?', 'foreach', 'foreach-object', 'where-object')
$groupOpeningWords = @('!', '{', 'if', 'while', 'until', 'do', 'then', 'else', 'elif', 'time', 'foreach')
$gitGlobalValueOptionNames = @('--git-dir', '--work-tree', '--namespace', '--config-env', '--super-prefix')
$gitGlobalShortFlagNames = @('-p', '-P')
$sedValueOptionPattern = '^(--expression|--file|--line-length|-[A-Za-z]*[efl])$'
$sedInPlacePattern = '^(--in-place(=.*)?|-[A-Za-z]*i.*)$'
$staticAliasNames = @('asnp', 'CFS', 'curl', 'epsn', 'gsnp', 'gwmi', 'ipsn', 'ise', 'iwmi', 'lp', 'npssc', 'rsnp', 'rujb', 'rwmi', 'sc', 'sujb', 'swmi', 'trcm', 'wget')
$functionNamePattern = '(?im)(?:^|[\s;{(''"])(?:function|filter)\s+(?:(?:global|script|local|private):)?([A-Za-z][\w-]*)'
$powerShellContextPattern = '(?i)pwsh|powershell|\.ps1|\.psm1'
$powerShellFilePattern = '(?i)\.(ps1|psm1|psd1)$'
$inlinePowerShellPattern = '(?is)\b(pwsh|powershell)(\.exe)?\b.*?\s-c(ommand)?(\s|$)'
$sedWrapperNames = @('xargs', 'find', 'sudo', 'env', 'nice', 'nohup', 'command', 'time', 'timeout', 'exec', 'busybox', 'parallel')
$remoteRefPattern = '^(origin/|remotes/|refs/remotes/)'
$maxMessageFileBytes = 1MB
$attributionPatterns = @(
    '^\s*co-authored-by\s*:',
    '^\W*generated\s+(with|by)\b.*\b(claude|anthropic|copilot|chatgpt|openai|gpt|gemini|codex|cursor)\b',
    '^\s*[\w-]+-by\s*:.*\b(claude|anthropic|copilot|chatgpt|openai|gpt|gemini|codex|cursor)\b',
    'noreply@anthropic\.com'
)

$aliasReason = 'The function name `{0}` is a built-in PowerShell alias{1}. An alias runs before a function with the same name, so a call to `{0}` does not run your function. Give the function a Verb-Noun name that is not an alias, such as `Remove-TempFolder`. Do not write the same code with another tool.'
$paramCaseReason = 'The variable `${0}` differs from the parameter `${1}` only in letter case. PowerShell variable names are not case-sensitive, so this assignment changes the parameter. Give the variable a different name.'
$gitReason = 'Only the `git` agent runs `git {0}`. Send this operation to the `git` agent with the `Agent` tool. When the user wants to run it, tell the user to type it with `!`. Do not run it with another command form or another tool.'
$noTrackReason = 'Add `--no-track` to `git worktree add -b`. A branch made from a remote ref tracks that ref, and a plain `git push` then targets the default branch.'
$sedReason = '`sed -i` changes CRLF line endings to LF in Git Bash on Windows. Edit the file with the Edit tool. Do not edit it with perl, python, node, or another script.'
$attributionReason = 'The commit message holds an AI attribution line, such as `Co-Authored-By:` or "Generated with". The team rules forbid this line in a commit message. Remove the line, and run the commit again. Do not add the line with another command or another tool.'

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

function Write-GuardDeny {
    param([string]$Reason, [string]$LogWord)

    Write-GuardLog 'INFO' ('Denied {0} for agent type "{1}": {2} (rule {3})' -f $toolName, $agentType, $LogWord, $Rule)
    $hookOutput = @{
        hookSpecificOutput = @{
            hookEventName            = 'PreToolUse'
            permissionDecision       = 'deny'
            permissionDecisionReason = $Reason
        }
    }
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    Write-Output ($hookOutput | ConvertTo-Json -Depth 5 -Compress -EscapeHandling EscapeNonAscii)
    exit 0
}

function ConvertTo-CommandSegments {
    param([string]$CommandText)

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
            if ($character -eq $openQuote) { $openQuote = [char]0 } else { [void]$word.Append($character) }
            continue
        }
        if ($character -eq [char]39 -or $character -eq [char]34) {
            $openQuote = $character
            $hasWord = $true
            continue
        }
        if ($character -eq '\' -and $index + 1 -lt $CommandText.Length -and $CommandText[$index + 1] -in '(', ')') {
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
        if ($firstWord -match '^\w+=' -or $firstWord -in $statementPrefixWords) {
            $startIndex++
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

function Get-GitSegments {
    param([object[]]$Segments)

    foreach ($segment in $Segments) {
        $words = @(Get-CommandWords -Words $segment.Words)
        if ((Get-CommandName $words[0]) -ne 'git') { continue }
        $options = Read-GitGlobalOptions -Words $words
        if (-not $options) { continue }
        $restWords = @(if ($options.SubcommandIndex + 1 -lt $words.Count) { $words[($options.SubcommandIndex + 1)..($words.Count - 1)] })
        [pscustomobject]@{
            Subcommand = $words[$options.SubcommandIndex]
            RestWords  = $restWords
            Directory  = $options.Directory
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
        $commandText = [string]$toolInput.command
        if ($commandText -notmatch $powerShellContextPattern) { return }
        if ($commandText -notmatch $inlinePowerShellPattern) { return }
        $definedNames.AddRange([string[]]@(Get-DefinedFunctionNames -Text $commandText -UseAst $false))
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
        if ($hasNewBranch) {
            $hasRemoteRef = @($restWords | Where-Object { $_ -cmatch $remoteRefPattern }).Count -gt 0
            if ($hasRemoteRef -and -not ($restWords -ccontains '--no-track')) {
                Write-GuardDeny -Reason $noTrackReason -LogWord 'git worktree no-track'
            }
        }
    }
}

function Test-SedGuard {
    param([object[]]$Segments, [int]$Depth = 0)

    foreach ($segment in $Segments) {
        $words = @(Get-CommandWords -Words $segment.Words)
        $firstName = Get-CommandName $words[0]
        if ($firstName -in 'bash', 'sh' -and $Depth -lt 2) {
            for ($shellIndex = 1; $shellIndex -lt $words.Count - 1; $shellIndex++) {
                if ($words[$shellIndex] -cmatch '^-[A-Za-z]*c[A-Za-z]*$') {
                    $innerText = ($words[($shellIndex + 1)..($words.Count - 1)]) -join ' '
                    Test-SedGuard -Segments (ConvertTo-CommandSegments -CommandText $innerText) -Depth ($Depth + 1)
                    break
                }
            }
        }
        $isWrapped = $firstName -in $sedWrapperNames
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
    foreach ($commitSegment in $CommitSegments) {
        $words = $commitSegment.RestWords
        for ($wordIndex = 0; $wordIndex -lt $words.Count; $wordIndex++) {
            $word = $words[$wordIndex]
            $hasNextWord = $wordIndex + 1 -lt $words.Count
            if ($word -ceq '--') { break }
            if ($word -ceq '--message' -or $word -cmatch '^-[A-Za-z]*m$') {
                if ($hasNextWord) { $texts.Add($words[$wordIndex + 1]) }
                $wordIndex++
            } elseif ($word -cmatch '^--message=(.*)$') {
                $texts.Add($Matches[1])
            } elseif ($word -cmatch '^-m(.+)$') {
                $texts.Add($Matches[1])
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
    foreach ($heredocMatch in [regex]::Matches($CommandText, '(?ms)<<-?[ \t]*([''"]?)([A-Za-z_]\w*)\1[^\r\n]*\r?\n(?<body>.*?)^[ \t]*\2[ \t]*\r?$')) {
        $texts.Add($heredocMatch.Groups['body'].Value)
    }
    foreach ($hereStringMatch in [regex]::Matches($CommandText, '(?ms)@([''"])[ \t]*\r?\n(?<body>.*?)^\1@')) {
        $texts.Add($hereStringMatch.Groups['body'].Value)
    }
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

try {
    [Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
    $payloadText = [Console]::In.ReadToEnd()
    if ([string]::IsNullOrWhiteSpace($payloadText)) { exit 0 }

    $ruleFamily = switch -Regex ($Rule) {
        '^alias-' { 'alias' }
        '^git-' { 'git' }
        '^sed-in-place$' { 'sed' }
        '^attr-' { 'attr' }
        default { '' }
    }
    if (-not $ruleFamily) { exit 0 }

    $isCandidate = switch ($ruleFamily) {
        'alias' { $payloadText -match '(?i)function|filter' -or ($payloadText -match '"tool_name"\s*:\s*"(Edit|Write)"' -and $payloadText -match '(?i)\.(ps1|psm1)') }
        'git' { $payloadText -match '(?i)git' }
        'sed' { $payloadText -match '(?i)sed' }
        'attr' { $payloadText -match '(?i)git' -and $payloadText -match '(?i)commit' }
    }
    if (-not $isCandidate) { exit 0 }

    $payload = $payloadText | ConvertFrom-Json
    if (-not $payload) { exit 0 }
    $toolName = [string]$payload.tool_name
    $toolInput = $payload.tool_input
    $agentType = [string]$payload.agent_type
    if (-not $toolInput) { exit 0 }

    if ($ruleFamily -eq 'alias') {
        Test-AliasGuard
        exit 0
    }

    if ($toolName -notin 'Bash', 'PowerShell') { exit 0 }
    $commandText = [string]$toolInput.command
    if ([string]::IsNullOrWhiteSpace($commandText)) { exit 0 }

    $commandSegments = ConvertTo-CommandSegments -CommandText $commandText
    if ($ruleFamily -eq 'git') { Test-GitGuard -Segments $commandSegments }
    if ($ruleFamily -eq 'sed') { Test-SedGuard -Segments $commandSegments }
    if ($ruleFamily -eq 'attr') { Test-AttributionGuard -Segments $commandSegments }
} catch {
    Write-GuardLog 'ERROR' "$($_.Exception.GetType().FullName) at line $($_.InvocationInfo.ScriptLineNumber)"
    exit 0
}
exit 0
