# The installer: settings.json merge, MCP servers, and CodeGraph install

- **`claude-home\settings.json`**: merged, not copied:
  - `permissions.allow`: team entries are added. A team entry that you delete from this file stays on
    every machine that has it, so an allow entry is a permanent grant on each machine.
    `permissions.ask` and `permissions.deny`: at each run, the installer replaces the list of the user
    with the team list. So a deleted team entry leaves each install, and an entry that the user added
    is removed. The installer makes no backup and prints no message about it. The allow entries
    let the main session read `~/.claude/commands/orchestrate.md`, `~/.claude/team-rules/**`, and
    `STE.md` with no prompt. The allow entry `mcp__codegraph__codegraph_explore` lets the
    main session and each agent call CodeGraph with no prompt. The allow entry `mcp__playwright__browser_type`
    lets the browser check of `tester` type into a field with no prompt. The deny list holds the
    other Playwright tools that run code or upload files. A trailing `:*` in a permission rule means a
    space and `*`, so a rule that ends in a literal colon is written `:**`, such as
    `PowerShell(Remove-Item HKLM:**)`. The only `git -C *` entries are for `git push`, because a `*`
    after `-C` also matches a commit message. `tool-guard.ps1` checks the other `git -C` commands
    (`docs\tool-guard.md`). The main session reads the `orchestrate.md` path and the `team-rules` path again after a
    compact. It loads the whole playbook with the Skill tool, and it reads single sections of the file. Claude Code reads with no approval only inside the working directory and the
    additional directories. The deny entries guard the usual command form. They are not a security
    boundary around the program.
  - `env` and other top-level keys (`model`, `effortLevel`, `attribution`, `tui`,
    `skipWorkflowUsageWarning`, `disableClaudeAiConnectors`, `disableWorkflows`, `skillOverrides`,
    `autoCompactWindow`, `env.CODEGRAPH_TELEMETRY`, ...): the installer adds a key only when
    the user does not have it. A changed or deleted value never reaches an existing install. No retire
    list exists for these keys. The team value of `autoCompactWindow` is 1000000. A `modelSettings`
    entry of the user wins over it.
    `env.CLAUDE_CODE_FORK_SUBAGENT` `0` stops the `agent_summary` calls. Every 30 s, such a call
    sends the full transcript of each background agent to the model. It is only for the label in
    the agents panel. The value `0` also disables fork subagents. No team file uses a fork
    subagent. A user who needs fork subagents sets the value `1` in their own `settings.json`.
    The installer keeps that value. A later delete of the key does not turn the calls back on for an
    existing install.
  - `hooks`: a hook has the identity `command` + `args` + matcher group. A hook with new `args` or a
    new `matcher` is added as a second hook. In an existing team hook, the installer updates only
    `timeout`, `async`, `statusMessage`, and `if`. The team value replaces the value of the user, and
    the installer makes no backup of `settings.json`. When the team hook has no `async` or no `if`,
    the installer deletes that key. When the team hook has no `timeout` or no `statusMessage`, the
    value of the user stays. All other keys of the hook stay, and a hook that is not a team hook
    stays unchanged. To retire a team hook, add its
    event, exact matcher, and script path to `$retiredTeamHooks` in `install.ps1`. The installer
    removes a hook when the script path is in any of its `args`, in a group with that event and that
    exact matcher. The old guard group with the matcher `Grep|Glob|Bash|PowerShell` is in
    `$retiredTeamHooks`. A hook can have an `if` key, a
    permission rule that limits when the hook runs.
    The `PreToolUse` groups with the matcher `Bash` and `PowerShell` are in `$retiredTeamHooks` too,
    with 4 entries: one for `codegraph-search-guard.ps1` and one for `tool-guard.ps1` in each group.
    A user's own hook in such a group stays. The removal runs at each install and compares the
    matcher exactly. So a new team handler for one of these scripts needs a matcher text that differs
    from each retired one, or the next install removes it first.
    The retired hook `codegraph-search-guard.ps1` has 3 more entries: `PreToolUse` with the matcher
    `Grep|Glob` and `Bash|PowerShell`, and `PostToolUse` with the matcher
    `mcp__codegraph__codegraph_explore`. `tool-guard.ps1` stays active in `Bash|PowerShell`, so it has
    no entry there. The `SubagentStart` matcher of `subagent-rules.ps1` that also skips `Explore` is
    in `$retiredTeamHooks` too. Otherwise both groups stay, and the rules load twice.
    The `Notification` hook of `notify.ps1` has the matcher
    `permission_prompt|elicitation_dialog|elicitation_url_dialog`.
  - `statusLine`: replaced.
  - The `SessionStart` hook of `update.ps1` runs at `startup` only. A `resume`, `clear`, or `compact`
    does not start an update.
  - `install-state.json` holds no `settingsHash`. Its `installedCommit` is null when
    `git status --porcelain` lists a change or an untracked file in `claude-home`, `mcp`, or
    `install.ps1`, or when that command fails. `update.ps1` then installs again, so a copy of
    uncommitted files does not stay.
  - The installer writes `settings.json` after all plain files. It reads the file two times. The first
    read is before the first copy: it stops the run when the file is not valid JSON. The second read is
    directly before the write, because another session can change the file during the copy. The merge
    and the output style plan use the second read. When the file held settings at the start of the run,
    and it is missing or blank at the second read, the installer throws and does not write it. The
    plain files are then already copied. A new run with a file that is still missing or blank writes
    the team settings, as a first install does.
  - When `settings.json` is a symbolic link, the installer writes to the target of the link. The test
    of this case is skipped on an account that cannot create a symbolic link.
  - A plain file is copied to `<target>.team-setup.tmp` first. Then `Move-FileOverTarget` moves it to
    the target. After a failure, the installer deletes the `.tmp` file and throws.
  - Each file move in `install.ps1` uses `Move-FileOverTarget`. It calls `[System.IO.File]::Move` with
    overwrite, so a failed move keeps the target. `Move-Item -Force` deletes the target before the
    move. The function clears a ReadOnly attribute on the target first, and sets it again when the
    move fails. `update.ps1` calls `[System.IO.File]::Move` directly. A test fails when one of the two
    scripts calls `Move-Item`.
- **`mcp\servers.json`**: an entry has the type `stdio` or `http`. The installer adds it with
  `claude mcp add --scope user`. An entry with `alwaysLoad` is added with
  `claude mcp add-json --scope user`. The JSON argument gets `\"` escapes under Legacy mode, and
  under Windows mode when `claude` is a `.cmd` or `.bat` file. The installer never changes an
  existing server, with one exception. It replaces a server that has no `alwaysLoad` when the entry
  has `alwaysLoad`, `type`, `command`, and `args` are the same, `env` is absent or empty, and the
  server has no other key. It removes the server, then adds it with `add-json`. On an add failure it
  adds the old entry again, and then warns in a saved-switches run and throws in a manual run. It
  skips with a warning when the definition differs or `.claude.json` is not readable. Any other
  changed entry reaches a machine only after the user runs `claude mcp remove <name> --scope user`
  and `install.ps1` again.
  When `claude` is not on `PATH` (a user with only Claude Desktop), `Write-ClaudeConfigMcpServers`
  writes the missing servers into the top-level `mcpServers` of `%USERPROFILE%\.claude.json`. It uses
  `System.Text.Json.Nodes`, so the key order and all other values stay. The shapes are the CLI
  shapes: `http` has `type` and `url`, `stdio` has `type`, `command`, `args`, and an empty `env`, and
  an `alwaysLoad` entry has the `servers.json` keys and no `env`. It never creates `.claude.json`. It
  warns and writes nothing when the file is missing, empty, or invalid, or when `mcpServers` is not an
  object. It never changes an existing server, with the same `alwaysLoad` exception as the CLI path:
  it sets `"alwaysLoad": true` in place. A different definition gives a warning that tells the user
  to delete the entry from `.claude.json`. The write copies the file to
  `%USERPROFILE%\.claude.json.bak`, writes `.claude.json.team-setup.tmp`, and reads the file again. When the text
  changed, it merges once more, and it skips with a warning when the file changes a second time. Then
  it runs `Move-FileOverTarget`. The output has LF line ends, no BOM, and the final newline of the old
  file. An IO error warns in a saved-switches run and throws in a manual run. `-WhatIf` writes
  nothing. Known and accepted: the move replaces a symbolic link at `.claude.json` with a regular
  file, a ReadOnly attribute does not stop the write, and a running Claude Code process can write
  its old copy back. The next run adds the servers again.
  `Get-Command` for `npm.cmd`, `claude`, and `git` takes the first match when `PATH` has two.
  Before it adds the servers, `Install-CodeGraph` in `install.ps1` runs
  `npm.cmd i -g @colbymchenry/codegraph@latest` in a manual run only. A saved-switches run of
  `install.ps1` (the auto-update) runs no npm and prints a warning, and then `update.ps1` installs
  CodeGraph. `-SkipMcp` skips it. It never upgrades. An npm
  failure gives a warning and the install continues. `Install-CodeGraph` in `update.ps1` does the
  install for the auto-update. It runs when `install-state.json` exists, `switches.SkipMcp` is not
  true, and `codegraph` is not on `PATH`. It tries once per 24 hours and records the time in
  `%USERPROFILE%\.claude\team-setup\codegraph-install-last-try.txt`. It deletes the file when
  `codegraph` is installed. The lock file `codegraph-install.lock` in the same folder makes a second
  session skip. When `npm.cmd` is missing, the message shows the npm command. When `npm prefix -g`
  already holds `codegraph.cmd` (not on `PATH`) and `package.json` of the package has a readable
  version, it runs no npm and shows no message. When `package.json` has no readable version, the
  install is incomplete and it installs again (once per 24 hours). Otherwise it
  runs the npm command with a timeout of 180 s (`-CodeGraphInstallTimeoutSeconds`). It skips npm when
  less than 210 s of the hook timeout is left. After a success, the message is "The update installed
  CodeGraph <version>. Restart Claude Code ..." (the version only when it matches a semver pattern).
  On a failure the message is "CodeGraph failed to install. Run: npm i -g ... Then restart Claude Code.
  See <log>." The `update.log` file holds the npm output.
  This is an unattended `npm i -g` from the public registry, with the package install scripts. Both
  npm child processes (`npm prefix -g` and the install) run in `%USERPROFILE%\.claude\team-setup`
  and get no `ANTHROPIC_*` or `CLAUDE_CODE_*` variable. This is defence in depth only. The install
  scripts run as the user and can read user files, such as `%USERPROFILE%\.claude\.credentials.json`.
- **Other script facts**:
  - `$retiredTeamStatePaths` in `install.ps1` names the state files and folders of a retired hook.
    Each name is relative to `%USERPROFILE%\.claude\team-setup`. The installer deletes them at each
    install, after the `settings.json` write and the file deletes. It makes no backup. A failed
    delete gives a warning.
  - `statusline.ps1` writes `%USERPROFILE%\.claude\cache\strategic-compact\<session_id>.context.json`
    at each redraw, with the used tokens, the window size (`totalTokens`), and `used_percentage`. It
    deletes the file when `used_percentage` is null or the used tokens are 0, such as after
    `/compact`. `suggest-compact.ps1` divides the used tokens by the window size. A snapshot that is
    too old for the used tokens still gives the window size.
  - `statusline.ps1` skips a UNC `cwd`, so it never touches a network path.
  - `update.ps1` stops on an untracked file in `claude-home` or `mcp` that git does not ignore.
  - `update.ps1` reads the output of its child processes as UTF-8. A saved-switches run of
    `install.ps1` with redirected output writes UTF-8.
  - `update.log` holds the incoming commits with their changed files (`git log --name-status
    --diff-merges=first-parent`). `--diff-merges=first-parent` needs Git 2.31 or later (not
    verified).
  - `update.ps1` waits 5 s after it kills a timed-out child process.
  - `Test-StepFitsInHookTime` in `update.ps1` guards the fetch, the merge, the install, the install
    retry, and `npm prefix -g`. A step runs only when its timeout plus `$processKillWaitSeconds` (10 s)
    fits in `$hookTimeoutSeconds` minus `$hookTimeBudgetMarginSeconds` (15 s) minus the elapsed time.
    Otherwise the step waits for the next session. The script writes an INFO line to the log and sets
    no stop message. The next session runs the install, because `HEAD` differs from `installedCommit`.
