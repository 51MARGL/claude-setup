$ErrorActionPreference = 'Stop'

$exemptAgentTypes = @('Explore', 'explore-web', 'git', 'devops', 'pr-reviewer', 'claude-code-guide', 'statusline-setup')

try {
    [Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $payload = [Console]::In.ReadToEnd() | ConvertFrom-Json
    if (-not $payload) { exit 0 }
    if ([string]$payload.agent_type -in $exemptAgentTypes) { exit 0 }

    $rulesPath = Join-Path $PSScriptRoot '..\CLAUDE-SUBAGENT.md'
    if (-not (Test-Path -LiteralPath $rulesPath)) {
        $hookOutput = @{ systemMessage = 'CLAUDE-SUBAGENT.md is missing. The subagent rules did not load.' }
        Write-Output ($hookOutput | ConvertTo-Json -Depth 5 -Compress -EscapeHandling EscapeNonAscii)
        exit 0
    }

    $hookOutput = @{
        hookSpecificOutput = @{
            hookEventName     = 'SubagentStart'
            additionalContext = Get-Content -LiteralPath $rulesPath -Raw
        }
    }
    Write-Output ($hookOutput | ConvertTo-Json -Depth 5 -Compress -EscapeHandling EscapeNonAscii)
} catch {
    $hookOutput = @{ systemMessage = "subagent-rules.ps1 failed: $($_.Exception.Message) The subagent rules did not load." }
    Write-Output ($hookOutput | ConvertTo-Json -Depth 5 -Compress -EscapeHandling EscapeNonAscii)
    exit 0
}
exit 0
