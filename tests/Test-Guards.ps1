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
$exploreDenyText = 'Send this search to the `Explore` agent'
$codeGraphDenyText = 'Call the `codegraph_explore` tool first'
$attributionLine = 'Co-Authored-By: Someone <someone@example.com>'
$loopCommand = 'for i in 1; do x=$(echo loop); echo "$x"; done'

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$root = Join-Path ([System.IO.Path]::GetTempPath()) ('guards-' + [guid]::NewGuid().ToString('N'))
if ($root -match '[&|<>^%!(),;=\s"]') {
    throw "The temporary root '$root' has whitespace or a cmd.exe character. The search guard skips such a root. Set TEMP to another folder."
}

$indexed = Join-Path $root 'indexed'
$plain = Join-Path $root 'plain'
$initRepository = Join-Path $root 'initrepo'
$pwshPath = (Get-Process -Id $PID).Path
$gitPath = (Get-Command git -CommandType Application | Select-Object -First 1).Source
$basePath = @((Split-Path -Parent $pwshPath), (Join-Path $env:SystemRoot 'System32')) -join ';'
$paths = @{
    stub    = "$(Join-Path $root 'bin');$basePath"
    empty   = "$(Join-Path $root 'bin-empty');$basePath"
    nostub  = $basePath
    init    = "$(Join-Path $root 'bin-init');$(Split-Path -Parent $gitPath);$basePath"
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
        [string]$PathName = 'stub',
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
    param([string]$ToolName, [hashtable]$ToolInput, [string]$AgentType, [string]$WorkingDirectory = $indexed, [string]$SessionId = [guid]::NewGuid().ToString('N'))

    $payload = [ordered]@{
        session_id = $SessionId
        cwd        = $WorkingDirectory
        tool_name  = $ToolName
        tool_input = $ToolInput
    }
    if ($AgentType) {
        $payload['agent_type'] = $AgentType
        $payload['agent_id'] = "agent-$AgentType"
    }
    return $payload | ConvertTo-Json -Depth 6 -Compress
}

$searchScript = Join-Path $HooksRoot 'codegraph-search-guard.ps1'
$toolScript = Join-Path $HooksRoot 'tool-guard.ps1'
$cases = [System.Collections.Generic.List[hashtable]]::new()

function Add-Case {
    param([string]$Name, [hashtable[]]$Steps)

    $cases.Add(@{ Name = $Name; Steps = $Steps })
}

function Add-SearchCase {
    param(
        [string]$Name,
        [string]$Expect,
        [hashtable]$ToolInput,
        [string]$ToolName = 'Bash',
        [string]$AgentType,
        [string]$WorkingDirectory = $indexed,
        [string]$PathName = 'stub',
        [string[]]$Contains = @(),
        [string[]]$Excludes = @(),
        [string[]]$LogContains = @()
    )

    $payload = New-Payload -ToolName $ToolName -ToolInput $ToolInput -AgentType $AgentType -WorkingDirectory $WorkingDirectory
    Add-Case "search: $Name" (New-Step -Script $searchScript -Arguments 'pre' -InputText $payload -Expect $Expect -PathName $PathName -Contains $Contains -Excludes $Excludes -LogContains $LogContains)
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

$failures = [System.Collections.Generic.List[string]]::new()
$passedCount = 0
try {
    New-TestFile (Join-Path $indexed '.codegraph\codegraph.db')
    New-TestFile (Join-Path $indexed 'src\OrderService.cs') 'class OrderService { int total; }'
    New-TestFile (Join-Path $indexed 'docs\notes.md') 'total'
    New-TestFile (Join-Path $indexed 'msg.txt') "Subject`n`n$attributionLine"
    New-Item -ItemType Directory -Path (Join-Path $indexed '.git'), (Join-Path $plain '.git') -Force | Out-Null
    New-TestFile (Join-Path $plain 'src\OrderService.cs') 'class OrderService { }'
    New-TestFile (Join-Path $root 'bin\codegraph.cmd') "@echo off`r`necho {`"fileCount`":3}"
    New-TestFile (Join-Path $root 'bin-empty\codegraph.cmd') "@echo off`r`necho {`"fileCount`":0}"
    New-TestFile (Join-Path $root 'bin-init\codegraph.cmd') "@echo off`r`nmkdir `"%~3\.codegraph`"`r`ntype nul > `"%~3\.codegraph\codegraph.db`""
    & $gitPath init --quiet $initRepository
    if ($LASTEXITCODE -ne 0) { throw "git init failed with exit code $LASTEXITCODE." }

    $symbolSearch = @{ command = 'grep -rn OrderService .' }

    Add-SearchCase 'main session is sent to Explore' deny $symbolSearch -Contains $exploreDenyText -LogContains 'Denied Bash'
    foreach ($agentType in 'Explore', 'reviewer', 'markdown-developer') {
        Add-SearchCase "subagent $agentType is sent to codegraph_explore" deny $symbolSearch -AgentType $agentType -Contains $codeGraphDenyText, 'OrderService' -Excludes 'Send this search'
    }
    Add-SearchCase 'git agent is exempt' allow $symbolSearch -AgentType 'git'
    Add-SearchCase 'devops agent is exempt' allow $symbolSearch -AgentType 'devops'
    Add-SearchCase 'repo with no index' allow $symbolSearch -WorkingDirectory $plain
    Add-SearchCase 'codegraph is not on PATH' allow $symbolSearch -PathName 'nostub'
    Add-SearchCase 'index with 0 files' allow $symbolSearch -PathName 'empty'
    Add-SearchCase 'grep inside a loop' deny @{ command = 'for f in src; do grep -rn orderTotal $f; done' }
    Add-SearchCase 'loop with no search' allow @{ command = $loopCommand }
    Add-SearchCase 'grep of an existing file' allow @{ command = 'grep -n total src/OrderService.cs' }
    Add-SearchCase 'grep of a folder with no code file' allow @{ command = 'grep -rn total docs' }
    Add-SearchCase 'grep of a config key' allow @{ command = 'grep -rn CHECK_CLIENT_CERTIFICATE .' }
    Add-SearchCase 'grep limited to Markdown' allow @{ command = 'grep -rn total --include=*.md .' }
    Add-SearchCase 'sed line range' allow @{ command = "sed -n '10,40p' src/OrderService.cs" }
    Add-SearchCase 'grep text in a heredoc body' allow @{ command = "cat <<EOF`ngrep -rn total .`nEOF" }
    Add-SearchCase 'Grep tool with no glob' deny @{ pattern = 'OrderService' } -ToolName 'Grep'
    Add-SearchCase 'Grep tool limited to Markdown' allow @{ pattern = 'OrderService'; glob = '*.md' } -ToolName 'Grep'
    Add-SearchCase 'Glob of all code files' deny @{ pattern = '**/*.cs' } -ToolName 'Glob'
    Add-SearchCase 'Glob of one class name' allow @{ pattern = '**/OrderService*.cs' } -ToolName 'Glob'
    Add-SearchCase 'recursive Get-ChildItem' deny @{ command = 'Get-ChildItem -Recurse -Filter *.cs' } -ToolName 'PowerShell'
    Add-SearchCase 'Get-ChildItem piped to Select-String' deny @{ command = 'Get-ChildItem -Path src -Recurse -Filter *.cs | Select-String OrderService' } -ToolName 'PowerShell'
    Add-SearchCase 'git grep in PowerShell' deny @{ command = 'git grep -n OrderService' } -ToolName 'PowerShell'
    Add-SearchCase 'PowerShell command with no search' allow @{ command = 'Get-Date' } -ToolName 'PowerShell'

    $session = [guid]::NewGuid().ToString('N')
    $searchPayload = New-Payload -ToolName 'Bash' -ToolInput $symbolSearch -SessionId $session
    Add-Case 'search: the second identical search runs' @(
        New-Step -Script $searchScript -Arguments 'pre' -InputText $searchPayload -Expect deny
        New-Step -Script $searchScript -Arguments 'pre' -InputText $searchPayload -Expect allow
    )
    foreach ($queriedName in 'Invoice', 'OrderService') {
        $session = [guid]::NewGuid().ToString('N')
        $searchPayload = New-Payload -ToolName 'Bash' -ToolInput $symbolSearch -SessionId $session
        $postPayload = New-Payload -ToolName 'mcp__codegraph__codegraph_explore' -ToolInput @{ query = $queriedName } -SessionId $session
        $steps = @(New-Step -Script $searchScript -Arguments 'post' -InputText $postPayload -Expect allow)
        if ($queriedName -eq 'OrderService') {
            $steps += New-Step -Script $searchScript -Arguments 'pre' -InputText $searchPayload -Expect allow
        } else {
            $steps += New-Step -Script $searchScript -Arguments 'pre' -InputText $searchPayload -Expect deny -Contains 'OrderService'
            $steps += New-Step -Script $searchScript -Arguments 'pre' -InputText $searchPayload -Expect allow
        }
        Add-Case "search: after codegraph_explore of $queriedName" $steps
    }

    Add-Case 'search: empty input' (New-Step -Script $searchScript -Arguments 'pre' -InputText '' -Expect allow)
    Add-Case 'search: invalid JSON' (New-Step -Script $searchScript -Arguments 'pre' -InputText '{"command": "grep' -Expect allow -ErrorLogExpected)
    $noSessionPayload = New-Payload -ToolName 'Bash' -ToolInput $symbolSearch -SessionId ''
    Add-Case 'search: no session_id' (New-Step -Script $searchScript -Arguments 'pre' -InputText $noSessionPayload -Expect allow)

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
    Add-ToolCase 'Write of a .ps1 with an alias function' deny @{ file_path = (Join-Path $indexed 'a.ps1'); content = $aliasContent } -ToolName 'Write' -Tag 'alias-file-ps1' -LogContains '(rule alias-file-ps1)'
    Add-ToolCase 'Write of the same text to a .txt' allow @{ file_path = (Join-Path $indexed 'a.txt'); content = $aliasContent } -ToolName 'Write' -Tag 'alias-file-ps1'
    $definesAliasPath = Join-Path $indexed 'defines-alias.ps1'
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
    $startPayload = @{ session_id = 'start'; cwd = $indexed; hook_event_name = 'SessionStart' } | ConvertTo-Json -Compress
    Add-Case 'session: main-session-rules prints only CLAUDE-MAIN.md' (New-Step -Script (Join-Path $HooksRoot 'main-session-rules.ps1') -InputText $startPayload -Expect context -ExpectedText $rulesText)
    $initPayload = @{ session_id = 'start'; cwd = $initRepository; hook_event_name = 'SessionStart' } | ConvertTo-Json -Compress
    Add-Case 'session: codegraph-init reports a new index with no context line' (New-Step -Script (Join-Path $HooksRoot 'codegraph-init.ps1') -InputText $initPayload -Expect message -PathName 'init' -Contains 'CodeGraph indexed' -Excludes $contextLine, 'additionalContext')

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
                    $problems.Add("step $stepNumber additionalContext differs from CLAUDE-MAIN.md")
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
    $expectedHandlerTexts = '{{CLAUDE_HOME}}/hooks/codegraph-search-guard.ps1 pre', '{{CLAUDE_HOME}}/hooks/tool-guard.ps1'
    $skillOverrides = $settings['skillOverrides']
    $expectedSkills = 'computer-use', 'deep-research', 'docs', 'google-workspace', 'import-memory', 'morning' | ForEach-Object { "anthropic-skills:$_" }
    $staticChecks = [ordered]@{
        'settings: one Bash|PowerShell group'              = $shellGroups.Count -eq 1
        'settings: 2 handlers, one for each script'        = ($handlerTexts -join '|') -ceq ($expectedHandlerTexts -join '|')
        'settings: no handler has an if rule'              = @($shellHooks | Where-Object { $_.Contains('if') }).Count -eq 0
        'settings: no Bash or PowerShell group'            = @($preToolGroups | Where-Object { $_['matcher'] -cin 'Bash', 'PowerShell' }).Count -eq 0
        'settings: disableWorkflows is true'               = $settings['disableWorkflows'] -eq $true
        'settings: skillOverrides names the 6 skills'      = (@($skillOverrides.Keys | Sort-Object) -join '|') -ceq ($expectedSkills -join '|')
        'settings: each override is user-invocable-only'   = @($skillOverrides.Values | Where-Object { $_ -cne 'user-invocable-only' }).Count -eq 0
        'settings: syncClaudeAiSkills is not set'          = -not $settings.Contains('syncClaudeAiSkills')
    }
    foreach ($check in $staticChecks.GetEnumerator()) {
        if ($check.Value) { $passedCount++ } else { $failures.Add($check.Key) }
    }
} finally {
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}

foreach ($failure in $failures) { Write-Host "FAIL $failure" }
Write-Host ('Passed {0}, failed {1}, skipped 0, in {2:n1} s' -f $passedCount, $failures.Count, $stopwatch.Elapsed.TotalSeconds)
if ($failures.Count -gt 0) { exit 1 }
exit 0
