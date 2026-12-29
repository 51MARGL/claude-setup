#Requires -Version 7.2
[CmdletBinding()]
param(
    [string]$HooksRoot = (Join-Path $PSScriptRoot '..\claude-home\hooks')
)

$ErrorActionPreference = 'Stop'

$HooksRoot = (Resolve-Path -LiteralPath $HooksRoot).Path
$settingsPath = Join-Path $PSScriptRoot '..\claude-home\settings.json'
$throttleLimit = 6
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
$junction = Join-Path $project 'link'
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
        [ValidateSet('deny', 'ask', 'allow', 'context', 'message')][string]$Expect,
        [string[]]$Contains = @(),
        [string[]]$Excludes = @(),
        [string[]]$LogContains = @(),
        [string]$PathName = 'base',
        [string]$ExpectedText,
        [hashtable]$Environment = @{},
        [switch]$ErrorLogExpected,
        [string[]]$LogExcludes = @(),
        [string]$FilePath,
        [byte[]]$ExpectedBytes,
        [string]$AbsentPath
    )

    return @{
        LogExcludes      = $LogExcludes
        FilePath         = $FilePath
        ExpectedBytes    = $ExpectedBytes
        AbsentPath       = $AbsentPath
        Script           = $Script
        Arguments        = $Arguments
        InputText        = $InputText
        Expect           = $Expect
        Contains         = $Contains
        Excludes         = $Excludes
        LogContains      = $LogContains
        Path             = $paths[$PathName]
        ExpectedText     = $ExpectedText
        Environment      = $Environment
        ErrorLogExpected = [bool]$ErrorLogExpected
    }
}

function New-Payload {
    param([string]$ToolName, [hashtable]$ToolInput, [string]$AgentType, [hashtable]$ExtraFields = @{})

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
    foreach ($field in $ExtraFields.GetEnumerator()) { $payload[$field.Key] = $field.Value }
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
        [string[]]$LogContains = @(),
        [hashtable]$ExtraFields = @{},
        [hashtable]$Environment = @{}
    )

    $payload = New-Payload -ToolName $ToolName -ToolInput $ToolInput -AgentType $AgentType -ExtraFields $ExtraFields
    $arguments = @(if ($Tag) { $Tag })
    Add-Case "tool: $Name" (New-Step -Script $Script -Arguments $arguments -InputText $payload -Expect $Expect -Contains $Contains -LogContains $LogContains -Environment $Environment)
}

# A delete case only gives the command text to the guard. No case runs the command.
function Add-DeleteCase {
    param(
        [string]$Name,
        [string]$Expect,
        [string]$Command,
        [string]$ToolName = 'PowerShell',
        [string]$WorkingDirectory = $project,
        [string]$ProjectDirectory = $project,
        [string]$TranscriptPath,
        [switch]$NoScratchpad,
        [string]$Script = $toolScript,
        [string[]]$Contains = @(),
        [string[]]$LogContains = @()
    )

    $extraFields = @{ cwd = $WorkingDirectory }
    if (-not $NoScratchpad) { $extraFields['scratchpad_dir'] = $scratchpad }
    if ($TranscriptPath) { $extraFields['transcript_path'] = $TranscriptPath }
    # The test root is inside the real %TEMP%. Without this folder, each path is in the temp zone.
    $environment = @{ TEMP = $deleteTemp; TMP = $deleteTemp; CLAUDE_PROJECT_DIR = $ProjectDirectory }
    Add-ToolCase "delete: $Name" $Expect @{ command = $Command } -ToolName $ToolName -Script $Script -Contains $Contains -LogContains $LogContains -ExtraFields $extraFields -Environment $environment
}

function Invoke-SetupGit {
    param([string[]]$GitArguments)

    & $gitPath @GitArguments | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "git $($GitArguments -join ' ') failed with exit code $LASTEXITCODE." }
}

function Write-TestBytes {
    param([string]$Path, [string]$Text)

    New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force | Out-Null
    [System.IO.File]::WriteAllBytes($Path, [System.Text.UTF8Encoding]::new($false).GetBytes($Text))
}

# A case with no -Expected expects that the file keeps its bytes.
function Add-LineEndingCase {
    param(
        [string]$Name,
        [string]$File = 'a.txt',
        [string]$Content = "a`nb`n",
        [byte[]]$ContentBytes,
        [string]$Expected,
        [string]$EditorConfig,
        [string]$ChildConfig,
        [switch]$Git,
        [string]$Attributes,
        [string]$AutoCrlf,
        [string]$CoreEol,
        [string]$IndexContent,
        [string]$GitFileText,
        [string]$FsMonitorMarker,
        [string]$ScratchpadFolder,
        [string]$GlobalConfig,
        [string]$ToolName = 'Write',
        [string]$PathName = 'init',
        [hashtable]$Environment = @{},
        [string[]]$LogContains = @(),
        [string[]]$LogExcludes = @(),
        [switch]$ReadOnly,
        [switch]$NoFile,
        [switch]$ErrorLogExpected
    )

    $folder = Join-Path $root "eol\$($cases.Count)"
    $filePath = Join-Path $folder $File
    Write-TestBytes (Join-Path $folder '.editorconfig') "root = true`n$EditorConfig"
    if ($ChildConfig) { Write-TestBytes (Join-Path $folder 'sub\.editorconfig') $ChildConfig }
    if ($GitFileText) { Write-TestBytes (Join-Path $folder '.git') $GitFileText }
    if ($Git) {
        Invoke-SetupGit 'init', '--quiet', '--template=', $folder
        if ($Attributes) { Write-TestBytes (Join-Path $folder '.gitattributes') "$Attributes`n" }
        if ($AutoCrlf) { Invoke-SetupGit '-C', $folder, 'config', 'core.autocrlf', $AutoCrlf }
        if ($CoreEol) { Invoke-SetupGit '-C', $folder, 'config', 'core.eol', $CoreEol }
    }
    $addArguments = '-C', $folder, '-c', 'core.autocrlf=false', '-c', 'core.safecrlf=false', '-c', 'core.attributesFile=NUL', 'add', '--'
    if ($IndexContent) {
        Write-TestBytes $filePath $IndexContent
        Invoke-SetupGit ($addArguments + $File)
    }
    $absentPath = ''
    if ($FsMonitorMarker) {
        # The index needs an entry, so that git asks the monitor.
        Write-TestBytes (Join-Path $folder 'tracked.md') "t`n"
        Invoke-SetupGit ($addArguments + 'tracked.md')
        $absentPath = Join-Path $root $FsMonitorMarker
        Invoke-SetupGit '-C', $folder, 'config', 'core.fsmonitor', "echo x > $(ConvertTo-SlashPath $absentPath); true"
    }
    if (-not $NoFile) { Write-TestBytes $filePath $Content }
    # For bytes that UTF-8 text cannot give. The .editorconfig call above made the folder.
    if ($ContentBytes) { [System.IO.File]::WriteAllBytes($filePath, $ContentBytes) }
    if ($ReadOnly) { (Get-Item -LiteralPath $filePath).IsReadOnly = $true }
    if ($FsMonitorMarker) {
        # The control: a plain git status starts the monitor, so a missing marker later has a meaning.
        # Hook version 1 accepts the empty answer of the monitor without a warning.
        Invoke-SetupGit '-C', $folder, '-c', 'core.fsmonitorHookVersion=1', 'status', '--porcelain'
        if (-not (Test-Path -LiteralPath $absentPath)) { throw "The control git status did not make '$absentPath'." }
        Remove-Item -LiteralPath $absentPath -Force
    }

    $stepEnvironment = @{
        GIT_CONFIG_NOSYSTEM = '1'
        GIT_CONFIG_GLOBAL   = 'NUL'
        GIT_ATTR_NOSYSTEM   = '1'
        XDG_CONFIG_HOME     = Join-Path $root 'xdg'
    }
    if ($GlobalConfig) {
        $stepEnvironment['GIT_CONFIG_GLOBAL'] = Join-Path $root "globalconfig-$($cases.Count)"
        Write-TestBytes $stepEnvironment['GIT_CONFIG_GLOBAL'] $GlobalConfig
    }
    foreach ($pair in $Environment.GetEnumerator()) { $stepEnvironment[$pair.Key] = $pair.Value }

    $extraFields = @{}
    if ($ScratchpadFolder) { $extraFields['scratchpad_dir'] = Join-Path $folder $ScratchpadFolder }
    $payload = New-Payload -ToolName $ToolName -ToolInput @{ file_path = $filePath; content = $Content } -ExtraFields $extraFields
    $expectedText = if ($PSBoundParameters.ContainsKey('Expected')) { $Expected } else { $Content }
    $expectedBytes = $null
    if (-not $NoFile) { $expectedBytes = [System.Text.UTF8Encoding]::new($false).GetBytes($expectedText) }
    if ($ContentBytes) { $expectedBytes = $ContentBytes }

    Add-Case "eol: $Name" (New-Step -Script $lineEndingScript -InputText $payload -Expect allow -PathName $PathName -Environment $stepEnvironment -FilePath $filePath -ExpectedBytes $expectedBytes -AbsentPath $absentPath -LogContains $LogContains -LogExcludes $LogExcludes -ErrorLogExpected:$ErrorLogExpected)
}

function ConvertTo-SlashPath {
    param([string]$Path)

    return $Path -replace '\\', '/'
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
    $userAllowEntry = 'Bash(my-allowed-tool *)'
    $oldSettings = [ordered]@{
        permissions = [ordered]@{
            defaultMode = 'acceptEdits'
            allow       = @($userAllowEntry)
            deny        = @('Bash(my-denied-tool *)')
            ask         = @('PowerShell(Remove-Item *)', 'Bash(my-tool *)')
        }
        hooks       = [ordered]@{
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
    $teamPermissions = (Get-Content -Raw -LiteralPath $settingsPath | ConvertFrom-Json -AsHashtable)['permissions']
    foreach ($listName in 'ask', 'deny') {
        if ((@($newSettings['permissions'][$listName]) -join "`n") -cne (@($teamPermissions[$listName]) -join "`n")) {
            "permissions.$listName differs from the team list"
        }
    }
    $allowEntries = @($newSettings['permissions']['allow'])
    foreach ($allowEntry in @($userAllowEntry) + @($teamPermissions['allow'])) {
        if ($allowEntry -cnotin $allowEntries) { "permissions.allow lacks $allowEntry" }
    }
    if ($newSettings['permissions']['defaultMode'] -cne 'acceptEdits') { 'permissions.defaultMode of the user changed' }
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

    $installedText = Get-Content -Raw -LiteralPath $settingsFile
    $caseOnlyText = $installedText.Replace('"Bash(sudo *)"', '"Bash(SUDO *)"')
    if ($caseOnlyText -ceq $installedText) { return 'settings.json has no Bash(sudo *) entry to change' }
    Set-Content -LiteralPath $settingsFile -Value $caseOnlyText -Encoding utf8NoBOM -NoNewline
    $thirdRun = Invoke-TestInstaller $profileRoot
    if ($thirdRun.ExitCode -ne 0) { "third run exit code $($thirdRun.ExitCode): $($thirdRun.ErrorText)" }
    $repairedSettings = Get-Content -Raw -LiteralPath $settingsFile | ConvertFrom-Json -AsHashtable
    if ((@($repairedSettings['permissions']['deny']) -join "`n") -cne (@($teamPermissions['deny']) -join "`n")) {
        'permissions.deny keeps an entry that differs from the team list only in case'
    }
}

$failures = [System.Collections.Generic.List[string]]::new()
$passedCount = 0
$caseJob = $null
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

    $deleteTemp = Join-Path $root 'temp'
    $outside = Join-Path $root 'outside'
    $scratchpad = Join-Path $deleteTemp 'claude\s\1\scratchpad'
    foreach ($directory in $outside, $scratchpad, (Join-Path $project 'sub')) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }
    $scratchpad = [System.IO.Path]::GetFullPath($scratchpad)
    New-Item -ItemType Junction -Path $junction -Target $outside | Out-Null

    $projectSlashes = ConvertTo-SlashPath $project
    $outsideSlashes = ConvertTo-SlashPath $outside
    $scratchpadDrivePath = '/' + $scratchpad.Substring(0, 1).ToLowerInvariant() + (ConvertTo-SlashPath $scratchpad.Substring(2)).ToUpperInvariant()
    $subDrivePath = '/' + $project.Substring(0, 1).ToLowerInvariant() + (ConvertTo-SlashPath $project.Substring(2)) + '/sub'

    Add-DeleteCase 'a literal project path' allow "Remove-Item -LiteralPath '$project\a.txt' -Force"
    Add-DeleteCase 'relative project paths with a redirection' allow 'rm -f a.txt sub/b.txt 2>/dev/null' -ToolName 'Bash'
    Add-DeleteCase 'a scratchpad path in a variable' allow "`$s='$scratchpad'; Remove-Item `"`$s\a`",`"`$s\b`" -Recurse -ErrorAction SilentlyContinue"
    Add-DeleteCase 'a Join-Path of the temp folder' allow '$tmp = Join-Path $env:TEMP ''x''; if (Test-Path $tmp) { Remove-Item $tmp -Recurse }'
    Add-DeleteCase 'a long-path prefix on a variable' allow "`$w='$scratchpad\w'; Remove-Item -LiteralPath `"\\?\`$w`" -Recurse"
    Add-DeleteCase 'cd into the scratchpad and delete' allow 'S="$TEMP/claude/s/1/scratchpad"; cd "$S/sim" && rm -rf .vs' -ToolName 'Bash'
    Add-DeleteCase 'a /tmp file' allow 'rm -f /tmp/x.py' -ToolName 'Bash'
    Add-DeleteCase 'a /c/ scratchpad path with another letter case' allow "rm -f $scratchpadDrivePath/x.txt" -ToolName 'Bash'
    Add-DeleteCase 'environment variables' allow 'Remove-Item Env:A, Env:ConnectionStrings__*'
    Add-DeleteCase 'environment variables with a backslash' allow 'Remove-Item Env:\A, Env:\ConnectionStrings__*'
    $memoryProject = Join-Path $root "profiles\$($cases.Count)\.claude\projects\p"
    Add-DeleteCase 'one memory file' allow "Remove-Item -LiteralPath '$memoryProject\memory\note.md'" -TranscriptPath "$memoryProject\s.jsonl"
    Add-DeleteCase 'delete words in PowerShell text' allow '''a|ri b'' -match ''x|ri ''; Write-Output ''rm -rf C:\x'''
    Add-DeleteCase 'delete words in Bash text and a heredoc' allow "echo `"rm -rf /x`"`ncat > a.ps1 <<'EOF'`nRemove-Item C:\x`nEOF" -ToolName 'Bash'
    Add-DeleteCase 'a project path with no scratchpad_dir' allow "Remove-Item '$project\a.txt'" -NoScratchpad
    Add-DeleteCase 'a project file when cwd is a subfolder' allow "rm $projectSlashes/a.txt" -ToolName 'Bash' -WorkingDirectory $subDrivePath

    Add-DeleteCase 'a path outside the zones' ask "del '$outside\x'" -Contains "$outside\x" -LogContains '(rule delete)'
    Add-DeleteCase 'one target inside and one outside' ask "rm a.txt $outsideSlashes/x" -ToolName 'Bash'
    Add-DeleteCase 'the project folder itself' ask 'Remove-Item . -Recurse'
    Add-DeleteCase '.git after a line break' ask "pwd`nrm -rf .git" -ToolName 'Bash'
    Add-DeleteCase 'a wildcard at the project root' ask 'Remove-Item * -Recurse -Force'
    Add-DeleteCase 'a path with .. to the outside' ask 'Remove-Item sub\..\..\outside\x'
    Add-DeleteCase 'a path through a junction' ask 'Remove-Item link\x'
    Add-DeleteCase 'a wildcard at the temp root' ask 'Remove-Item $env:TEMP\*'
    Add-DeleteCase 'the temp folder itself' ask 'Remove-Item $env:TEMP -Recurse'
    Add-DeleteCase 'the scratchpad of another session' ask 'Remove-Item $env:TEMP\claude\s\2\scratchpad\x'
    Add-DeleteCase 'a variable with no value' ask 'rm -rf "$UNKNOWN/x"' -ToolName 'Bash'
    Add-DeleteCase 'a variable with two values' ask "`$p = '$scratchpad\a'; `$p = '$outside\a'; Remove-Item `$p"
    $memoryProject = Join-Path $root "profiles\$($cases.Count)\.claude\projects\p"
    Add-DeleteCase 'MEMORY.md' ask "Remove-Item -LiteralPath '$memoryProject\memory\MEMORY.md'" -TranscriptPath "$memoryProject\s.jsonl"
    Add-DeleteCase 'cd to the outside and delete' ask "cd $outsideSlashes && rm x" -ToolName 'Bash'
    Add-DeleteCase 'a delete of piped items' ask 'Get-ChildItem sub | Remove-Item'
    Add-DeleteCase 'xargs rm' ask 'ls | xargs rm' -ToolName 'Bash'
    Add-DeleteCase 'a delete inside pwsh -c' ask 'pwsh -c "Remove-Item C:\x"' -ToolName 'Bash'
    Add-DeleteCase 'a scratchpad path with no scratchpad_dir' ask "Remove-Item '$scratchpad\x'" -NoScratchpad
    Add-DeleteCase 'a main checkout file from a worktree' ask "Remove-Item '$project\a.txt'" -WorkingDirectory "$project\.claude\worktrees\w"
    Add-DeleteCase 'a delete in a case branch' ask "case `$x in a) rm $outsideSlashes/x;; esac" -ToolName 'Bash'
    Add-DeleteCase 'a target after 2>&1' ask "rm a.txt 2>&1 $outsideSlashes/x" -ToolName 'Bash'
    $caseProfile = Join-Path $root "profiles\$($cases.Count)"
    Add-DeleteCase '.claude when the project is the user profile' ask 'Remove-Item .claude\settings.json' -WorkingDirectory $caseProfile -ProjectDirectory $caseProfile

    Add-DeleteCase 'a deny of another guard wins over the ask' deny "rm $outsideSlashes/x; git commit -m x" -ToolName 'Bash' -LogContains '(rule git)'
    $deleteGuardStart = [regex]'function Test-DeleteGuard \{\s*param\([^\r\n]*\)'
    if (-not $deleteGuardStart.IsMatch($toolScriptText)) { throw 'tool-guard.ps1 has no Test-DeleteGuard with a param line.' }
    $brokenDeleteScript = Join-Path $root 'broken-delete\tool-guard.ps1'
    New-TestFile $brokenDeleteScript $deleteGuardStart.Replace($toolScriptText, "`$0`n    throw 'broken guard'")
    Add-DeleteCase 'an error in the delete guard prints nothing' allow "del '$outside\x'" -Script $brokenDeleteScript -LogContains '[ERROR]'

    Add-DeleteCase 'a delete word at the end of a pwsh -c pipe' ask "pwsh -NoProfile -Command `"Get-ChildItem $outsideSlashes | Remove-Item`""
    Add-DeleteCase 'rd with attached switches in cmd /c' ask "cmd /c `"rd/s/q $outside`""
    Add-DeleteCase '/bin/rm in bash -c from the PowerShell tool' ask "bash -c `"/bin/rm -rf $outsideSlashes`""
    Add-DeleteCase 'the first command of a function with no space before the brace' ask "f(){ rm $outsideSlashes/x; }; f" -ToolName 'Bash'
    Add-ToolCase 'git commit first in a function with no space before the brace' deny @{ command = 'f(){ git commit -m x; }; f' } -LogContains '(rule git)'
    Add-DeleteCase 'an xargs placeholder in sh -c' ask "find $outsideSlashes -type f | xargs -I% sh -c 'rm %'" -ToolName 'Bash'
    $apostropheHeredoc = "cat > a.sh <<'EOF' && bash a.sh`nit's`nEOF`n"
    Add-DeleteCase 'a delete after a heredoc apostrophe' ask "${apostropheHeredoc}rm -rf $outsideSlashes" -ToolName 'Bash'
    Add-DeleteCase 'git rm after a heredoc apostrophe' allow "${apostropheHeredoc}git rm a.txt" -ToolName 'Bash'
    Add-DeleteCase 'a delete outside in a trap' ask "trap 'rm -rf $outsideSlashes' EXIT" -ToolName 'Bash'
    Add-DeleteCase 'a delete in the project in a trap' allow "trap 'rm -f ./x' EXIT" -ToolName 'Bash'
    Add-DeleteCase 'rm behind winpty' ask "winpty rm -rf $outsideSlashes" -ToolName 'Bash'
    Add-DeleteCase 'rm behind time -p' ask "time -p rm -rf $outsideSlashes" -ToolName 'Bash'
    Add-DeleteCase 'builtin cd to the outside and delete' ask "builtin cd $outsideSlashes && rm x" -ToolName 'Bash'
    Add-DeleteCase 'env -C to the outside' ask "env -C $outsideSlashes rm x" -ToolName 'Bash'
    Add-DeleteCase 'command -v rm' allow 'command -v rm' -ToolName 'Bash'
    Add-DeleteCase 'wsl rm from the PowerShell tool' ask 'wsl rm -rf /mnt/c/x'
    Add-DeleteCase 'wsl grep for the text rm' allow 'wsl grep rm a.txt'
    Add-DeleteCase 'a variable with an outside value, then a silent value' ask "`$p = '$outside\a'; `$p = '$scratchpad\a'; Remove-Item `$p"

    Add-DeleteCase 'the first command of a function with the function keyword' ask "function cleanup(){ rm $outsideSlashes/x; }; cleanup" -ToolName 'Bash'
    Add-ToolCase 'git commit first in a function with the function keyword' deny @{ command = 'function f(){ git commit -m x; }; f' } -LogContains '(rule git)'
    Add-ToolCase 'a function with the name git is not a git command' allow @{ command = 'function git(){ echo commit; }; git status' }
    Add-DeleteCase 'wsl git rm' allow 'wsl git rm a.txt'
    Add-DeleteCase 'wsl docker rm' allow 'wsl docker rm c1'
    Add-DeleteCase 'wsl rm after wsl git' ask 'wsl git status; wsl rm /mnt/c/x'
    Add-DeleteCase 'del with an attached redirection in cmd /c' ask "cmd /c `"del>nul $outsideSlashes/x`"" -ToolName 'Bash'
    Add-DeleteCase 'xargs git rm' allow 'git ls-files -d | xargs git rm' -ToolName 'Bash'
    Add-DeleteCase 'xargs docker rm' allow 'docker ps -aq | xargs docker rm' -ToolName 'Bash'
    Add-DeleteCase 'xargs rm after git in the pipe' ask 'git ls-files | xargs rm' -ToolName 'Bash'
    Add-DeleteCase 'rm outside after xargs git rm' ask 'git ls-files -d | xargs git rm && rm -rf ../other' -ToolName 'Bash'
    Add-DeleteCase 'xargs git rm after a delimiter option' allow 'git ls-files -d | xargs -d ''\n'' git rm' -ToolName 'Bash'
    Add-DeleteCase 'rm after env -C with a path that ends in git' ask 'env -C /d/git rm -r other-repo' -ToolName 'Bash'
    Add-DeleteCase 'rm after an env value that ends in git' ask 'env HOME=/home/git rm -r ../other' -ToolName 'Bash'
    Add-DeleteCase 'rm after an xargs argument file that ends in docker' ask 'find ../other -type f | xargs -a /tmp/docker rm -f' -ToolName 'Bash'
    Add-DeleteCase 'rm after wsl -u docker' ask 'wsl -u docker rm -rf /mnt/c/x' -ToolName 'Bash'
    Add-DeleteCase 'rm after wsl -u docker from the PowerShell tool' ask 'wsl -u docker rm -rf /mnt/c/x'

    $lineEndingScript = Join-Path $HooksRoot 'line-endings.ps1'
    $allCrlf = "[*]`nend_of_line = crlf`n"
    $lfText = "a`nb`n"
    $crlfText = "a`r`nb`r`n"

    Add-LineEndingCase 'LF to CRLF keeps the BOM, Czech text, and the missing final newline' -File 'a.cs' -EditorConfig "[*.cs]`nend_of_line = crlf`n" -Content "`u{FEFF}// Příliš žluťoučký kůň`nvar x = 1;" -Expected "`u{FEFF}// Příliš žluťoučký kůň`r`nvar x = 1;" -LogContains 'Rewrote'
    Add-LineEndingCase 'mixed line endings to CRLF keep a lone CR' -EditorConfig $allCrlf -Content "a`r`nb`nc`rd`n" -Expected "a`r`nb`r`nc`rd`r`n"
    Add-LineEndingCase 'CRLF to LF' -EditorConfig "[*]`nend_of_line = lf`n" -Content $crlfText -Expected $lfText
    Add-LineEndingCase 'a CRLF file is not written again' -EditorConfig $allCrlf -Content $crlfText -LogExcludes 'Rewrote'

    Add-LineEndingCase 'a later section wins' -EditorConfig "[*]`nend_of_line = lf`n[*.txt]`nend_of_line = crlf`n" -Expected $crlfText
    Add-LineEndingCase 'a nearer file wins over its parent' -File 'sub\a.txt' -EditorConfig "[*]`nend_of_line = lf`n" -ChildConfig $allCrlf -Expected $crlfText
    Add-LineEndingCase 'a parent value applies when the nearer file has none' -File 'sub\a.txt' -EditorConfig $allCrlf -ChildConfig "[*]`nindent_size = 2`n" -Expected $crlfText
    Add-LineEndingCase 'root = true in the nearer file hides the parent value' -File 'sub\a.txt' -EditorConfig $allCrlf -ChildConfig "root = true`n[*]`nindent_size = 2`n"
    Add-LineEndingCase 'unset in the nearer file hides the parent value' -File 'sub\a.txt' -EditorConfig $allCrlf -ChildConfig "[*]`nend_of_line = unset`n"
    Add-LineEndingCase 'cr changes nothing' -EditorConfig "[*]`nend_of_line = cr`n"
    Add-LineEndingCase 'no matching section outside a repository' -EditorConfig "[*.cs]`nend_of_line = crlf`n" -GlobalConfig "[core]`n`tautocrlf = true`n"

    # Each row: the section glob, the file, and whether the glob matches the file.
    foreach ($row in @(
            @('*.{aa,bb}', 'x.bb', $true),
            @('*.{bru}', 'x.bru', $false),
            @('f{1..3}.x', 'f2.x', $true),
            @('f{1..3}.x', 'f4.x', $false),
            @('[ab]?.y', 'a1.y', $true),
            @('[!a]*.y', 'a1.y', $false),
            @('Migrations/**.cs', 'Migrations\sub\a.cs', $true),
            @('src/**/z.t', 'src\z.t', $true),
            @('/top.txt', 'sub\top.txt', $false),
            @('**/foo.x', 'foo.x', $true),
            @('a[+-9]b.x', 'a\b.x', $false)
        )) {
        $glob, $globFile, $isMatch = $row
        $expectedText = if ($isMatch) { $crlfText } else { $lfText }
        $verb = if ($isMatch) { 'matches' } else { 'does not match' }
        Add-LineEndingCase "glob $glob $verb $globFile" -File $globFile -EditorConfig "[$glob]`nend_of_line = crlf`n" -Expected $expectedText
    }
    Add-LineEndingCase 'an unreadable glob after [*] changes nothing' -File 'a.cs' -EditorConfig "$allCrlf[*.{cs]`nend_of_line = lf`n"
    Add-LineEndingCase 'a later section wins over an unreadable glob' -File 'a.cs' -EditorConfig "[*.{cs]`nend_of_line = lf`n[*.cs]`nend_of_line = crlf`n" -Expected $crlfText
    Add-LineEndingCase 'an invalid class after [*] changes nothing' -File 'a.x' -EditorConfig "$allCrlf[[z-a].x]`nend_of_line = lf`n"
    Add-LineEndingCase 'a glob of 1,025 characters after [*] changes nothing' -EditorConfig "$allCrlf[$('b' * 1025)]`nend_of_line = lf`n"
    # "{a.txt," and "}" are 8 characters, so the glob has 1,024 characters.
    Add-LineEndingCase 'a matching glob of 1,024 characters converts' -EditorConfig "[{a.txt,$('b' * 1016)}]`nend_of_line = crlf`n" -Expected $crlfText
    # Each section has 512 nested braces, which makes the parse slow. 500 sections take more than 5 s.
    $slowSection = '[' + ('{' * 512) + ('}' * 512) + "]`n"
    Add-LineEndingCase 'a parse over 5 s after [*] changes nothing' -EditorConfig "$allCrlf$($slowSection * 500)" -LogContains '[ERROR]', 'System.TimeoutException'

    Add-LineEndingCase 'a .sh file gets LF from a general rule' -File 'a.sh' -EditorConfig $allCrlf -Content $crlfText -Expected $lfText
    Add-LineEndingCase 'a .sh file obeys a rule that names it' -File 'a.sh' -EditorConfig "[*.sh]`nend_of_line = crlf`n" -Expected $crlfText
    Add-LineEndingCase 'a .cmd file gets CRLF from a general rule' -File 'a.cmd' -EditorConfig "[*]`nend_of_line = lf`n" -Expected $crlfText
    Add-LineEndingCase 'a .cmd file with no value stays' -File 'a.cmd' -EditorConfig "[*]`nindent_size = 2`n"
    Add-LineEndingCase 'a folder name cmd in a glob does not name .cmd files' -File 'cmd\a.cmd' -EditorConfig "[cmd/**]`nend_of_line = lf`n" -Content $crlfText
    Add-LineEndingCase 'a folder name sh in a glob does not name .sh files' -File 'sh\a.sh' -EditorConfig "[sh/**]`nend_of_line = crlf`n"
    Add-LineEndingCase 'a .cmd file obeys a rule that names it below a folder' -File 'cmd\a.cmd' -EditorConfig "[cmd/*.cmd]`nend_of_line = lf`n" -Content $crlfText -Expected $lfText
    Add-LineEndingCase 'a .cmd file obeys a rule that names it before a folder item in braces' -File 'a.cmd' -EditorConfig "[{*.cmd,docs/*}]`nend_of_line = lf`n" -Content $crlfText -Expected $lfText
    Add-LineEndingCase 'a folder name made of two brace groups does not name .cmd files' -File 'cmd-a\a.cmd' -EditorConfig "[{src,cmd}-{a,b}/**]`nend_of_line = lf`n" -Content $crlfText
    Add-LineEndingCase 'a file with a NUL byte stays' -EditorConfig $allCrlf -Content "a`n`0b`n"
    Add-LineEndingCase 'a file with a UTF-16 mark and no NUL byte stays' -EditorConfig $allCrlf -ContentBytes 0xFF, 0xFE, 0x0A, 0x01
    Add-LineEndingCase 'a file over 10 MB stays' -EditorConfig $allCrlf -Content ("a`n" + [string]::new([char]'a', 10MB - 1))
    Add-LineEndingCase 'a read-only file stays and leaves no .tmp file' -EditorConfig $allCrlf -ReadOnly -LogContains '[ERROR]'

    $textAutoCrlf = '* text=auto eol=crlf'
    Add-LineEndingCase 'git: eol=crlf on an untracked file' -Git -Attributes $textAutoCrlf -Expected $crlfText
    Add-LineEndingCase 'git: a .sh file gets LF despite eol=crlf' -Git -Attributes $textAutoCrlf -File 'a.sh' -Content $crlfText -Expected $lfText
    Add-LineEndingCase 'git: -text stays' -Git -Attributes '* -text' -AutoCrlf true
    Add-LineEndingCase 'git: eol=lf wins over autocrlf=true' -Git -Attributes '* text=auto eol=lf' -AutoCrlf true -Content $crlfText -Expected $lfText
    Add-LineEndingCase 'git: autocrlf=true gives CRLF' -Git -AutoCrlf true -Expected $crlfText
    Add-LineEndingCase 'git: autocrlf=input gives LF' -Git -AutoCrlf input -Content $crlfText -Expected $lfText
    Add-LineEndingCase 'git: no attribute and no autocrlf stays' -Git
    Add-LineEndingCase 'git: text=auto with nothing set gives CRLF' -Git -Attributes '* text=auto' -Expected $crlfText
    Add-LineEndingCase 'git: text=auto with core.eol=lf gives LF' -Git -Attributes '* text=auto' -CoreEol lf -Content $crlfText -Expected $lfText
    Add-LineEndingCase 'git: CRLF in the index gives CRLF' -Git -AutoCrlf false -IndexContent $crlfText -Expected $crlfText
    Add-LineEndingCase 'git: mixed line endings in the index stay' -Git -AutoCrlf true -IndexContent "a`r`nb`n"
    Add-LineEndingCase 'git: a .cmd file gets CRLF despite autocrlf=input' -Git -AutoCrlf input -File 'a.cmd' -Expected $crlfText
    Add-LineEndingCase 'git: .editorconfig lf wins over autocrlf=true' -Git -AutoCrlf true -EditorConfig "[*]`nend_of_line = lf`n" -Content $crlfText -Expected $lfText
    Add-LineEndingCase 'git: end_of_line = unset goes to git' -Git -AutoCrlf true -EditorConfig "[*]`nend_of_line = unset`n" -Expected $crlfText
    Add-LineEndingCase 'git: end_of_line = cr does not go to git' -Git -AutoCrlf true -EditorConfig "[*]`nend_of_line = cr`n"
    Add-LineEndingCase 'git: an unreadable section does not go to git' -Git -AutoCrlf true -EditorConfig "[*.{txt]`nend_of_line = lf`n"
    Add-LineEndingCase 'git: a scratchpad file below a work tree stays' -Git -AutoCrlf true -File 'scratch\a.txt' -ScratchpadFolder 'scratch'
    Add-LineEndingCase 'git: no git on PATH stays' -Git -AutoCrlf true -PathName 'base' -LogContains '[ERROR]', 'git not found'
    Add-LineEndingCase 'git: an invalid .git file stays' -GitFileText "not a git file`n" -LogContains '[ERROR]'
    Add-LineEndingCase 'git: core.fsmonitor does not start' -Git -Attributes $textAutoCrlf -FsMonitorMarker 'fsmonitor.marker' -Expected $crlfText
    Add-LineEndingCase 'git: GIT_DIR in the environment has no effect' -Git -AutoCrlf true -Environment @{ GIT_DIR = Join-Path $root 'no-such-git-dir' } -Expected $crlfText
    # A bare repository as normal files in the work tree of the next case. Its config must have no effect.
    $bareRepository = Join-Path $root "eol\$($cases.Count)\emb"
    Invoke-SetupGit 'init', '--quiet', '--bare', '--template=', $bareRepository
    foreach ($pair in @('core.bare', 'false'), @('core.worktree', '.'), @('core.autocrlf', 'true')) {
        Invoke-SetupGit (@('--git-dir', $bareRepository, 'config') + $pair)
    }
    Add-LineEndingCase 'git: the config of an embedded bare repository has no effect' -Git -File 'emb\a.txt' -LogContains '[ERROR]', 'git failed: exit code 128'

    Add-Case 'eol: empty input' (New-Step -Script $lineEndingScript -InputText '' -Expect allow)
    Add-Case 'eol: invalid JSON' (New-Step -Script $lineEndingScript -InputText '{"tool_name": "Wri' -Expect allow -ErrorLogExpected)
    Add-LineEndingCase 'an Edit call changes nothing' -EditorConfig $allCrlf -ToolName 'Edit'
    Add-LineEndingCase 'a missing file gives no error' -EditorConfig $allCrlf -NoFile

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

    # The cases run as a job, so that the upgrade test runs at the same time.
    $caseJob = $indexedCases | ForEach-Object -AsJob -ThrottleLimit $throttleLimit -Parallel {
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
            foreach ($pair in $step.Environment.GetEnumerator()) { $startInfo.Environment[$pair.Key] = $pair.Value }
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
                } elseif ($step.Expect -in 'deny', 'ask') {
                    if ($json.hookSpecificOutput.permissionDecision -cne $step.Expect) { $problems.Add("step $stepNumber expected $($step.Expect), got: $output") }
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
            foreach ($text in $step.LogExcludes) {
                if ($logText.Contains($text)) { $problems.Add("step $stepNumber log must not hold '$text'") }
            }
            if ($step.AbsentPath -and (Test-Path -LiteralPath $step.AbsentPath)) { $problems.Add("step $stepNumber made '$($step.AbsentPath)'") }
            if ($step.FilePath) {
                if ($null -eq $step.ExpectedBytes) {
                    if (Test-Path -LiteralPath $step.FilePath) { $problems.Add("step $stepNumber made the file") }
                } elseif (-not [System.Linq.Enumerable]::SequenceEqual([System.IO.File]::ReadAllBytes($step.FilePath), [byte[]]$step.ExpectedBytes)) {
                    $actualBytes = [System.IO.File]::ReadAllBytes($step.FilePath)
                    $preview = [System.Convert]::ToHexString($actualBytes, 0, [Math]::Min($actualBytes.Length, 40))
                    $problems.Add("step $stepNumber file has $($actualBytes.Length) bytes, expected $($step.ExpectedBytes.Length), first bytes $preview")
                }
                if (Get-ChildItem -LiteralPath (Split-Path -Parent $step.FilePath) -Filter '*.tmp' -Force) { $problems.Add("step $stepNumber left a .tmp file") }
            }
        }
        [pscustomobject]@{ Name = $case.Name; Problems = $problems.ToArray() }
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
    $writeGroups = @($settings['hooks']['PostToolUse'] | Where-Object { $_['matcher'] -ceq 'Write' })
    $writeHooks = @($writeGroups | ForEach-Object { $_['hooks'] })
    $lineEndingHooks = @($writeHooks | Where-Object { @($_['args'])[-1] -ceq '{{CLAUDE_HOME}}/hooks/line-endings.ps1' })
    $skillOverrides = $settings['skillOverrides']
    $expectedSkills = 'computer-use', 'deep-research', 'docs', 'google-workspace', 'import-memory', 'morning' | ForEach-Object { "anthropic-skills:$_" }
    $staticChecks = [ordered]@{
        'settings: one Bash|PowerShell group'              = $shellGroups.Count -eq 1
        'settings: 1 handler, for tool-guard.ps1'          = ($handlerTexts -join '|') -ceq ($expectedHandlerTexts -join '|')
        'settings: no handler has an if rule'              = @($shellHooks | Where-Object { $_.Contains('if') }).Count -eq 0
        'settings: no Bash or PowerShell group'            = @($preToolGroups | Where-Object { $_['matcher'] -cin 'Bash', 'PowerShell' }).Count -eq 0
        'settings: one synchronous Write handler for line-endings.ps1' = $writeGroups.Count -eq 1 -and $lineEndingHooks.Count -eq 1 -and
            -not $lineEndingHooks[0].Contains('async') -and -not $lineEndingHooks[0].Contains('if')
        'settings: disableWorkflows is true'             = $settings['disableWorkflows'] -eq $true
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

    $results = @($caseJob | Receive-Job -Wait -AutoRemoveJob)
    $caseJob = $null
    if ($results.Count -ne $cases.Count) { throw "The runner returned $($results.Count) results for $($cases.Count) cases." }
    foreach ($result in $results) {
        if ($result.Problems.Count -eq 0) { $passedCount++ } else { $failures.Add("$($result.Name): $($result.Problems -join '; ')") }
    }
    if ($upgradeProblems.Count -eq 0) { $passedCount++ } else { $failures.Add("upgrade: an install removes the search guard and replaces the ask and deny lists: $($upgradeProblems -join '; ')") }
} finally {
    if ($caseJob) { $caseJob | Remove-Job -Force }
    # Remove the junction itself first, so that the cleanup never deletes through it.
    if (Test-Path -LiteralPath $junction) { [System.IO.Directory]::Delete($junction) }
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}

foreach ($failure in $failures) { Write-Host "FAIL $failure" }
Write-Host ('Passed {0}, failed {1}, skipped 0, in {2:n1} s' -f $passedCount, $failures.Count, $stopwatch.Elapsed.TotalSeconds)
if ($failures.Count -gt 0) { exit 1 }
exit 0
