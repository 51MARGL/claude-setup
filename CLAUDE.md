# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repository is

The team Claude Code setup. `install.ps1` copies `claude-home\` into `%USERPROFILE%\.claude` on each
team member's machine. `update.ps1` runs at each session start (a `SessionStart` hook, `startup` only), fast-forwards
the clone from `origin/master`, and runs `install.ps1 -UseSavedSwitches`.

Each merge to `master` runs on every team machine at the next session start. Changes reach `master`
only through a pull request.

When a check stops the update, `update.ps1` shows the stop message once per 24 hours for each
reason. The reasons are: not on `master`, uncommitted changes, untracked files, `git-failed` (a git
command failed or timed out), `merge-failed`, and `install-failed`. It records the last message in
`%USERPROFILE%\.claude\team-setup\update-last-stop.json`. It deletes the file only when the update
succeeds.

## Commands

There is no build. `tests\Test-Guards.ps1` tests the guard hook, the line-ending hook, three session
and subagent hooks, `notify.ps1`, `statusline.ps1`, `suggest-compact.ps1`, the settings,
`install.ps1`, `update.ps1`, and static checks of the scripts and the rule files. It has 321 cases,
takes about 3 minutes, and uses a test profile, not your own. To test the hooks of another folder, pass `-HooksRoot <folder>`. Use these checks:

```powershell
# Parse a script
$errors = $null; [System.Management.Automation.Language.Parser]::ParseFile("$PWD\install.ps1", [ref]$null, [ref]$errors); $errors

# Show what the installer would change, and change nothing
.\install.ps1 -WhatIf

# Install from this clone into your own %USERPROFILE%\.claude
.\install.ps1

# Check the size of orchestrate.md (18,500 or less)
(Get-Content -Raw claude-home\commands\orchestrate.md).Length

# Check the size of CLAUDE-MAIN.md (9,500 or less)
(Get-Content -Raw claude-home\CLAUDE-MAIN.md).Length

# Check the size of code-search.md (9,500 or less)
(Get-Content -Raw claude-home\team-rules\shared\code-search.md).Length

# Run the guard tests after a change to a guard script
pwsh -NoProfile -File tests\Test-Guards.ps1
```

`install.ps1` and `update.ps1` need PowerShell 7.2.

Your own `%USERPROFILE%\.claude` holds an installed copy. Edit the files in this repository, not
the installed copy. The next automatic update overwrites an edited installed file, with no backup.

## How the installer treats each file

- **Plain files in `claude-home\`**: copied. The installer records the installed paths in
  `%USERPROFILE%\.claude\team-setup\install-state.json`. When you delete a file
  or a whole folder from `claude-home\`, the installer deletes the installed copy too. The installer
  throws when `claude-home\` holds no file. It skips a saved path that is empty, is rooted, or
  contains `..` or `:`, and prints a warning.
- **`claude-home\settings.json`**: merged, not copied. `permissions.allow` is additive: a team `allow` entry that you delete stays on every machine. `permissions.ask` and `permissions.deny` are replaced with the team lists at each run, so an entry that the user added is removed. A top-level key reaches an existing install only when the user does not have it, and a changed or deleted value never reaches an existing install. A hook has the identity `command` + `args` + matcher group. In an existing team hook, the installer updates only `timeout`, `async`, `statusMessage`, and `if`. A retired hook goes in `$retiredTeamHooks` in `install.ps1`. `statusLine` is replaced.
  Before a change to `install.ps1`, `update.ps1`, or `claude-home\settings.json`, read `docs\installer.md`.
- **`mcp\servers.json`**: the installer adds an entry with `claude mcp add --scope user` (or `add-json` for `alwaysLoad`). It never changes an existing server, except the `alwaysLoad` upgrade. When `claude` is not on `PATH`, it writes `.claude.json` instead. `Install-CodeGraph` installs CodeGraph with npm, in a manual run of `install.ps1` and in `update.ps1`.
  Before a change to `mcp\servers.json` or `Install-CodeGraph`, read `docs\installer.md`.
- **`hooks\codegraph-init.ps1`**: a synchronous `SessionStart` hook that runs `codegraph init` in each git repo that has no index. A `worktree` mode indexes a new worktree. It has no opt-out.
  Before a change to `codegraph-init.ps1`, read `docs\codegraph-hooks.md`.
- **`hooks\tool-guard.ps1`**: a `PreToolUse` hook with 5 guards. 4 back up text rules and deny: the alias ban, the `git` agent commands, `sed -i`, and an AI attribution line in a commit message. The `delete` guard asks before a delete outside the allowed places. The `git` guard also asks, for some commands after a global option such as `-C`. The hook never allows, fails open, and has no opt-out.
  Before a change to `tool-guard.ps1`, or to a `tool-guard.ps1` handler or a `sed` deny entry in `settings.json`, read `docs\tool-guard.md`.
- **`hooks\line-endings.ps1`**: a synchronous `PostToolUse` hook (`Write`, timeout 30). It converts the line endings of the written file by `.editorconfig`, then by the git settings. It prints nothing, fails open, and has no opt-out.
  Before a change to `line-endings.ps1`, read `docs\line-endings.md`.
- **Placeholders**: the installer replaces `{{CLAUDE_HOME}}` and `{{TEAM_SETUP_REPO}}` with real
  paths. Use them in every path in `settings.json`. The exception: a permission rule path uses `~/`
  (home-relative) and not a placeholder.
- **`CLAUDE-TEAM.md`**: copied. The user's own `%USERPROFILE%\.claude\CLAUDE.md` gets only the
  import line `@~/.claude/CLAUDE-TEAM.md`. `CLAUDE-TEAM.md` imports `STE.md` with the line
  `@~/.claude/STE.md`. It holds a trigger line (not the text) for "Code style" and for "Mark what is new to
  the repository". The text lives in `team-rules\shared\code-style.md` and
  `team-rules\shared\new-to-repo.md`.
- **`hooks\subagent-rules.ps1`**: a `SubagentStart` hook (timeout 30). The matcher
  `^(?!(explore-web|git|devops|pr-reviewer|claude-code-guide|statusline-setup)$)` skips 6 agent
  types. The script checks the same 6 types again (case-insensitive). It prints
  `team-rules\shared\code-search.md` as `additionalContext`. When the file is missing or the read
  fails, it shows a `systemMessage` that the code-search rules did not load. It fails open.
- **`STE.md`**: copied. It holds the full STE rules. The main session and each agent load it through
  the import in `CLAUDE-TEAM.md`, except the `devops`, `git`, `pr-reviewer`, `Explore`, and
  `explore-web` agents, which have `omitClaudeMd: true`. Only `devops`, `git`, and `pr-reviewer` read
  `STE.md` themselves.
- **`CLAUDE-MAIN.md`**: copied. It holds the rules for the main session only. The hook
  `hooks\main-session-rules.ps1` (a `SessionStart` hook) prints it as context. A subagent gets no
  copy, because the hook exits when `agent_id` is set. The hook runs at `startup|resume|clear|compact`.
  When the file is missing or the read fails, the hook shows a message that the rules did not load.
- **`team-rules\`**: copied. It holds 40 files in 5 groups. Step 0 of `commands\orchestrate.md` reads
  only the files of the chosen workflow.
  - `workflows\`, 7 files: `design.md`, `feature.md`, `bugfix.md`, `test.md`, `refactor.md`,
    `review.md`, and `custom.md`.
  - `steps\`, 7 files: `index.md` (the index and the Markdown-only skip) and 6 step files that a
    workflow reads on demand: `branch.md`, `test.md`, `browser-check.md`, `fix-pass.md`,
    `final-suite.md`, and `docs-commit.md`.
  - `orchestrator\`, 7 rules files that the main session reads on demand: `resolve-reference.md`,
    `findings.md`, `after-compact.md`, `compact-gates.md`, `decision-round.md`, `final-report.md`,
    and `effort.md`.
    The text of these sections lives there, because `orchestrate.md` must stay under the cut of
    20,000 characters (see "Writing rules").
  - `shared\`, 7 files that more than one reader loads: `code-search.md` (the rules for a code
    search; each subagent gets it from `subagent-rules.ps1`, and the main session reads it before
    its own `codegraph_explore` call), `code-style.md` (the "Code style"
    rules; `CLAUDE-TEAM.md`, `CLAUDE-MAIN.md`, and `reviewer` read it), `new-to-repo.md` (the
    `New to the repo:` mark; the implementers, `tester`, and `planner` read it), `ui-ux.md`
    (`architect` for UI design, `frontend-developer` for a UI change, `reviewer` for the UI focus,
    and `tester` for the browser check), and `implementer-rules.md` (the Edit-only rule, the delete
    rule, the alias ban, the sibling pattern rule, the line-ending rule, the self-check, and the shared working rules;
    the 5 implementers, `tester`, and `docs-updater` read it at a start step, and the main session
    reads it before it creates, edits, or deletes a file), and `review-guards.md` (the
    3 guards and "Reviewer model"; the main session reads it before the review step, and
    `pr-reviewer` reads it at step 1), and `dialog.md` (the question dialog template; the main
    session reads it before each `AskUserQuestion` call).
  - `agents\<name>\`, 12 files that one agent reads on demand: `agents\reviewer\security.md`,
    `agents\reviewer\migration.md`, and `agents\reviewer\verify.md` (`reviewer`),
    `agents\tester\browser-check.md`, `agents\tester\dotnet.md`, `agents\tester\typescript.md`, and
    `agents\tester\powershell.md` (`tester`), `agents\planner\example.md` (`planner`),
    `agents\architect\decisions.md` (`architect`), `agents\dotnet-developer\integration.md` and
    `agents\dotnet-developer\data.md` (`dotnet-developer`; `data.md` at start step 6), and
    `agents\devops\write.md` (`devops`, on a write).

  The folder is not under `commands\`, because each file there is a slash command. The folder is not
  named `rules\`, because Claude Code loads each `.md` file in `~/.claude/rules/` into every session.

`update.ps1` names a file in its message when a new commit changes it (`$sensitivePaths`). The list
has 74 paths in 3 groups:

1. The files that run code: `install.ps1`, `update.ps1`, `claude-home/hooks/main-session-rules.ps1`,
   `claude-home/hooks/notify.ps1`, `claude-home/hooks/codegraph-init.ps1`,
   `claude-home/hooks/tool-guard.ps1`, `claude-home/hooks/line-endings.ps1`,
   `claude-home/hooks/subagent-rules.ps1`, `claude-home/statusline.ps1`, and `claude-home/skills/strategic-compact/suggest-compact.ps1`.
2. The files that set permissions, hooks, tools, or the model: `claude-home/settings.json`,
   `mcp/servers.json`, and the 15 agent files `claude-home/agents/<name>.md`.
3. The rules that the main session loads or follows: `claude-home/CLAUDE-TEAM.md`,
   `claude-home/CLAUDE-MAIN.md`, `claude-home/STE.md`,
   `claude-home/commands/orchestrate.md`, the 40
   files `claude-home/team-rules/<group>/<name>.md`, `claude-home/output-styles/audhd.md`,
   `claude-home/skills/mistakes-log/SKILL.md`, and `claude-home/skills/strategic-compact/SKILL.md`.

When you add a `.ps1` file, an agent file, or a rules file to `claude-home\`, add its path to
`$sensitivePaths`.

The `docs\` folder holds repo-only notes. The installer does not copy it. `docs-updater` updates
`docs\*.md` when a script change makes it wrong.

## Texts that must agree

Several files hold the same fact. When you change one, change the others in the same commit.

1. **Agent models and effort**: the `model:` and `effort:` lines of each agent file, the Model and
   Effort columns of the "Model policy" table in `claude-home\commands\orchestrate.md`, the table in
   `claude-home\agents\pr-reviewer.md`, and the `claude-home\agents\` row of the "Contents" table in
   `README.md`.
2. **The guards and the reviewer model**: a guard adds a `Focus:` line to the `reviewer` handoff.
   The guards and "Reviewer model" are only in `claude-home\team-rules\shared\review-guards.md`.
   `orchestrate.md` and `pr-reviewer.md` read it. Do not copy them. `steps\fix-pass.md` points to it
   for the model of a `VERIFY` run.
3. **The list of tasks that need no agent chain**: only in `claude-home\CLAUDE-MAIN.md`
   ("Orchestrate multi-step work yourself"). `orchestrate.md` points to it. Do not copy it.
4. **Rules from `MISTAKES.md`**: the PowerShell alias ban, the task-scope
   rule, and the delete rule (`git rm` for a tracked file, `Remove-Item` only for an untracked file,
   alone in its own call, as the last step, and a literal path in a delete command), and the Edit-only rule (edit a file with the Edit tool,
   never with an edit script, a PowerShell write, or a shell redirection). The alias ban, the delete
   rule, and the Edit-only rule are only in `claude-home\team-rules\shared\implementer-rules.md`
   (section "Edit and delete"). That file permits a delete of a scratchpad file at any step. The 7 agents
   (`dotnet-developer`, `frontend-developer`, `powershell-developer`, `container-developer`,
   `markdown-developer`, `tester`, `docs-updater`) read it at a start step. The main session reads it
   before it creates, edits, or deletes a file (`CLAUDE-MAIN.md`, "Never write code yourself"). Do not
   copy these rules into an agent file. The task-scope rule stays in each of the 7 agent files. The section "Shared
   working rules" in the same file holds the other rules that the implementers share (the repo wins
   over a habit, accept the facts of the Key files list, report faithfully, `Focus: security`,
   `Focus: migration`, and the `docs-updater` next step). `container-developer` keeps its own
   `Focus: security` line, because its triggers differ.
5. **The workflow chains**: the workflow files in `claude-home\team-rules\workflows\` and the "Use
   `/orchestrate`" table in `README.md`.
6. **The compact threshold and step**: the percent of the full context window for the first message,
   and the step to each further message, in `README.md` (strategic-compact row),
   `claude-home\team-rules\orchestrator\compact-gates.md` ("How to decide"),
   `claude-home\skills\strategic-compact\SKILL.md`, and the `-Default` value and
   `$reminderStepPercent` in `suggest-compact.ps1`. The hook and the `ctx` part of `statusline.ps1` both divide the used tokens
   by the full window. Only the colour in `statusline.ps1` uses `used_percentage`, which is relative
   to the auto-compact window.
7. **The design-pattern rule and the report brevity rule**: the design-pattern rule is only
   in `claude-home\team-rules\shared\implementer-rules.md` (section "Follow the sibling pattern"). The 7 agents of item 4 and the main session
   read it. `markdown-developer` has no copy of its own. Do not copy it. `architect.md`,
   `planner.md`, `dotnet-developer.md`, `reviewer.md`, `new-to-repo.md`, and the handoff rules of
   `orchestrate.md` each have one sentence that depends on it: a different pattern needs a decision,
   and then the sibling changes too.
   The "Keep the report brief" text is in the report section of every agent file.
8. **The DTO doc-comment rule**: only item 6 of `claude-home\team-rules\shared\code-style.md`.
   `dotnet-developer.md` and `frontend-developer.md` keep one line with the comment syntax.
   `reviewer.md` keeps one pointer line.
9. **The test-run scopes**: `claude-home\team-rules\steps\test.md` (the test step),
   `steps\fix-pass.md` (the fix pass), and `steps\final-suite.md` (the final suite
   run), `workflows\bugfix.md` (the `reproduce` scope) and `workflows\refactor.md` (the `baseline`
   scope) in the same `team-rules\` folder, the "Test-run scopes" section of `tester.md`, and
   `README.md`. The `refactor` baseline records the counts and the name of each failed test, and each
   test that passed at the baseline must still pass. Keep this rule the same in
   `workflows\refactor.md`, `steps\fix-pass.md` ("After each fix pass"), the `baseline` scope of
   `tester.md`, and `README.md`. The system-wide impact
   criteria are only in `steps\final-suite.md` ("The system-wide impact check"). `tester.md`
   and `README.md` point to it. Do not copy them. The full suite runs only for criterion (b) (a build
   or package file), also for the `refactor` baseline. The pipeline runs all tests on the pull
   request. The rule that skips the test step, the browser check step, and the final suite run for a
   Markdown-only diff is in `steps\index.md` and `README.md`. The `plan-test.md` rule is in
   `steps\test.md` (items 3 and 6) and `tester.md` (start step 5 and the "Tests" report
   item). The test step sends a planned test with no report entry back to `tester` once. Keep the
   entry forms (`file:line`, "covered by", "skipped:") the same.
10. **The toast text** "Waiting for agents. Nothing needed from you now.": `orchestrate.md`,
    `README.md`, `notify.ps1` (`$waitLine`), and rule 13 of `claude-home\output-styles\audhd.md`.
11. **The `CLAUDE.md` read step**: the text "The root `CLAUDE.md` of the working directory is already
    in your context" is in `architect`, `planner`, `dotnet-developer`, `frontend-developer`,
    `powershell-developer`, `container-developer`, `markdown-developer`, `tester`, and `reviewer`.
    Sentence 1 is the same in the 9 files. Sentence 2 names the scope of the agent: `architect` has
    "the change would touch", `planner` has "the plan touches", and the other 7 agents have "you work
    in".
12. **The sensitive paths**: `$sensitivePaths` in `update.ps1`, the list in "How the installer treats
    each file" in this file, and the "Security" section of `README.md`. Keep the three lists the
    same.
13. **The update hook timeout**: `$hookTimeoutSeconds` (400) in `update.ps1` and the `timeout` of the
    update hook in `claude-home\settings.json`. The time guard of `Install-CodeGraph` uses the value.
14. **The code-search rule**: only in `claude-home\team-rules\shared\code-search.md`. Do not copy
    it. `explore.md` ("How to search") keeps only its excerpt rules, its breadth stop rule, and its
    call cap. `CLAUDE-MAIN.md` ("Send code questions and searches to Explore") keeps the rules of the
    main session and a short list of the file types that CodeGraph does not index. Keep that list the
    same in both files. Item 3 of "Query CodeGraph" in `code-search.md` (name all files of a class)
    is for the main session only. It depends on the inline call for the file names of 1 class that
    `CLAUDE-MAIN.md` permits.
15. **The agents with the CodeGraph tool**: the `tools:` line of `architect`, `planner`,
    `reviewer`, `docs-updater`, `tester`, `explore`, and the 4 developer agents (`dotnet-developer`,
    `frontend-developer`, `powershell-developer`, `container-developer`) has
    `mcp__codegraph__codegraph_explore`, and so has `markdown-developer`. `git`, `devops`,
    `pr-reviewer`, and `explore-web` do not get it. The `tools:` line of `pr-reviewer` and the 10
    agents with the CodeGraph tool, except `explore`, has `Agent`. Every agent file has a `tools:`
    line. An agent with no `tools:` line gets all tools, a skill list, and a deferred-tool list.
    Its start context is much larger. The limit to the `Explore` agent is a prompt rule only.
    Claude Code ignores `Agent(Explore)` in the `tools:` line of a subagent. Keep this
    list the same in `README.md` ("MCP servers").
16. **The exempt types of the subagent rules**: the `SubagentStart` matcher in
    `claude-home\settings.json` and `$exemptAgentTypes` in `subagent-rules.ps1`. A new matcher needs
    an entry for the old one in `$retiredTeamHooks` in `install.ps1`. No hook adds a line about the
    CodeGraph index to the session context.
17. **The `Explore` rules**: `claude-home\CLAUDE-MAIN.md` ("Send code questions and searches to
    Explore") sends the code questions of the main session to `Explore`.
    `claude-home\team-rules\shared\code-search.md` ("Start Explore from a subagent") names the 2
    cases for an `Explore` start by an agent. Keep the same path sentence, breadth values, and `haiku`
    rule in both files. The `Model policy` row of
    `orchestrate.md` has the `haiku` rule too. The source list, the override sentence, and the inline
    search conditions are only in `CLAUDE-MAIN.md`. The wait rules after an `Explore` start are only
    in `code-search.md`. `CLAUDE-MAIN.md` has one sentence for the wait line (rule 13 of `audhd.md`).
    The main session waits by the rule in `orchestrate.md` ("When you end a turn only to wait for a
    background agent"). It does no search of its own that `Explore` can duplicate.
18. **The output switches**: `dotnet-developer` and `claude-home\team-rules\agents\tester\dotnet.md`
    use `-v:minimal -nologo -clp:NoSummary`. `frontend-developer` and
    `claude-home\team-rules\agents\tester\typescript.md` use `--silent`. Only `frontend-developer`
    has `tsc --pretty false`.
19. **The self-check and the reviewer checklist**: "Self-check before you report" is only in
    `claude-home\team-rules\shared\implementer-rules.md` (section "Self-check before you report"). The 7 agents of item 4 and the
    main session read it. Do not copy it. Its items match "Never report" and the conventions checks in
    `reviewer.md`. `markdown-developer` has an extra Markdown list in the same diff read.
20. **The plan sections**: the 7 top-level headings in the "Plan format" of `planner.md` and the split
    rule in "The plan-confirm stop" of `orchestrate.md`. `## Decisions` goes into no plan file: both
    files say that the main session reads it from the return of `planner`. The chunk headings under `## For the
    implementer` and the file names `plan-summary.md`, `plan-implement.md`, and
    `plan-implement-<n>.md` are the same in both files.
21. **The compact gates and `findings.md`**: "Compact gates" of `orchestrate.md` holds the gate
    letters A to D and the no-ask rule. `claude-home\team-rules\orchestrator\compact-gates.md` holds "How to decide",
    "How to ask", and "After a compact". `orchestrator\after-compact.md` lists the files to read again.
    The message condition of a gate ("since the last compact, or since the session start when no
    compact ran") is the same in `orchestrate.md`, `compact-gates.md`, and "Outside an agent chain"
    of `claude-home\skills\strategic-compact\SKILL.md`. Gate A between two
    design agents is in `orchestrate.md`, `compact-gates.md`, and `orchestrator\decision-round.md`.
    Gate D comes after the final report, and after the commit when the chain has a change to commit.
    `orchestrate.md`, `orchestrator\final-report.md`, `orchestrator\after-compact.md`, and
    `steps\docs-commit.md` keep the same order. The moments of gate C are in `orchestrate.md`.
    `orchestrator\findings.md` checks gate C at the same moments, also for a first round with only
    blocking findings, which gets no question. That no-question rule is only in `findings.md`.
    `findings.md` is in `orchestrator\findings.md` ("Before you ask about findings"). `steps\fix-pass.md`
    ("After each fix pass"), `workflows\test.md` (gate C, gate D, and gate B after the re-test of a fix pass),
    and the "What /orchestrate does" text of `README.md` use them. `orchestrator\findings.md` holds the
    non-blocking dialog and the status `acknowledged`. `steps\fix-pass.md` holds the selection
    loop. `orchestrator\final-report.md` holds the 3 cases where the report prints with an `open`
    finding. `shared\dialog.md` (the fix-pass example), `workflows\review.md`, and "Stop rules" of
    `orchestrate.md` follow them. Keep these texts the same. Keep
    the gate letters, the single no-ask rule, and the rule that a fix pass has no limit the same. The
    "What /orchestrate does" text of `README.md` describes the loop in one sentence.
22. **The implementer list**: `dotnet-developer`, `frontend-developer`, `powershell-developer`,
    `container-developer`, and `markdown-developer` are in `workflows\feature.md`, `planner.md`, `README.md`,
    and the "implementer agents" row of the "Model policy" table in `orchestrate.md`. Keep the five
    names the same.
23. **The `New to the repo:` mark**: the definition is only in "Mark what is new to the repository"
    in `claude-home\team-rules\shared\new-to-repo.md`. The **New to the repo** report item is identical in the 5
    implementer files and `tester.md`. `planner.md` (the plan `## Summary`, the `plan-implement`
    files, and the return), `orchestrate.md` (plan-confirm step 5 and the `state.md` item list), and
    `orchestrator\final-report.md` use the same mark. Do not copy the definition.
24. **The UI file types**: the 7 types `.tsx`, `.jsx`, `.css`, `.scss`, `.sass`, `.less`, and `.html`
    are in `steps\index.md` (the index), in `steps\browser-check.md`, in the UI guard of
    `claude-home\team-rules\shared\review-guards.md`, in the `Focus: ui` rule of `frontend-developer`, and in `README.md` (the
    guard list and the browser check file types). Keep the lists the same.
25. **On-demand files**: each trigger line names the exact path `~/.claude/team-rules/<folder>/<file>`. Each
    file in `claude-home\team-rules\` is in `$sensitivePaths`. The trigger is a numbered start step
    or a condition at the step that uses it. The trigger lines for the `docs\*.md` files are in
    "How the installer treats each file" in this file. The
    exception is `shared\code-search.md`: the hook `subagent-rules.ps1` prints it, so an agent file
    has no start step for it. `explore.md` reads it only when its context does not have it.
26. **The end line**: rule 13 of `claude-home\output-styles\audhd.md` holds the rule.
    `orchestrate.md` (step block `Then:`, plan-confirm stop, gate block) and `CLAUDE-MAIN.md` point
    to it. Do not copy it.
27. **The decision entry format**: the entry format (with the `Example:` line) and the ids (`D<n>`, `P<n>`) are in
    `## Decisions` of `architect.md`, `## Decisions` of `planner.md`, and
    `claude-home\team-rules\orchestrator\decision-round.md`. Keep the 3 texts the same. The `state.md`
    record and the round rules are only in `decision-round.md`. `orchestrate.md` points to it. Do not
    copy them.
28. **The dialog template**: the tool limits, the fields, the common dialog rules, and the examples
    are only in `claude-home\team-rules\shared\dialog.md`. `CLAUDE-MAIN.md`, `decision-round.md`,
    `findings.md`, `fix-pass.md`, `steps\branch.md`, and `workflows\review.md` point to it. Each keeps
    only its own rules. Do not copy them.
29. **The spec result**: the 3 results (`met`, `not met`, `not checked`) are in "Output contract —
    HUNT" of `reviewer.md` and in the output of `pr-reviewer.md`. The list of blocking findings is in
    `reviewer.md` and in `steps\fix-pass.md`. Keep each pair the same.
30. **The branch check**: the rule is only in "The branch check" of
    `claude-home\team-rules\steps\branch.md`. The git commands are only in the workflows "Branch
    check" and "Switch to the latest default branch" of `claude-home\agents\git.md`. Keep the two
    workflow names and the report items the same in both files. `CLAUDE-MAIN.md` ("Check the branch
    before new work") and Step 0 of `orchestrate.md` point to the rule. Do not copy it. `README.md`
    describes it for users. The check applies to each repository of a task, also before a search in another repository.
    The rules for a repository with no `origin` and for a detached HEAD are in `branch.md`, `git.md`,
    and `README.md`.
31. **Links and code block tags**: the rule is only in rule 15 of
    `claude-home\output-styles\audhd.md`. `orchestrate.md`, `compact-gates.md`, `final-report.md`,
    `findings.md`, `workflows\design.md`, and `skills\strategic-compact\SKILL.md` point to it.
    `workflows\review.md` prints the `pr-reviewer` report in a `text` block. The compact blocks in
    `compact-gates.md` and `strategic-compact\SKILL.md` have no language tag on purpose, so that they
    have a color. Do not copy the rule.
32. **The untracked-file sentence**: "Also run `git status --porcelain -uall`. Read each `??` file of
    the task in full." is in `reviewer.md`, `docs-updater.md`, `orchestrate.md`,
    `shared\implementer-rules.md`, `steps\final-suite.md`, and `workflows\review.md`.
    `steps\index.md` says that "the diff" of the shared steps includes these files.
    `tests\Test-Guards.ps1` checks the 6 copies.
33. **The wait rules of `pr-reviewer`**: "Wait for each agent" in `pr-reviewer.md` follows the wait
    rules of "Start Explore from a subagent" in `claude-home\team-rules\shared\code-search.md`. Why:
    the `SubagentStart` hook does not print `code-search.md` for `pr-reviewer`.

## Writing rules for this repository

- Write agent files, commands, `README.md`, and commit messages in ASD-STE100 style, as
  `claude-home\STE.md` defines it. `STE.md` holds the full rules, because most agents load it through the
  import in `CLAUDE-TEAM.md` and do not get the output style. `claude-home\output-styles\audhd.md` holds a worked example
  for each rule ("CT rule N").
- Keep CRLF line endings. `.gitattributes` sets `* text=auto eol=crlf`, so a checkout gives CRLF and
  the index holds LF. The repository has no `.editorconfig`. On Windows, `sed -i` in Git Bash
  changes CRLF to LF, so use the Edit tool. The Write tool writes LF. The
  installed hook `line-endings.ps1` then gives a new or overwritten file CRLF here, because of
  `.gitattributes`. A `.sh` file gets LF.
- An agent file starts with frontmatter: `name`, `description` (with the trigger words), `tools`,
  `model`, `effort`, and `experimental.cacheTtl`. The team default is `5m`, and all 15 agent files
  use it. Why: 15 of 3,059 measured gaps between subagent turns (0.5%) were over 5 minutes. A 1-hour
  cache write costs 2x of the input price, against 1.25x for 5 minutes. The field needs Claude Code
  v2.1.248 or later. It overrides `ENABLE_PROMPT_CACHING_1H`.
  The setting `subagentPromptCacheTtl` and the variable `CLAUDE_CODE_SUBAGENT_PROMPT_CACHE_TTL`
  override it. The team sets no settings key for it.
- An agent file with the name of a built-in agent (`Explore`) overrides that built-in agent in every
  session.
- The `git` agent never adds a `Co-Authored-By:` line or any other AI attribution line to a commit
  message. The `PreToolUse` hook `tool-guard.ps1` (log word `attr`) also denies such a commit for
  every caller, also the `git` agent.
- `MISTAKES.md` belongs to each user and is not in this repository. A rule from it goes into
  `CLAUDE-TEAM.md`, `CLAUDE-MAIN.md`, or an agent file here, through a pull request.
- Keep `claude-home\commands\orchestrate.md` at 18,500 characters or less. Why: after a compact,
  Claude Code injects the skill again and cuts it at 20,000 characters. Move a rarely used section
  to a file in `claude-home\team-rules\` and add its path to `$sensitivePaths`.
- Keep `claude-home\CLAUDE-MAIN.md` at 9,500 characters or less. Why: the `SessionStart` hook prints
  this file. Claude Code replaces hook output over 10,000 characters with a file path and a preview
  of about 2,000 characters, and the rest does not reach the model. Put long rule text in a file in
  `claude-home\team-rules\` and keep only a trigger line here.
- Keep `claude-home\team-rules\shared\code-search.md` at 9,500 characters or less. Why: the
  `SubagentStart` hook prints this file, and Claude Code cuts hook output over 10,000 characters.
