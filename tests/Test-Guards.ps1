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
    fakegit = "$(Join-Path $root 'bin-fakegit');$(Join-Path $root 'bin-init');$basePath"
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
        [ValidateSet('deny', 'ask', 'allow', 'context', 'message', 'text')][string]$Expect,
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
        [string]$AbsentPath,
        [string]$PresentPath,
        [int]$ExitCode = 0
    )

    return @{
        ExitCode         = $ExitCode
        PresentPath      = $PresentPath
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
    param(
        [string]$ProfileRoot,
        [string]$ScriptPath = (Join-Path $PSScriptRoot '..\install.ps1'),
        [string]$Arguments = '-UseSavedSwitches',
        # PowerShell text that the child runs before the script.
        [string]$Prelude = '',
        [hashtable]$Environment = @{}
    )

    $isInsideTestRoot = $ProfileRoot.StartsWith($root + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)
    if (-not $isInsideTestRoot -or $ProfileRoot -eq $env:USERPROFILE) { throw "'$ProfileRoot' is not a test profile. The installer does not start." }

    $childCommand = 'if ($env:USERPROFILE -cne $env:GUARDS_TEST_PROFILE) { [Console]::Error.WriteLine("USERPROFILE is not the test profile"); exit 97 }; ' + $Prelude + '; & $env:GUARDS_TEST_INSTALLER ' + $Arguments
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($pwshPath)
    foreach ($argument in '-NoProfile', '-NonInteractive', '-Command', $childCommand) { $startInfo.ArgumentList.Add($argument) }
    $startInfo.Environment['USERPROFILE'] = $ProfileRoot
    $startInfo.Environment['GUARDS_TEST_PROFILE'] = $ProfileRoot
    $startInfo.Environment['GUARDS_TEST_INSTALLER'] = $ScriptPath
    $startInfo.Environment['PATH'] = "$(Split-Path -Parent $gitPath);$basePath"
    foreach ($pair in $Environment.GetEnumerator()) { $startInfo.Environment[$pair.Key] = $pair.Value }
    $startInfo.UseShellExecute = $false
    # The child gets its own console, so a code page that it sets does not change this console.
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)

    $process = [System.Diagnostics.Process]::Start($startInfo)
    $outputTask = $process.StandardOutput.ReadToEndAsync()
    $errorTask = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit($processTimeoutMilliseconds)) {
        $process.Kill($true)
        return @{ ExitCode = 'timeout'; ErrorText = ''; Output = '' }
    }
    return @{ ExitCode = $process.ExitCode; ErrorText = $errorTask.Result.Trim(); Output = $outputTask.Result }
}

# A small copy of the repository with the real install.ps1 and update.ps1, committed on master.
function New-TestClone {
    param([string]$Path)

    foreach ($scriptName in 'install.ps1', 'update.ps1') {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot "..\$scriptName") -Destination $Path
    }
    New-TestFile (Join-Path $Path 'claude-home\settings.json') '{"permissions":{"deny":["Bash(team *)"]},"model":"team-model"}'
    New-TestFile (Join-Path $Path 'claude-home\CLAUDE-TEAM.md') 'team rules'
    New-TestFile (Join-Path $Path 'claude-home\output-styles\audhd.md') 'name: TeamStyle'
    New-TestFile (Join-Path $Path 'mcp\servers.json') '{}'
    Invoke-SetupGit 'init', '--quiet', '--template=', '--initial-branch=master', $Path
    Add-TestCommit $Path 'first'
}

function Invoke-CloneGit {
    param([string]$Path, [string[]]$GitArguments)

    Invoke-SetupGit (@('-C', $Path, '-c', 'user.name=test', '-c', 'user.email=test@example.com', '-c', 'core.autocrlf=false', '-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=NUL') + $GitArguments)
}

function Add-TestCommit {
    param([string]$Path, [string]$Message)

    Invoke-CloneGit $Path 'add', '--all'
    Invoke-CloneGit $Path 'commit', '--quiet', '-m', $Message
}

function New-TestProfile {
    param([string]$Name, [string]$SettingsText)

    $profileRoot = Join-Path $root $Name
    $installState = '{"switches":{"SkipStatusLine":false,"SkipMcp":true,"SkipOutputStyle":false,"SkipAutoUpdate":false},"installedFiles":[]}'
    New-TestFile (Join-Path $profileRoot '.claude\team-setup\install-state.json') $installState
    if ($SettingsText) { New-TestFile (Join-Path $profileRoot '.claude\settings.json') $SettingsText }
    return $profileRoot
}

function Read-TestJson {
    param([string]$Path)

    return Get-Content -Raw -LiteralPath $Path | ConvertFrom-Json -AsHashtable
}

# The function is loaded from install.ps1, because no run of the installer can lock its own temporary file.
function Test-FailedMove {
    $tokens = $null
    $parseErrors = $null
    $installerAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot '..\install.ps1'), [ref]$tokens, [ref]$parseErrors)
    $functionAst = $installerAst.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Move-FileOverTarget' }, $true)
    if (-not $functionAst) { return 'install.ps1 has no Move-FileOverTarget' }
    . ([scriptblock]::Create($functionAst.Extent.Text))

    $sourcePath = Join-Path $root 'move\source.tmp'
    $targetPath = Join-Path $root 'move\target.json'
    New-TestFile $sourcePath 'new'
    New-TestFile $targetPath 'user data'
    (Get-Item -LiteralPath $targetPath).IsReadOnly = $true
    $sourceLock = [System.IO.File]::Open($sourcePath, 'Open', 'Read', 'None')
    try {
        $hasThrown = $false
        try { Move-FileOverTarget -SourcePath $sourcePath -TargetPath $targetPath } catch { $hasThrown = $true }
        if (-not $hasThrown) { 'the move of a locked file did not throw' }
        if (-not (Test-Path -LiteralPath $targetPath)) { return 'the target is gone' }
        if ((Get-Content -Raw -LiteralPath $targetPath).Trim() -cne 'user data') { 'the target content changed' }
        if (-not (Get-Item -LiteralPath $targetPath).IsReadOnly) { 'the target lost its ReadOnly flag' }
    } finally {
        $sourceLock.Dispose()
        if (Test-Path -LiteralPath $targetPath) { (Get-Item -LiteralPath $targetPath).IsReadOnly = $false }
    }
}

function Test-ReadOnlyTarget {
    $clone = Join-Path $root 'clone-readonly'
    New-TestClone $clone
    $profileRoot = New-TestProfile 'readonly'
    $targetPath = Join-Path $profileRoot '.claude\CLAUDE-TEAM.md'
    New-TestFile $targetPath 'old rules'
    (Get-Item -LiteralPath $targetPath).IsReadOnly = $true
    try {
        $run = Invoke-TestInstaller $profileRoot -ScriptPath (Join-Path $clone 'install.ps1')
        if ($run.ExitCode -ne 0) { return "exit code $($run.ExitCode): $($run.ErrorText)" }
        if ((Get-Content -Raw -LiteralPath $targetPath).Trim() -cne 'team rules') { 'the ReadOnly target was not replaced' }
    } finally {
        (Get-Item -LiteralPath $targetPath).IsReadOnly = $false
    }
}

function Test-SettingsChangeDuringCopy {
    $clone = Join-Path $root 'clone-change'
    New-TestClone $clone
    $profileRoot = Join-Path $root 'change'
    $retiredHook = @{ type = 'command'; command = 'pwsh'; args = @('-File', "$(ConvertTo-SlashPath $profileRoot)/.claude/hooks/codegraph-search-guard.ps1") }
    $oldSettings = @{ hooks = @{ PreToolUse = @(@{ matcher = 'Bash'; hooks = @($retiredHook) }) } }
    $null = New-TestProfile 'change' ($oldSettings | ConvertTo-Json -Depth 10)
    $oldSettings['model'] = 'user-model'
    $oldSettings['outputStyle'] = 'UserStyle'
    $changedSettings = @{ GUARDS_TEST_SETTINGS = $oldSettings | ConvertTo-Json -Depth 10 -Compress }
    $settingsFile = Join-Path $profileRoot '.claude\settings.json'
    # Another session: the first copy of the installer changes settings.json.
    $prelude = @'
function global:Copy-Item {
    if (-not $global:isChanged) {
        $global:isChanged = $true
        Set-Content -LiteralPath (Join-Path $env:USERPROFILE '.claude\settings.json') -Value $env:GUARDS_TEST_SETTINGS
    }
    Microsoft.PowerShell.Management\Copy-Item @args
}
'@
    $run = Invoke-TestInstaller $profileRoot -ScriptPath (Join-Path $clone 'install.ps1') -Prelude $prelude -Environment $changedSettings
    if ($run.ExitCode -ne 0) { return "exit code $($run.ExitCode): $($run.ErrorText)" }
    $settings = Read-TestJson $settingsFile
    if ($settings['model'] -cne 'user-model') { "model is '$($settings['model'])', expected user-model" }
    if ($settings['outputStyle'] -cne 'UserStyle') { "outputStyle is '$($settings['outputStyle'])', expected UserStyle" }
    $messageCount = [regex]::Matches($run.Output, 'Removed the retired team PreToolUse hook').Count
    if ($messageCount -ne 1) { "retired hook messages: $messageCount, expected 1" }
}

function Test-InvalidSettings {
    $clone = Join-Path $root 'clone-invalid'
    New-TestClone $clone
    $profileRoot = New-TestProfile 'invalid' '{"model": '
    $run = Invoke-TestInstaller $profileRoot -ScriptPath (Join-Path $clone 'install.ps1')
    if ($run.ExitCode -eq 0) { 'the installer exit code is 0' }
    if (-not $run.ErrorText.Contains('is not valid JSON')) { "the error does not name the JSON: $($run.ErrorText)" }
    if (Test-Path -LiteralPath (Join-Path $profileRoot '.claude\CLAUDE-TEAM.md')) { 'a file was copied before the stop' }
}

function Test-InstalledCommit {
    $clone = Join-Path $root 'clone-commit'
    New-TestClone $clone
    $head = (& $gitPath -C $clone rev-parse HEAD).Trim()
    # Each row: the name, and the file that differs from the commit. An empty file name is the clean clone.
    foreach ($row in @(
            @('clean', ''),
            @('changed claude-home', 'claude-home\CLAUDE-TEAM.md'),
            @('untracked claude-home', 'claude-home\new.md'),
            @('changed mcp', 'mcp\servers.json'),
            @('changed install.ps1', 'install.ps1')
        )) {
        $name, $changedFile = $row
        $changedPath = Join-Path $clone $changedFile
        $originalBytes = if ($changedFile -and (Test-Path -LiteralPath $changedPath)) { [System.IO.File]::ReadAllBytes($changedPath) }
        if ($changedFile) {
            $addedText = if ($changedFile -like '*.json') { "`n" } else { "`n# change" }
            [System.IO.File]::AppendAllText($changedPath, $addedText)
        }
        $profileRoot = New-TestProfile "commit-$($name -replace ' ', '-')"
        $run = Invoke-TestInstaller $profileRoot -ScriptPath (Join-Path $clone 'install.ps1')
        if ($run.ExitCode -ne 0) {
            "${name}: exit code $($run.ExitCode): $($run.ErrorText)"
        } else {
            $installedCommit = (Read-TestJson (Join-Path $profileRoot '.claude\team-setup\install-state.json'))['installedCommit']
            $expectedCommit = if ($changedFile) { $null } else { $head }
            if ($installedCommit -cne $expectedCommit) { "${name}: installedCommit is '$installedCommit', expected '$expectedCommit'" }
        }
        if ($null -ne $originalBytes) {
            [System.IO.File]::WriteAllBytes($changedPath, $originalBytes)
        } elseif ($changedFile) {
            Remove-Item -LiteralPath $changedPath
        }
    }
}

function Test-SettingsLink {
    $clone = Join-Path $root 'clone-link'
    $profileRoot = New-TestProfile 'link'
    $settingsFile = Join-Path $profileRoot '.claude\settings.json'
    $linkedFile = Join-Path $root 'dotfiles\settings.json'
    New-TestFile $linkedFile '{}'
    try {
        New-Item -ItemType SymbolicLink -Path $settingsFile -Target $linkedFile -ErrorAction Stop | Out-Null
    } catch {
        return "SKIP: this user cannot make a symbolic link. $($_.Exception.Message)"
    }
    New-TestClone $clone
    $run = Invoke-TestInstaller $profileRoot -ScriptPath (Join-Path $clone 'install.ps1')
    if ($run.ExitCode -ne 0) { return "exit code $($run.ExitCode): $($run.ErrorText)" }
    if ((Get-Item -LiteralPath $settingsFile -Force).LinkType -ne 'SymbolicLink') { 'settings.json is not a link' }
    if ((Read-TestJson $linkedFile)['model'] -cne 'team-model') { 'the link target did not get the team settings' }
}

# A clone that is behind its origin. The origin has a commit with non-ASCII names and a merge commit.
function New-UpdateFixture {
    param([string]$Name)

    $source = Join-Path $root "$Name-source"
    $origin = Join-Path $root "$Name-origin.git"
    $clone = Join-Path $root "$Name-clone"
    New-TestClone $source
    Invoke-SetupGit 'clone', '--quiet', '--bare', '--template=', $source, $origin
    Invoke-SetupGit '-c', 'core.autocrlf=false', 'clone', '--quiet', '--template=', $origin, $clone

    New-TestFile (Join-Path $source "claude-home\k$([char]0x16F)$([char]0x148).md") 'x'
    $subject = "P$([char]0x159)idej soubor"
    Add-TestCommit $source $subject
    Invoke-CloneGit $source 'switch', '--quiet', '-c', 'side'
    New-TestFile (Join-Path $source 'claude-home\merged.md') 'x'
    Add-TestCommit $source 'side commit'
    Invoke-CloneGit $source 'switch', '--quiet', 'master'
    Invoke-CloneGit $source 'merge', '--quiet', '--no-ff', '-m', 'Merge side branch', 'side'
    Invoke-CloneGit $source 'push', '--quiet', $origin, 'master'

    return @{
        Clone       = $clone
        Subject     = $subject
        ProfileRoot = New-TestProfile $Name
        # Code page 437 makes a UTF-8 decode that depends on the console fail on each machine.
        Run         = @{
            ScriptPath  = Join-Path $clone 'update.ps1'
            Arguments   = '-CheckIntervalMinutes 0'
            Prelude     = '[Console]::OutputEncoding = [System.Text.Encoding]::GetEncoding(437)'
            Environment = @{ GIT_CONFIG_NOSYSTEM = '1'; GIT_CONFIG_GLOBAL = 'NUL' }
        }
    }
}

function Test-UpdaterUntrackedFile {
    $fixture = New-UpdateFixture 'update-untracked'
    New-TestFile (Join-Path $fixture.Clone 'mcp\extra.json') '{}'
    $run = $fixture.Run
    $result = Invoke-TestInstaller $fixture.ProfileRoot @run
    if ($result.ExitCode -ne 0) { return "exit code $($result.ExitCode): $($result.ErrorText)" }
    if (-not $result.Output.Contains('untracked files in claude-home or mcp')) { "no stop message: $($result.Output)" }
    if (Test-Path -LiteralPath (Join-Path $fixture.Clone 'claude-home\merged.md')) { 'the update merged' }
}

function Test-UpdaterLog {
    $fixture = New-UpdateFixture 'update-log'
    $run = $fixture.Run
    $result = Invoke-TestInstaller $fixture.ProfileRoot @run
    if ($result.ExitCode -ne 0) { return "exit code $($result.ExitCode): $($result.ErrorText)" }
    $logText = [System.IO.File]::ReadAllText((Join-Path $fixture.ProfileRoot '.claude\team-setup\update.log'))
    if (-not $logText.Contains($fixture.Subject)) { 'update.log lacks the non-ASCII commit subject' }
    if (-not $logText.Contains("Installed k$([char]0x16F)$([char]0x148).md")) { 'update.log lacks the non-ASCII installer output' }
    if ($logText -notmatch 'Merge side branch\r?\nA\tclaude-home/merged\.md') { 'update.log lacks the changed file of the merge commit' }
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
$skippedCount = 0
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

    foreach ($command in 'git restore a.txt', 'git rm -f a.txt', 'git checkout .', 'git checkout :/', 'git branch --move x') {
        Add-ToolCase "Bash $command" deny @{ command = $command } -LogContains '(rule git)'
    }
    Add-ToolCase 'sed --in-place' deny @{ command = 'sed --in-place s/a/b/ a.txt' }
    Add-ToolCase 'alias function in a pwsh heredoc' deny @{ command = "pwsh <<'EOF'`nfunction ls { 1 }`nEOF" } -LogContains '(rule alias)'
    Add-ToolCase 'alias function piped to pwsh' deny @{ command = "echo 'function ls { 1 }' | pwsh -Command -" } -LogContains '(rule alias)'

    $editAliasPath = Join-Path $project 'edit-alias.ps1'
    New-TestFile $editAliasPath '$count = 1'
    Add-ToolCase 'Edit that adds an alias function' deny @{ file_path = $editAliasPath; old_string = '$count = 1'; new_string = 'function ls { 1 }' } -ToolName 'Edit' -Tag 'alias-edit-ps1' -LogContains '(rule alias-edit-ps1)'
    $editParamPath = Join-Path $project 'edit-param.ps1'
    New-TestFile $editParamPath 'function Get-Thing { param([string]$Service) $count = 1 }'
    Add-ToolCase 'Edit that adds a parameter-case violation' deny @{ file_path = $editParamPath; old_string = '$count = 1'; new_string = '$service = 1' } -ToolName 'Edit' -Tag 'alias-edit-ps1' -LogContains 'param-case'

    # The PowerShell command forms. The guard reads them from the syntax tree.
    foreach ($row in @(
            @('git commit in a brace with no space', 'if ($x) {git commit -m x}'),
            @('sed -i in a brace with no space', 'if ($x) {sed -i s/a/b/ a.txt}'),
            @('git reset in a parenthesis argument', 'Write-Output (git reset --hard)'),
            @('git commit after --%', 'git --% commit -m x'),
            @('git reset in an expandable string', 'Write-Output "$(git reset --hard)"'),
            @('git commit in a text with a parse error', 'git commit -m x; if (')
        )) {
        Add-ToolCase "PowerShell $($row[0])" deny @{ command = $row[1] } -ToolName 'PowerShell'
    }
    Add-ToolCase 'PowerShell git commit as text and in a here-string' allow @{ command = "Write-Output `"git commit`"; `$a = @'`ngit commit -m x`n'@" } -ToolName 'PowerShell'
    Add-ToolCase 'git agent commits in a brace with no space' allow @{ command = 'if ($x) {git commit -m x}' } -ToolName 'PowerShell' -AgentType 'git'

    foreach ($row in @(
            @('git -C with an escaped space', 'git -C /d/my\ repo commit -m x'),
            @('git commit after an escaped backslash', 'X=a\\ git commit -m x'),
            @('cmd /c git commit', 'cmd /c git commit -m x'),
            @('cmd //c git commit', 'cmd //c git commit -m x'),
            @('git commit in a case branch', 'case $x in a) git commit -m x;; esac'),
            @('sed -i in a case branch', 'case $x in a) sed -i s/a/b/ a.txt;; esac')
        )) {
        Add-ToolCase "Bash $($row[0])" deny @{ command = $row[1] }
    }
    Add-ToolCase 'Bash cmd /c echo of git commit' allow @{ command = 'cmd /c echo git commit' }

    # Each attribution case uses the git agent, so only the attribution guard can deny it.
    foreach ($row in @(
            @('a generated-with line', 'git commit -m "Generated with Claude Code"'),
            @('a -by trailer with a model name', 'git commit -m "Assisted-by: Claude"'),
            @('the Anthropic address', 'git commit -m "Contact noreply@anthropic.com"'),
            @('--trailer', 'git commit -m x --trailer "Co-Authored-By=Someone"'),
            @('a message attached to -am', 'git commit -am"Co-Authored-By: Someone"'),
            @('a message in a Bash variable', "m='$attributionLine'; git commit -m `"`$m`"")
        )) {
        Add-ToolCase "attribution in $($row[0])" deny @{ command = $row[1] } -AgentType 'git' -LogContains '(rule attr)'
    }
    Add-ToolCase 'attribution in a PowerShell variable' deny @{ command = "`$m = '$attributionLine'; git commit -m `$m" } -ToolName 'PowerShell' -AgentType 'git' -LogContains '(rule attr)'
    Add-ToolCase 'attribution in a PowerShell here-string' deny @{ command = "git commit -m @'`nSubject`n`n$attributionLine`n'@" } -ToolName 'PowerShell' -AgentType 'git' -LogContains '(rule attr)'
    Add-ToolCase 'a log search for attribution before a variable message' allow @{ command = "git log --grep='Co-Authored-By:'; git commit -m `"`$m`"" } -AgentType 'git'

    $projectDrivePath = '/' + $project.Substring(0, 1).ToLowerInvariant() + (ConvertTo-SlashPath $project.Substring(2))
    $messageTemp = Join-Path $root 'message-temp'
    New-TestFile (Join-Path $messageTemp 'tmp-msg.txt') "Subject`n`n$attributionLine"
    New-TestFile (Join-Path $project 'my msg.txt') "Subject`n`n$attributionLine"
    Add-ToolCase 'attribution in a -F file with a /c/ path' deny @{ command = "git commit -F $projectDrivePath/msg.txt" } -AgentType 'git' -LogContains '(rule attr)'
    Add-ToolCase 'attribution in a -F file with a /tmp path' deny @{ command = 'git commit -F /tmp/tmp-msg.txt' } -AgentType 'git' -LogContains '(rule attr)' -Environment @{ TEMP = $messageTemp; TMP = $messageTemp }
    Add-ToolCase 'attribution in a -F file below a -C /c/ folder' deny @{ command = "git -C $projectDrivePath commit -F msg.txt" } -AgentType 'git' -LogContains '(rule attr)' -ExtraFields @{ cwd = $messageTemp }
    Add-ToolCase 'attribution in a -F file with an escaped space' deny @{ command = 'git commit -F my\ msg.txt' } -AgentType 'git' -LogContains '(rule attr)'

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
    Add-DeleteCase 'a delete word after an open quote' ask 'echo "a; rm -rf x' -ToolName 'Bash'
    Add-DeleteCase 'a quoted path with a backslash and a space' ask "rm -rf '$project\a\ b'" -ToolName 'Bash'
    Add-DeleteCase 'a variable that printf -v changes' ask "d='$scratchpad\a'; printf -v d %s x; rm -rf `"`$d`"" -ToolName 'Bash'
    Add-DeleteCase 'a variable that printf -vd changes' ask "d='$scratchpad\a'; printf -vd %s x; rm -rf `"`$d`"" -ToolName 'Bash'
    Add-DeleteCase 'a deny of git reset --hard after -C wins over the delete ask' deny "rm -rf $outsideSlashes; git -C ../x reset --hard" -ToolName 'Bash' -LogContains '(rule git)'
    Add-DeleteCase 'a variable that Set-Variable changes' ask "`$d = '$scratchpad\a'; Set-Variable d 'x'; Remove-Item `$d"

    # The worktree mode indexes a new worktree only when its main checkout has an index.
    foreach ($row in @(@('wt-command', $true), @('wt-enter', $true), @('wt-plain', $false))) {
        $repository = Join-Path $root $row[0]
        Invoke-SetupGit 'init', '--quiet', '--template=', '--initial-branch=master', $repository
        Invoke-CloneGit $repository 'commit', '--quiet', '--allow-empty', '-m', 'first'
        Invoke-CloneGit $repository 'worktree', 'add', '--quiet', '-b', 'side', "$repository-tree"
        if ($row[1]) { New-TestFile (Join-Path $repository '.codegraph\codegraph.db') }
    }
    $initScript = Join-Path $HooksRoot 'codegraph-init.ps1'
    $commandPayload = New-Payload -ToolName 'Bash' -ToolInput @{ command = "git -C `"$(ConvertTo-SlashPath (Join-Path $root 'wt-command'))`" worktree add -b side x" }
    Add-Case 'init: worktree mode indexes the worktree of a git -C command' (New-Step -Script $initScript -Arguments 'worktree' -InputText $commandPayload -Expect allow -PathName 'init' -PresentPath (Join-Path $root 'wt-command-tree\.codegraph\codegraph.db'))
    $enterPayload = New-Payload -ToolName 'EnterWorktree' -ToolInput @{ name = 'side' } -ExtraFields @{ cwd = (Join-Path $root 'wt-enter') }
    Add-Case 'init: worktree mode indexes after EnterWorktree' (New-Step -Script $initScript -Arguments 'worktree' -InputText $enterPayload -Expect allow -PathName 'init' -PresentPath (Join-Path $root 'wt-enter-tree\.codegraph\codegraph.db'))
    $plainPayload = New-Payload -ToolName 'EnterWorktree' -ToolInput @{ name = 'side' } -ExtraFields @{ cwd = (Join-Path $root 'wt-plain') }
    Add-Case 'init: worktree mode leaves a worktree of an unindexed checkout' (New-Step -Script $initScript -Arguments 'worktree' -InputText $plainPayload -Expect allow -PathName 'init' -AbsentPath (Join-Path $root 'wt-plain-tree\.codegraph'))

    # A fake git records that the hook started git. It never reads the path.
    $gitMarker = Join-Path $root 'fakegit.marker'
    New-TestFile (Join-Path $root 'bin-fakegit\git.cmd') "@echo off`r`necho x> `"$gitMarker`"`r`nexit /b 1"
    $uncPayload = @{ session_id = 'start'; cwd = '\\no-such-server\share'; hook_event_name = 'SessionStart' } | ConvertTo-Json -Compress
    $localPayload = @{ session_id = 'start'; cwd = $project; hook_event_name = 'SessionStart' } | ConvertTo-Json -Compress
    Add-Case 'init: startup with a UNC cwd starts no git' @(
        (New-Step -Script $initScript -InputText $uncPayload -Expect allow -PathName 'fakegit' -AbsentPath $gitMarker),
        (New-Step -Script $initScript -InputText $localPayload -Expect allow -PathName 'fakegit' -PresentPath $gitMarker)
    )

    # SystemRoot points to an empty folder, so notify.ps1 cannot start Windows PowerShell and shows no toast.
    $notifyWrapper = Join-Path $root 'notify-wrapper.ps1'
    New-TestFile $notifyWrapper "`$env:SystemRoot = '$(Join-Path $root 'no-windows')'`n& '$(Join-Path $HooksRoot 'notify.ps1')'"
    foreach ($row in @(
            @('a finished turn gets a toast', @{ hook_event_name = 'Stop'; last_assistant_message = 'Done.' }, $true),
            @('the wait line gets no toast', @{ hook_event_name = 'Stop'; last_assistant_message = "Waiting for agents. Nothing needed from you now." }, $false),
            @('a running background task gets no toast', @{ hook_event_name = 'Stop'; background_tasks = @(@{ id = 'b1' }) }, $false),
            @('a subagent gets no toast', @{ hook_event_name = 'Stop'; agent_id = 'a1' }, $false),
            @('a question gets a toast', @{ hook_event_name = 'PreToolUse'; tool_name = 'AskUserQuestion'; tool_input = @{ questions = @(@{ question = 'Which?' }) } }, $true)
        )) {
        $name, $fields, $hasToast = $row
        $fields['session_id'] = 's1'
        $stampFile = Join-Path $root "profiles\$($cases.Count)\.claude\cache\notify\s1.last"
        $stepCheck = if ($hasToast) { @{ PresentPath = $stampFile } } else { @{ AbsentPath = $stampFile } }
        Add-Case "notify: $name" (New-Step -Script $notifyWrapper -InputText ($fields | ConvertTo-Json -Depth 5 -Compress) -Expect allow @stepCheck)
    }

    $statusFolder = Join-Path $root 'status-project'
    New-TestFile (Join-Path $statusFolder '.git\HEAD') 'ref: refs/heads/status-branch'
    $statusPayload = @{
        session_id     = 'status'
        workspace      = @{ current_dir = $statusFolder }
        model          = @{ display_name = 'Test Model' }
        context_window = @{ current_usage = @{ input_tokens = 250000 }; context_window_size = 1000000; used_percentage = 25 }
    } | ConvertTo-Json -Depth 5 -Compress
    $statusScript = Join-Path $HooksRoot '..\statusline.ps1'
    Add-Case 'statusline: the folder, the branch, the model, and the context' (New-Step -Script $statusScript -InputText $statusPayload -Expect text -Contains 'status-project', 'status-branch', 'Test Model', 'ctx 25%')
    Add-Case 'statusline: invalid JSON still prints a line' (New-Step -Script $statusScript -InputText '{"model": ' -Expect text)

    $compactScript = Join-Path $HooksRoot '..\skills\strategic-compact\suggest-compact.ps1'
    $transcript = Join-Path $root 'transcript.jsonl'
    New-TestFile $transcript '{"message":{"usage":{"input_tokens":200000}}}'
    $compactPayload = @{ session_id = 'compact'; transcript_path = $transcript; hook_event_name = 'UserPromptSubmit' } | ConvertTo-Json -Compress
    $compactStep = @{ Script = $compactScript; InputText = $compactPayload; Environment = @{ COMPACT_CONTEXT_WINDOW = ''; COMPACT_CONTEXT_PERCENT = '' } }
    Add-Case 'compact: one reminder for one level' @(
        (New-Step @compactStep -Expect message -Contains 'Context is at 20%'),
        (New-Step @compactStep -Expect allow)
    )

    # A global option before the subcommand. settings.json does not see these commands, so the guard does.
    foreach ($row in @(
            @('Bash', 'git -C ../x clean -f', 'git'),
            @('Bash', 'git -c a.b=1 rebase main', ''),
            @('Bash', 'git --no-pager filter-branch', 'git'),
            @('Bash', 'git -C ../x branch -D y', ''),
            @('Bash', 'git -C ../x checkout -- a', 'git'),
            @('PowerShell', 'git -C ../x clean -f', ''),
            @('PowerShell', 'git -C ../x rebase main', 'git'),
            @('PowerShell', 'git -C ../x filter-branch', ''),
            @('PowerShell', 'git -c a.b=1 branch -D y', 'git'),
            @('PowerShell', 'git --no-pager checkout -- a', 'git')
        )) {
        $shell, $command, $agent = $row
        Add-ToolCase "$shell $command asks, agent '$agent'" ask @{ command = $command } -ToolName $shell -AgentType $agent -LogContains '(rule git)'
    }
    Add-ToolCase 'git -C reset --hard from the git agent' deny @{ command = 'git -C ../x reset --hard' } -AgentType 'git' -LogContains '(rule git)'
    Add-ToolCase 'git -C reset --hard from another agent' deny @{ command = 'git -C ../x reset --hard' } -ToolName 'PowerShell' -LogContains '(rule git)'
    Add-ToolCase 'git -C checkout -- from another agent' deny @{ command = 'git -C ../x checkout -- a' } -LogContains '(rule git)'
    Add-ToolCase 'a deny of the git guard wins over its ask' deny @{ command = 'git -C ../x clean -f; git commit -m x' } -LogContains '(rule git)'
    Add-ToolCase 'destructive words in a message and a log search' allow @{ command = 'git -C ../x commit -m "clean rebase reset --hard branch -D"; git -C ../x log --grep="reset --hard"' } -AgentType 'git'
    Add-ToolCase 'harmless forms after -C' allow @{ command = 'git -C ../x reset --soft HEAD~1; git -C ../x checkout main; git -C ../x branch -d y' } -AgentType 'git'
    Add-ToolCase 'destructive commands with no global option' allow @{ command = 'git clean -f; git rebase main; git filter-branch; git branch -D y; git checkout -- a; git reset --soft HEAD~1' } -AgentType 'git'
    foreach ($command in 'git reset HEAD~1 --hard', 'bash -c "git reset --hard"') {
        Add-ToolCase "$command from the git agent" deny @{ command = $command } -AgentType 'git' -LogContains '(rule git)'
    }

    # An unquoted `$(...)` as the folder after -C.
    foreach ($row in @(
            @('Bash', 'deny', 'git -C $(git rev-parse --show-toplevel) reset --hard'),
            @('Bash', 'ask', 'git -C $(pwd) clean -fdx'),
            @('Bash', 'deny', 'x=$(git -C $(pwd) reset --hard)'),
            @('PowerShell', 'deny', 'gci D:\git | % { git -C $($_.FullName) reset --hard }'),
            @('PowerShell', 'ask', 'gci D:\git | % { git -C D:\git\$($_.Name) clean -fdx }')
        )) {
        $shell, $expected, $command = $row
        Add-ToolCase "$shell $command" $expected @{ command = $command } -ToolName $shell -LogContains '(rule git)'
    }
    Add-ToolCase 'attribution after a -C substitution folder' deny @{ command = "git -C `$(pwd) commit -m `"Subject`n`n$attributionLine`"" } -AgentType 'git' -LogContains '(rule attr)'
    Add-ToolCase 'git -C a substitution folder status' allow @{ command = 'git -C $(pwd) status' }
    Add-ToolCase 'a heredoc commit message that names git reset --hard' allow @{ command = "git commit -m `"`$(cat <<'EOF'`nSubject`n`nThe guard's deny of git reset --hard (also after -C) stays.`nEOF`n)`"" } -AgentType 'git'

    # A `)` of a list marker in a heredoc does not end the substitution, so the quoted text stays text.
    Add-ToolCase 'a heredoc pull request body with a list marker and a quoted git commit' allow @{ command = "gh pr create --title x --body `"`$(cat <<'EOF'`n1) Run `"git add . && git commit -m x`" after the build`n2) Done`nEOF`n)`"" }
    Add-ToolCase 'a heredoc commit message with a list marker and a quoted git reset --hard' allow @{ command = "git commit -m `"`$(cat <<'EOF'`nSubject`n`n1) Deny `"cd x && git reset --hard HEAD~1`" too`nEOF`n)`"" } -AgentType 'git'
    Add-ToolCase 'a heredoc pull request body with a list marker and a quoted git -C clean' allow @{ command = "gh pr create --title x --body `"`$(cat <<'EOF'`n1) Run `"cd x; git -C y clean -fdx now`" after`nEOF`n)`"" }

    # The process timeout of the runner fails this case when the deep nesting makes the hook slow.
    Add-ToolCase 'git commit before 600 nested substitutions' deny @{ command = 'git commit -m x; echo ' + ('$(a ' * 600) + (')' * 600) } -LogContains '(rule git)'
    Add-ToolCase 'a deny after a -C substitution folder wins over an earlier ask' deny @{ command = 'git -C x clean -f; git -C $(pwd) reset --hard' } -LogContains '(rule git)'

    # An odd quote in a quoted substitution does not turn a later heredoc body or comment into a command.
    Add-ToolCase 'a file heredoc that names git commit after a quoted substitution with an odd quote' allow @{ command = "N=`"`$(grep -c '`"' a.json)`"`ncat > n.md <<'EOF'`ngit commit -m x`nEOF" }
    Add-ToolCase 'a comment that names git commit after a quoted substitution with an odd quote' allow @{ command = "V=`"`$(awk -F'`"' '{print `$2}' a.txt)`"`n# Build first; git commit comes later" }

    # A wrapper argument that ends in cmd does not hide the git command.
    foreach ($command in 'env PATH="/c/Program Files/Git/cmd" git commit -m x', 'env -C D:\cmd git commit -m x', 'env -C D:\cmd git -C /c commit -m x', 'xargs cmd /d /c git commit -m x', 'cmd //C git commit -m x') {
        Add-ToolCase "Bash $command" deny @{ command = $command } -LogContains '(rule git)'
    }

    # The first copy of the installer changes settings.json, as another session does.
    $raceClone = Join-Path $root 'clone-race'
    New-TestClone $raceClone
    $raceWrapper = Join-Path $root 'race-wrapper.ps1'
    New-TestFile $raceWrapper @"
param([string]`$Race)
if (-not `$env:USERPROFILE.StartsWith('$root\')) { exit 97 }
`$global:race = `$Race
function global:Copy-Item {
    `$settings = Join-Path `$env:USERPROFILE '.claude\settings.json'
    switch (`$global:race) {
        'empty' { [System.IO.File]::WriteAllText(`$settings, '') }
        'blank' { [System.IO.File]::WriteAllText(`$settings, '  ') }
        'deleted' { [System.IO.File]::Delete(`$settings) }
    }
    `$global:race = ''
    Microsoft.PowerShell.Management\Copy-Item @args
}
try { & '$(Join-Path $raceClone 'install.ps1')' -UseSavedSwitches } catch { [Console]::Out.Write(`$_.Exception.Message); exit 1 }
[Console]::Out.Write((Get-Content -Raw -LiteralPath (Join-Path `$env:USERPROFILE '.claude\settings.json')))
"@
    foreach ($row in @(
            @('emptied', 'empty', [byte[]]@()),
            @('left with whitespace only', 'blank', [byte[]](32, 32)),
            @('deleted', 'deleted', $null)
        )) {
        $name, $race, $expectedBytes = $row
        $profileRoot = New-TestProfile "profiles\$($cases.Count)" '{"model":"user-model"}'
        $fileCheck = @{ FilePath = Join-Path $profileRoot '.claude\settings.json' }
        if ($null -ne $expectedBytes) { $fileCheck['ExpectedBytes'] = $expectedBytes }
        Add-Case "install: settings.json $name during the copy is not written" (New-Step -Script $raceWrapper -Arguments '-Race', $race -InputText '' -Expect text -ExitCode 1 -Contains 'held settings at the start of this run' -PathName 'init' @fileCheck)
    }
    foreach ($row in @(@('no settings.json', ''), @('a blank settings.json', '  '))) {
        $name, $startText = $row
        $null = New-TestProfile "profiles\$($cases.Count)" $startText
        Add-Case "install: $name at the start gets the team settings" (New-Step -Script $raceWrapper -InputText '' -Expect text -Contains '"team-model"' -PathName 'init')
    }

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

            if ($process.ExitCode -ne $step.ExitCode) { $problems.Add("step $stepNumber exit code $($process.ExitCode), expected $($step.ExitCode): $output") }
            if ($errorOutput) { $problems.Add("step $stepNumber wrote to stderr: $errorOutput") }
            if (-not $step.ErrorLogExpected -and -not ($step.LogContains -contains '[ERROR]') -and $logText.Contains('[ERROR]')) { $problems.Add("step $stepNumber logged an error: $($logText.Trim())") }

            $checkedText = $output
            if ($step.Expect -eq 'allow') {
                if ($output) { $problems.Add("step $stepNumber expected allow, got: $output") }
            } elseif ($step.Expect -eq 'text') {
                if (-not $output) { $problems.Add("step $stepNumber printed nothing") }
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
            if ($step.PresentPath -and -not (Test-Path -LiteralPath $step.PresentPath)) { $problems.Add("step $stepNumber did not make '$($step.PresentPath)'") }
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
        'CLAUDE-MAIN.md: 9500 characters or less'        = $rulesText.Length -le 9500
        'orchestrate.md: 18500 characters or less'       = (Get-Content -Raw -LiteralPath (Join-Path $claudeHomeSource 'commands\orchestrate.md')).Length -le 18500
    }

    $permissions = $settings['permissions']
    $allEntries = @($permissions['allow']) + @($permissions['deny']) + @($permissions['ask'])
    $colonEntries = @($allEntries | Where-Object { $_.EndsWith(':*)') })
    $plainSqlEntries = @($allEntries | Where-Object { $_ -match '^(Bash|PowerShell)\((DROP|TRUNCATE)\s' })
    $distinctEntries = [System.Collections.Generic.HashSet[string]]::new([string[]]$allEntries, [System.StringComparer]::Ordinal)
    $requiredDeny = @('Bash(rm -rf /)')
    $requiredAsk = @('PowerShell(Start-Process *RunAs*)')
    foreach ($tool in 'Bash', 'PowerShell') {
        foreach ($pattern in 'git push --force-with-lease*', 'git push * --force-with-lease*', 'git -C * push --force-with-lease*', 'git -C * push * --force-with-lease*', 'git push * :**', 'git -C * push * :**', 'sqlcmd*TRUNCATE *') {
            $requiredDeny += "$tool($pattern)"
        }
    }
    # A * after -C also covers a commit message, so tool-guard.ps1 checks every other git -C command.
    $wideEntries = @($allEntries | Where-Object { $_.Contains('git -C ') -and $_ -cnotmatch '^(Bash|PowerShell)\(git -C \* push[ )]' })
    $staticChecks["settings: a git -C entry is for push only $wideEntries"] = $wideEntries.Count -eq 0
    $requiredDeny += 'PowerShell(Invoke-Sqlcmd*TRUNCATE *)'
    $missingDeny = @($requiredDeny | Where-Object { $_ -cnotin @($permissions['deny']) })
    $missingAsk = @($requiredAsk | Where-Object { $_ -cnotin @($permissions['ask']) })
    $staticChecks["settings: no permission entry ends in :* $colonEntries"] = $colonEntries.Count -eq 0
    $staticChecks["settings: no plain SQL entry $plainSqlEntries"] = $plainSqlEntries.Count -eq 0
    $staticChecks['settings: no permission entry is a duplicate'] = $distinctEntries.Count -eq $allEntries.Count
    $staticChecks["settings: the deny entries exist, missing: $missingDeny"] = $missingDeny.Count -eq 0
    $staticChecks["settings: the ask entries exist, missing: $missingAsk"] = $missingAsk.Count -eq 0
    $staticChecks['settings: rm -rf /* is not denied'] = 'Bash(rm -rf /*)' -cnotin @($permissions['deny'])

    $untrackedSentence = 'Also run `git status --porcelain -uall`. Read each `??` file of the task in full.'
    foreach ($relativePath in 'agents\reviewer.md', 'agents\docs-updater.md', 'commands\orchestrate.md', 'team-rules\shared\implementer-rules.md', 'team-rules\steps\final-suite.md', 'team-rules\workflows\review.md') {
        $staticChecks["${relativePath}: holds the untracked-file sentence"] = (Get-Content -Raw -LiteralPath (Join-Path $claudeHomeSource $relativePath)).Contains($untrackedSentence)
    }

    # Move-Item -Force deletes the target before the move.
    foreach ($scriptName in 'install.ps1', 'update.ps1') {
        $parseTokens = $null
        $parseErrors = $null
        $scriptAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot "..\$scriptName"), [ref]$parseTokens, [ref]$parseErrors)
        $moveCalls = $scriptAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq 'Move-Item' }, $true)
        $staticChecks["${scriptName}: no Move-Item call"] = @($moveCalls).Count -eq 0
    }

    foreach ($check in $staticChecks.GetEnumerator()) {
        if ($check.Value) { $passedCount++ } else { $failures.Add($check.Key) }
    }

    $upgradeProblems = @(Test-Upgrade)

    $installerTests = [ordered]@{
        'install: a failed move keeps the target and its ReadOnly flag' = 'Test-FailedMove'
        'install: a ReadOnly target is replaced'                        = 'Test-ReadOnlyTarget'
        'install: a settings.json change during the copy survives'      = 'Test-SettingsChangeDuringCopy'
        'install: invalid settings.json stops before the first copy'    = 'Test-InvalidSettings'
        'install: installedCommit is null for uncommitted files'        = 'Test-InstalledCommit'
        'install: a symbolic link at settings.json stays a link'        = 'Test-SettingsLink'
        'update: an untracked mcp file stops the update'                = 'Test-UpdaterUntrackedFile'
        'update: the log holds non-ASCII text and the changed files'    = 'Test-UpdaterLog'
    }
    foreach ($test in $installerTests.GetEnumerator()) {
        $problems = @(try { & $test.Value } catch { "$($_.Exception.Message) at line $($_.InvocationInfo.ScriptLineNumber)" })
        if ($problems.Count -eq 0) {
            $passedCount++
        } elseif ($problems[0].StartsWith('SKIP: ')) {
            $skippedCount++
            Write-Host "SKIP $($test.Key): $($problems[0].Substring(6))"
        } else {
            $failures.Add("$($test.Key): $($problems -join '; ')")
        }
    }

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
Write-Host ('Passed {0}, failed {1}, skipped {2}, in {3:n1} s' -f $passedCount, $failures.Count, $skippedCount, $stopwatch.Elapsed.TotalSeconds)
if ($failures.Count -gt 0) { exit 1 }
exit 0
