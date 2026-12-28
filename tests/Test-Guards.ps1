#Requires -Version 7.2
[CmdletBinding()]
param(
    [string]$HooksRoot = (Join-Path $PSScriptRoot '..\claude-home\hooks')
)

$ErrorActionPreference = 'Stop'

$HooksRoot = (Resolve-Path -LiteralPath $HooksRoot).Path
$settingsPath = Join-Path $PSScriptRoot '..\claude-home\settings.json'
$throttleLimit = 4
$processTimeoutMilliseconds = 30000
$contextLine = 'This repo has a CodeGraph index'
$maximumHookContextLength = 9500
$attributionLine = 'Co-Authored-By: Someone <someone@example.com>'
$loopCommand = 'for i in 1; do x=$(echo loop); echo "$x"; done'

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$root = Join-Path ([System.IO.Path]::GetTempPath()) ('guards-' + [guid]::NewGuid().ToString('N'))
if ($root -match '[&|<>^%!(),;=\s"]') {
    throw "The temporary root '$root' has whitespace or a cmd.exe character. codegraph-init.ps1 skips such a root. Set TEMP to another folder."
}

$project = Join-Path $root 'project'
$initRepository = Join-Path $root 'initrepo'
$pwshPath = (Get-Process -Id $PID).Path
$gitPath = (Get-Command git -CommandType Application | Select-Object -First 1).Source
$basePath = @((Split-Path -Parent $pwshPath), (Join-Path $env:SystemRoot 'System32')) -join ';'
$paths = @{
    base    = $basePath
    init    ="$(Join-Path $root 'bin-init');$(Split-Path -Parent $gitPath);$basePath"
}

function New-TestFile {
    param([string]$Path, [string]$Content = '')

    New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force | Out-Null
    Set-Content -LiteralPath $Path -Value $Content -Encoding utf8NoBOM
}

function New-Step {
    param(
        [string]$Script,
        [string[]]$Arguments = @(),
        [string]$InputText,
        [ValidateSet('deny', 'allow', 'context', 'message')][string]$Expect,
        [string[]]$Contains = @(),
        [string[]]$Excludes = @(),
        [string[]]$LogContains = @(),
        [string]$PathName = 'base',
        [string]$ExpectedText,
        [switch]$ErrorLogExpected
    )

    return @{
        Script           = $Script
        Arguments        = $Arguments
        InputText        = $InputText
        Expect           = $Expect
        Contains         = $Contains
        Excludes         = $Excludes
        LogContains      = $LogContains
        Path             = $paths[$PathName]
        ExpectedText     = $ExpectedText
        ErrorLogExpected = [bool]$ErrorLogExpected
    }
}

function New-Payload {
    param([string]$ToolName, [hashtable]$ToolInput, [string]$AgentType)

    $payload = [ordered]@{
        session_id = [guid]::NewGuid().ToString('N')
        cwd        = $project
        tool_name  = $ToolName
        tool_input = $ToolInput
    }
    if ($AgentType) {
        $payload['agent_type'] = $AgentType
        $payload['agent_id'] = "agent-$AgentType"
    }
    return $payload | ConvertTo-Json -Depth 6 -Compress
}

$toolScript = Join-Path $HooksRoot 'tool-guard.ps1'
$cases = [System.Collections.Generic.List[hashtable]]::new()

function Add-Case {
    param([string]$Name, [hashtable[]]$Steps)

    $cases.Add(@{ Name = $Name; Steps = $Steps })
}

function Add-ToolCase {
    param(
        [string]$Name,
        [string]$Expect,
        [hashtable]$ToolInput,
        [string]$ToolName = 'Bash',
        [string]$AgentType,
        [string]$Tag,
        [string]$Script = $toolScript,
        [string[]]$Contains = @(),
        [string[]]$LogContains = @()
    )

    $payload = New-Payload -ToolName $ToolName -ToolInput $ToolInput -AgentType $AgentType
    $arguments = @(if ($Tag) { $Tag })
    Add-Case "tool: $Name" (New-Step -Script $Script -Arguments $arguments -InputText $payload -Expect $Expect -Contains $Contains -LogContains $LogContains)
}

function Invoke-TestInstaller {
    param([string]$ProfileRoot)

    $isInsideTestRoot = $ProfileRoot.StartsWith($root + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)
    if (-not $isInsideTestRoot -or $ProfileRoot -eq $env:USERPROFILE) { throw "'$ProfileRoot' is not a test profile. The installer does not start." }

    $childCommand = 'if ($env:USERPROFILE -cne $env:GUARDS_TEST_PROFILE) { [Console]::Error.WriteLine("USERPROFILE is not the test profile"); exit 97 }; & $env:GUARDS_TEST_INSTALLER -UseSavedSwitches'
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($pwshPath)
    foreach ($argument in '-NoProfile', '-NonInteractive', '-Command', $childCommand) { $startInfo.ArgumentList.Add($argument) }
    $startInfo.Environment['USERPROFILE'] = $ProfileRoot
    $startInfo.Environment['GUARDS_TEST_PROFILE'] = $ProfileRoot
    $startInfo.Environment['GUARDS_TEST_INSTALLER'] = Join-Path $PSScriptRoot '..\install.ps1'
    $startInfo.Environment['PATH'] = "$(Split-Path -Parent $gitPath);$basePath"
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true

    $process = [System.Diagnostics.Process]::Start($startInfo)
    $outputTask = $process.StandardOutput.ReadToEndAsync()
    $errorTask = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit($processTimeoutMilliseconds)) {
        $process.Kill($true)
        return @{ ExitCode = 'timeout'; ErrorText = '' }
    }
    $null = $outputTask.Result
    return @{ ExitCode = $process.ExitCode; ErrorText = $errorTask.Result.Trim() }
}

function Test-Upgrade {
    $profileRoot = Join-Path $root 'upgrade'
    $claudeHome = Join-Path $profileRoot '.claude'
    $claudeHomeSlashes = $claudeHome -replace '\\', '/'
    $settingsFile = Join-Path $claudeHome 'settings.json'

    $newHandler = {
        param([string]$ScriptName, [string[]]$ScriptArguments = @())
        [ordered]@{
            type    = 'command'
            command = 'pwsh'
            args    = @('-NoProfile', '-NonInteractive', '-File', "$claudeHomeSlashes/hooks/$ScriptName") + $ScriptArguments
            timeout = 30
        }
    }
    $guardPre = & $newHandler 'codegraph-search-guard.ps1' 'pre'
    $userHookPath = 'C:/user-hooks/my-hook.ps1'
    $userHook = [ordered]@{ type = 'command'; command = 'pwsh'; args = @('-NoProfile', '-File', $userHookPath) }
    $oldSettings = [ordered]@{
        hooks = [ordered]@{
            PreToolUse    = @(
                [ordered]@{ matcher = 'Grep|Glob|Bash|PowerShell'; hooks = @($guardPre) }
                [ordered]@{ matcher = 'Bash'; hooks = @($guardPre) }
                [ordered]@{ matcher = 'PowerShell'; hooks = @($guardPre) }
                [ordered]@{ matcher = 'Grep|Glob'; hooks = @($guardPre, $userHook) }
                [ordered]@{ matcher = 'Bash|PowerShell'; hooks = @($guardPre, (& $newHandler 'tool-guard.ps1')) }
            )
            PostToolUse   = @(
                [ordered]@{ matcher = 'mcp__codegraph__codegraph_explore'; hooks = @(& $newHandler 'codegraph-search-guard.ps1' 'post') }
            )
            SubagentStart = @(
                [ordered]@{ matcher = '^(?!(Explore|explore-web|git|devops|pr-reviewer|claude-code-guide|statusline-setup)$)'; hooks = @(& $newHandler 'subagent-rules.ps1') }
            )
        }
    }
    New-TestFile $settingsFile ($oldSettings | ConvertTo-Json -Depth 10)

    $retiredFiles = 'hooks\codegraph-search-guard.ps1', 'CLAUDE-SUBAGENT.md'
    foreach ($relativePath in $retiredFiles) {
        New-TestFile (Join-Path $claudeHome $relativePath) 'retired file'
    }
    $installState = [ordered]@{
        switches       = [ordered]@{ SkipStatusLine = $false; SkipMcp = $true; SkipOutputStyle = $false; SkipAutoUpdate = $false }
        installedFiles = $retiredFiles
    }
    New-TestFile (Join-Path $claudeHome 'team-setup\install-state.json') ($installState | ConvertTo-Json -Depth 5)
    foreach ($statePath in 'codegraph-search-guard\x.open', 'codegraph-search-guard.log', 'codegraph-search-guard.log.1') {
        New-TestFile (Join-Path $claudeHome "team-setup\$statePath") 'old state'
    }

    $firstRun = Invoke-TestInstaller $profileRoot
    if ($firstRun.ExitCode -ne 0) { return "first run exit code $($firstRun.ExitCode): $($firstRun.ErrorText)" }

    $settingsText = Get-Content -Raw -LiteralPath $settingsFile
    if ($settingsText.Contains('codegraph-search-guard')) { 'settings.json still names codegraph-search-guard' }
    $newSettings = $settingsText | ConvertFrom-Json -AsHashtable
    $handlers = @($newSettings['hooks'].Values | ForEach-Object { $_ } | ForEach-Object { $_['hooks'] })
    $subagentCount = @($handlers | Where-Object { "$claudeHomeSlashes/hooks/subagent-rules.ps1" -in @($_['args']) }).Count
    if ($subagentCount -ne 1) { "subagent-rules.ps1 handlers: $subagentCount, expected 1" }
    $toolGuardCount = @($handlers | Where-Object { @($_['args'])[-1] -ceq "$claudeHomeSlashes/hooks/tool-guard.ps1" }).Count
    if ($toolGuardCount -ne 1) { "tool-guard.ps1 handlers with no tag: $toolGuardCount, expected 1" }
    $userGroups = @($newSettings['hooks']['PreToolUse'] | Where-Object { $_['matcher'] -ceq 'Grep|Glob' })
    if (@($userGroups | ForEach-Object { $_['hooks'] } | Where-Object { $userHookPath -in @($_['args']) }).Count -ne 1) { 'the hook of the user is gone' }
    foreach ($retiredPath in 'hooks\codegraph-search-guard.ps1', 'CLAUDE-SUBAGENT.md', 'team-setup\codegraph-search-guard', 'team-setup\codegraph-search-guard.log', 'team-setup\codegraph-search-guard.log.1') {
        if (Test-Path -LiteralPath (Join-Path $claudeHome $retiredPath)) { "$retiredPath still exists" }
    }

    $hashBefore = (Get-FileHash -LiteralPath $settingsFile).Hash
    $secondRun = Invoke-TestInstaller $profileRoot
    if ($secondRun.ExitCode -ne 0) { "second run exit code $($secondRun.ExitCode): $($secondRun.ErrorText)" }
    if ((Get-FileHash -LiteralPath $settingsFile).Hash -ne $hashBefore) { 'the second run changed settings.json' }
}

$failures = [System.Collections.Generic.List[string]]::new()
$passedCount = 0
try {
    New-TestFile (Join-Path $project 'msg.txt') "Subject`n`n$attributionLine"
    New-TestFile (Join-Path $root 'bin-init\codegraph.cmd') "@echo off`r`nmkdir `"%~3\.codegraph`"`r`ntype nul > `"%~3\.codegraph\codegraph.db`""
    & $gitPath init --quiet $initRepository
    if ($LASTEXITCODE -ne 0) { throw "git init failed with exit code $LASTEXITCODE." }

    foreach ($shell in 'Bash', 'PowerShell') {
        Add-ToolCase "$shell git commit" deny @{ command = 'git commit -m x' } -ToolName $shell -LogContains '(rule git)'
        foreach ($command in 'git status', 'git checkout main') {
            Add-ToolCase "$shell $command" allow @{ command = $command } -ToolName $shell
        }
        foreach ($command in 'git checkout -- a.txt', 'git rm --cached a.txt', 'git branch -m x') {
            Add-ToolCase "$shell $command" deny @{ command = $command } -ToolName $shell
        }
        Add-ToolCase "$shell sed -i" deny @{ command = 'sed -i s/a/b/ a.txt' } -ToolName $shell
    }
    Add-ToolCase 'git agent can commit' allow @{ command = 'git commit -m x' } -AgentType 'git'
    Add-ToolCase 'attribution line in -m' deny @{ command = "git commit -m `"Subject`n`n$attributionLine`"" } -AgentType 'git' -LogContains '(rule attr)'
    Add-ToolCase 'attribution line in a heredoc' deny @{ command = "git commit -F - <<EOF`nSubject`n`n$attributionLine`nEOF" } -AgentType 'git' -LogContains '(rule attr)'
    Add-ToolCase 'attribution line in a -F file' deny @{ command = 'git commit -F msg.txt' } -AgentType 'git' -LogContains '(rule attr)'
    Add-ToolCase 'git reset inside a loop' deny @{ command = 'for d in a b; do git -C $d reset --hard; done' }
    Add-ToolCase 'git commit inside bash -c' deny @{ command = 'bash -c "git commit -m x"' }
    $worktreeCommand = 'git worktree add -b x ../x origin/master'
    Add-ToolCase 'git agent worktree from a remote ref' deny @{ command = $worktreeCommand } -AgentType 'git' -Contains '--no-track'
    Add-ToolCase 'git agent worktree with --no-track' allow @{ command = 'git worktree add --no-track -b x ../x origin/master' } -AgentType 'git'
    Add-ToolCase 'xargs sed -i' deny @{ command = 'ls | xargs sed -i s/a/b/' }
    Add-ToolCase 'sed -n' allow @{ command = 'sed -n 1p a.txt' }
    Add-ToolCase 'sed -i as echo text' allow @{ command = 'echo "sed -i"' }
    Add-ToolCase 'alias function in pwsh -c' deny @{ command = 'pwsh -c "function ls { 1 }"' }
    Add-ToolCase 'Verb-Noun function in pwsh -c' allow @{ command = 'pwsh -c "function Get-Thing { 1 }"' }
    Add-ToolCase 'loop with a command substitution' allow @{ command = $loopCommand }
    Add-ToolCase 'PowerShell alias function' deny @{ command = 'function sc { 1 }' } -ToolName 'PowerShell' -LogContains '(rule alias)'
    Add-ToolCase 'PowerShell parameter case' deny @{ command = 'function Get-Thing { param([string]$Service) $service = 1 }' } -ToolName 'PowerShell' -LogContains 'param-case'

    $aliasContent = 'function ls { 1 }'
    Add-ToolCase 'Write of a .ps1 with an alias function' deny @{ file_path = (Join-Path $project 'a.ps1'); content = $aliasContent } -ToolName 'Write' -Tag 'alias-file-ps1' -LogContains '(rule alias-file-ps1)'
    Add-ToolCase 'Write of the same text to a .txt' allow @{ file_path = (Join-Path $project 'a.txt'); content = $aliasContent } -ToolName 'Write' -Tag 'alias-file-ps1'
    $definesAliasPath = Join-Path $project 'defines-alias.ps1'
    New-TestFile $definesAliasPath "function ls { 1 }`n`$count = 1"
    Add-ToolCase 'Edit of a .ps1 that already defines the alias' allow @{ file_path = $definesAliasPath; old_string = '$count = 1'; new_string = '$count = 2' } -ToolName 'Edit' -Tag 'alias-edit-ps1'

    Add-Case 'tool: empty input' (New-Step -Script $toolScript -InputText '' -Expect allow)
    Add-Case 'tool: invalid JSON' (New-Step -Script $toolScript -InputText '{"command": "git' -Expect allow -ErrorLogExpected)

    Add-ToolCase 'three guards match and the call gets one deny' deny @{ command = 'function ls { 1 }; git commit -m x; sed -i s/a/b/ a.txt' } -ToolName 'PowerShell'

    $toolScriptText = Get-Content -Raw -LiteralPath $toolScript
    $guardStart = 'function Test-AliasGuard {'
    if (-not $toolScriptText.Contains($guardStart)) { throw "tool-guard.ps1 has no '$guardStart'." }
    $brokenScript = Join-Path $root 'broken\tool-guard.ps1'
    New-TestFile $brokenScript $toolScriptText.Replace($guardStart, "$guardStart`n    throw 'broken guard'")
    Add-ToolCase 'an error in one guard does not stop the next guard' deny @{ command = 'function Get-Thing { 1 }; git commit -m x' } -ToolName 'PowerShell' -Script $brokenScript -LogContains '[ERROR]', '(rule git)'

    $rulesText = Get-Content -Raw -LiteralPath (Join-Path $HooksRoot '..\CLAUDE-MAIN.md')
    $startPayload = @{ session_id = 'start'; cwd = $project; hook_event_name = 'SessionStart' } | ConvertTo-Json -Compress
    Add-Case 'session: main-session-rules prints only CLAUDE-MAIN.md' (New-Step -Script (Join-Path $HooksRoot 'main-session-rules.ps1') -InputText $startPayload -Expect context -ExpectedText $rulesText)
    $initPayload = @{ session_id = 'start'; cwd = $initRepository; hook_event_name = 'SessionStart' } | ConvertTo-Json -Compress
    Add-Case 'session: codegraph-init reports a new index with no context line' (New-Step -Script (Join-Path $HooksRoot 'codegraph-init.ps1') -InputText $initPayload -Expect message -PathName 'init' -Contains 'CodeGraph indexed' -Excludes $contextLine, 'additionalContext')

    $codeSearchText = Get-Content -Raw -LiteralPath (Join-Path $HooksRoot '..\team-rules\shared\code-search.md')
    $subagentScript = Join-Path $HooksRoot 'subagent-rules.ps1'
    foreach ($agentType in 'Explore', 'dotnet-developer') {
        $subagentPayload = @{ session_id = 'start'; cwd = $project; hook_event_name = 'SubagentStart'; agent_type = $agentType } | ConvertTo-Json -Compress
        Add-Case "session: subagent-rules gives code-search.md to $agentType" (New-Step -Script $subagentScript -InputText $subagentPayload -Expect context -ExpectedText $codeSearchText)
    }
    $exemptPayload = @{ session_id = 'start'; cwd = $project; hook_event_name = 'SubagentStart'; agent_type = 'git' } | ConvertTo-Json -Compress
    Add-Case 'session: subagent-rules prints nothing for git' (New-Step -Script $subagentScript -InputText $exemptPayload -Expect allow)

    $indexedCases = for ($caseIndex = 0; $caseIndex -lt $cases.Count; $caseIndex++) {
        @{ Case = $cases[$caseIndex]; Profile = Join-Path $root "profiles\$caseIndex" }
    }

    $results = $indexedCases | ForEach-Object -ThrottleLimit $throttleLimit -Parallel {
        $ErrorActionPreference = 'Stop'
        $case = $_.Case
        $profileRoot = $_.Profile
        $stateRoot = Join-Path $profileRoot '.claude\team-setup'
        New-Item -ItemType Directory -Path $stateRoot -Force | Out-Null
        $problems = [System.Collections.Generic.List[string]]::new()

        $stepNumber = 0
        foreach ($step in $case.Steps) {
            $stepNumber++
            $startInfo = [System.Diagnostics.ProcessStartInfo]::new($using:pwshPath)
            foreach ($argument in @('-NoProfile', '-NonInteractive', '-File', $step.Script) + @($step.Arguments)) { $startInfo.ArgumentList.Add($argument) }
            $startInfo.Environment['USERPROFILE'] = $profileRoot
            $startInfo.Environment['PATH'] = $step.Path
            $startInfo.UseShellExecute = $false
            $startInfo.RedirectStandardInput = $true
            $startInfo.RedirectStandardOutput = $true
            $startInfo.RedirectStandardError = $true
            $startInfo.StandardInputEncoding = [System.Text.UTF8Encoding]::new($false)
            $startInfo.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)

            Get-ChildItem -LiteralPath $stateRoot -Filter '*.log' | Remove-Item -Force
            $process = [System.Diagnostics.Process]::Start($startInfo)
            $outputTask = $process.StandardOutput.ReadToEndAsync()
            $errorTask = $process.StandardError.ReadToEndAsync()
            $process.StandardInput.Write($step.InputText)
            $process.StandardInput.Close()
            if (-not $process.WaitForExit($using:processTimeoutMilliseconds)) {
                $process.Kill($true)
                $problems.Add("step $stepNumber timed out")
                break
            }
            $output = $outputTask.Result.Trim()
            $errorOutput = $errorTask.Result.Trim()
            $logText = (Get-ChildItem -LiteralPath $stateRoot -Filter '*.log' | Get-Content -Raw) -join "`n"

            if ($process.ExitCode -ne 0) { $problems.Add("step $stepNumber exit code $($process.ExitCode)") }
            if ($errorOutput) { $problems.Add("step $stepNumber wrote to stderr: $errorOutput") }
            if (-not $step.ErrorLogExpected -and -not ($step.LogContains -contains '[ERROR]') -and $logText.Contains('[ERROR]')) { $problems.Add("step $stepNumber logged an error: $($logText.Trim())") }

            $checkedText = $output
            if ($step.Expect -eq 'allow') {
                if ($output) { $problems.Add("step $stepNumber expected allow, got: $output") }
            } else {
                $json = $null
                if ($output -and $output -notmatch "`n") {
                    try { $json = $output | ConvertFrom-Json } catch { $json = $null }
                }
                if (-not $json) {
                    $problems.Add("step $stepNumber expected $($step.Expect) as one JSON object, got: '$output'")
                } elseif ($step.Expect -eq 'deny') {
                    if ($json.hookSpecificOutput.permissionDecision -cne 'deny') { $problems.Add("step $stepNumber expected deny, got: $output") }
                    $checkedText = [string]$json.hookSpecificOutput.permissionDecisionReason
                } elseif ($step.Expect -eq 'context' -and [string]$json.hookSpecificOutput.additionalContext -cne $step.ExpectedText) {
                    $problems.Add("step $stepNumber additionalContext differs from the expected text")
                }
            }
            foreach ($text in $step.Contains) {
                if (-not $checkedText.Contains($text)) { $problems.Add("step $stepNumber output lacks '$text': '$checkedText'") }
            }
            foreach ($text in $step.Excludes) {
                if ($checkedText.Contains($text)) { $problems.Add("step $stepNumber output must not hold '$text'") }
            }
            foreach ($text in $step.LogContains) {
                if (-not $logText.Contains($text)) { $problems.Add("step $stepNumber log lacks '$text'") }
            }
        }
        [pscustomobject]@{ Name = $case.Name; Problems = $problems.ToArray() }
    }

    foreach ($result in $results) {
        if ($result.Problems.Count -eq 0) { $passedCount++ } else { $failures.Add("$($result.Name): $($result.Problems -join '; ')") }
    }

    $settings = Get-Content -Raw -LiteralPath $settingsPath | ConvertFrom-Json -AsHashtable
    $preToolGroups = @($settings['hooks']['PreToolUse'])
    $shellGroups = @($preToolGroups | Where-Object { $_['matcher'] -ceq 'Bash|PowerShell' })
    $shellHooks = @($shellGroups | ForEach-Object { $_['hooks'] })
    $handlerTexts = @($shellHooks | ForEach-Object { (@($_['args']) | Select-Object -Skip 3) -join ' ' } | Sort-Object)
    $expectedHandlerTexts = @('{{CLAUDE_HOME}}/hooks/tool-guard.ps1')
    $subagentGroups = @($settings['hooks']['SubagentStart'])
    $subagentMatcher = [string]$subagentGroups[0]['matcher']
    $matchedTypes = 'Explore', 'reviewer', 'general-purpose'
    $skippedTypes = 'explore-web', 'git', 'devops', 'pr-reviewer', 'claude-code-guide', 'statusline-setup'
    $claudeHomeSource = Split-Path -Parent $settingsPath
    $hookScriptPaths = @($settings['hooks'].Values | ForEach-Object { $_ } | ForEach-Object { $_['hooks'] } | ForEach-Object { $_['args'] } |
        Where-Object { $_ -is [string] -and $_.StartsWith('{{CLAUDE_HOME}}/') } |
        ForEach-Object { $_.Substring('{{CLAUDE_HOME}}/'.Length) } | Sort-Object -Unique)
    $missingHookScripts = @($hookScriptPaths | Where-Object { -not (Test-Path -LiteralPath (Join-Path $claudeHomeSource $_) -PathType Leaf) })
    $skillOverrides = $settings['skillOverrides']
    $expectedSkills = 'computer-use', 'deep-research', 'docs', 'google-workspace', 'import-memory', 'morning' | ForEach-Object { "anthropic-skills:$_" }
    $staticChecks = [ordered]@{
        'settings: one Bash|PowerShell group'              = $shellGroups.Count -eq 1
        'settings: 1 handler, for tool-guard.ps1'          = ($handlerTexts -join '|') -ceq ($expectedHandlerTexts -join '|')
        'settings: no handler has an if rule'              = @($shellHooks | Where-Object { $_.Contains('if') }).Count -eq 0
        'settings: no Bash or PowerShell group'            = @($preToolGroups | Where-Object { $_['matcher'] -cin 'Bash', 'PowerShell' }).Count -eq 0
        'settings: disableWorkflows is true'               = $settings['disableWorkflows'] -eq $true
        'settings: skillOverrides names the 6 skills'      = (@($skillOverrides.Keys | Sort-Object) -join '|') -ceq ($expectedSkills -join '|')
        'settings: each override is user-invocable-only'   = @($skillOverrides.Values | Where-Object { $_ -cne 'user-invocable-only' }).Count -eq 0
        'settings: syncClaudeAiSkills is not set'          = -not $settings.Contains('syncClaudeAiSkills')
        'settings: SubagentStart skips only exempt types'  = $subagentGroups.Count -eq 1 -and
            @($matchedTypes | Where-Object { $_ -cnotmatch $subagentMatcher }).Count -eq 0 -and
            @($skippedTypes | Where-Object { $_ -cmatch $subagentMatcher }).Count -eq 0
        "settings: each hook script exists $missingHookScripts" = $hookScriptPaths.Count -gt 0 -and $missingHookScripts.Count -eq 0
        "code-search.md: $maximumHookContextLength characters or less" = $codeSearchText.Length -le $maximumHookContextLength
    }
    foreach ($check in $staticChecks.GetEnumerator()) {
        if ($check.Value) { $passedCount++ } else { $failures.Add($check.Key) }
    }

    $upgradeProblems = @(Test-Upgrade)
    if ($upgradeProblems.Count -eq 0) { $passedCount++ } else { $failures.Add("upgrade: an install removes the search guard: $($upgradeProblems -join '; ')") }
} finally {
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}

foreach ($failure in $failures) { Write-Host "FAIL $failure" }
Write-Host ('Passed {0}, failed {1}, skipped 0, in {2:n1} s' -f $passedCount, $failures.Count, $stopwatch.Elapsed.TotalSeconds)
if ($failures.Count -gt 0) { exit 1 }
exit 0
