# Team Claude Code setup

## Get the setup

1. Clone `<clone URL of this repository>` to a folder of your choice. Enter your credentials when Git asks.
   Git Credential Manager saves them.
2. Open PowerShell 7.2 or later in the clone. Keep the clone on the `master` branch.

## First install

Run this in PowerShell 7.2 or later in the clone:

```powershell
.\install.ps1
```

## Switches

| Switch | Effect |
|---|---|
| `-SkipStatusLine` | Do not install the statusline. |
| `-SkipMcp` | Do not add the MCP servers and do not install CodeGraph. |
| `-SkipOutputStyle` | Do not set `outputStyle`. |
| `-SkipAutoUpdate` | Do not add the `update.ps1` `SessionStart` hook for automatic updates. The installer still adds the `main-session-rules.ps1` `SessionStart` hook. The switch does not remove a hook that exists. See "Automatic updates". |
| `-UseSavedSwitches` | Use the switches of the last manual run. `update.ps1` uses this switch. You cannot combine it with a `-Skip` switch. |
| `-WhatIf` | Show the changes. Change nothing. |

There is no switch for `CLAUDE.md`. The installer copies the team rules to
`%USERPROFILE%\.claude\CLAUDE-TEAM.md`. It makes sure that `%USERPROFILE%\.claude\CLAUDE.md` holds
the import line `@~/.claude/CLAUDE-TEAM.md`, so Claude Code loads the team rules. `CLAUDE.md` is
yours. Put your own global instructions there. The installer never overwrites it.

After the install, restart Claude Code.

## Automatic updates

Claude Code runs `update.ps1` when a session starts. The hook is not `async`. Claude Code shows the
text "Checking for team Claude setup update and CodeGraph..." while the hook runs. The first reply of Claude waits
for the hook. The wait is under 1 second when no check is due. The wait is up to about 2 to 3 minutes
when the script fetches and installs. The fetch timeout is 30 seconds, the install timeout is 120
seconds, and the hook timeout is 400 seconds.

The script does this:

1. It runs at most once every 60 minutes.
2. It runs only when the clone is on `master`, has no uncommitted changes, and has no untracked
   file in `claude-home`. It also needs a saved install state from a manual `install.ps1` run.
3. It fetches `origin/master`. When the fetch fails or times out, the update stops with the
   `git-failed` message. A failed or timed-out `git rev-list` or `git rev-parse` stops it the same
   way. `install.ps1` does not run in these cases.
4. It fast-forwards the clone when `origin/master` has new commits. When the fast-forward times
   out, the update stops with the `merge-failed` message. `install.ps1` does not run in this case.
5. It runs `install.ps1` with your saved switches when the clone has a commit that is not installed yet.
6. It writes a log to `%USERPROFILE%\.claude\team-setup\update.log`.
7. It shows the result message, for success or failure, in Claude Code. It does not give the message to Claude.

The script writes only to `update.log` and shows no message when no check is due, or when no install
state exists.

When a check stops the update, the script shows the stop message once per 24 hours for each reason.
The reasons are: the clone is not on `master`, the clone has uncommitted changes, the clone has
untracked files in `claude-home`, a git command failed or timed out, the fast-forward failed, and
`install.ps1` failed. The script records the last stop message in
`%USERPROFILE%\.claude\team-setup\update-last-stop.json`. It deletes this file only when the update
succeeds.

The automatic update installs CodeGraph when `codegraph` is not on `PATH` and `-SkipMcp` is off. It
runs `npm i -g @colbymchenry/codegraph@latest` with a timeout of 180 s. It tries once per 24 hours
and records the time in `%USERPROFILE%\.claude\team-setup\codegraph-install-last-try.txt`. It deletes
the file when CodeGraph is installed. A second session that starts at the same time skips the
install. After a successful install, the message is "The update installed CodeGraph <version>.
Restart Claude Code to use the codegraph MCP server and the repo index." When the install fails, the
message is "CodeGraph failed to install", with the npm command, the restart request, and the path of
`update.log`. When `npm` is missing, the message shows the npm command only. When `codegraph.cmd` is
in the npm prefix but `package.json` has no readable version, the install is incomplete and the
update installs again (once per 24 hours).

The script keeps the time of the last check in `%USERPROFILE%\.claude\team-setup\update-last-check.txt`.
The file holds an ISO 8601 time with an offset, for example `2026-09-30T14:05:00.0000000+02:00`.
The script reads this text. It does not use the write time of the file. A time without an offset
counts as local time.

To force an update at the next session start, use one of these:

- Edit the file to an older ISO time, for example `2026-09-01T08:00+02:00`.
- Delete the file.

The script counts the check as due, and writes a WARN to `update.log`, when the text is not an ISO
time (for example `10.02.2026`) or when the time is more than 5 minutes in the future.

The installer saves the switches of your last manual run. The next automatic update uses them. To
change them, run `install.ps1` again with the full set of switches that you want.

To stop the automatic updates, remove the `update.ps1` entry from `SessionStart` in
`%USERPROFILE%\.claude\settings.json` by hand. Then run `install.ps1` again with `-SkipAutoUpdate`,
so the installer does not add the hook again. The installer never removes a hook from your
`settings.json`.

If you move the clone to a new folder, the installed hook still points to the old path. Remove
the old `SessionStart` hook by hand, then run `install.ps1` from the new folder.

An automatic update overwrites the files that you edited in `%USERPROFILE%\.claude`. It makes no
backup. Edit the files in the clone instead.

## Security

Each push to `master` runs code on every machine that has the automatic update. The code runs at
the next session start, with the rights of the user. The update runs `install.ps1` and `update.ps1`
from the clone.

Each session start can also run `npm i -g @colbymchenry/codegraph@latest` with no prompt, when
`codegraph` is not installed. npm gets the package from the public registry and runs the package
install scripts. The script runs npm in `%USERPROFILE%\.claude\team-setup` and removes the
`ANTHROPIC_*` and `CLAUDE_CODE_*` variables from the environment of npm. This is defence in depth
only. The install scripts run as the user and can read user files, such as
`%USERPROFILE%\.claude\.credentials.json`. Run `install.ps1` with `-SkipMcp` to turn this off.

Protect `master` with these steps:

1. Set a branch policy on your Git server for `master` that requires a pull request.
2. Require one reviewer who is not the author.
3. Reset the votes on each push.
4. Allow no bypass and no force push, except for administrators.

Protect your machine with these steps:

1. Check that only your user can write to the clone folder. Other users must not have Modify rights on it.
2. Never set `http.sslVerify=false`. Install your organization's CA certificate instead.
3. Remove the `update.ps1` entry from `SessionStart` in `%USERPROFILE%\.claude\settings.json`, then run `install.ps1` with `-SkipAutoUpdate`. See "Automatic updates".

Before each merge, the update writes the list of new commits and the changed files to
`%USERPROFILE%\.claude\team-setup\update.log`. The message in Claude Code names the number of new
commits. It also names a file when a new commit changes it. The message can name these files:

1. The files that run code: `install.ps1`, `update.ps1`, `claude-home/hooks/main-session-rules.ps1`,
   `claude-home/hooks/notify.ps1`, `claude-home/hooks/codegraph-init.ps1`, `claude-home/hooks/codegraph-search-guard.ps1`,
   `claude-home/hooks/tool-guard.ps1`, `claude-home/hooks/subagent-rules.ps1`,
   `claude-home/statusline.ps1`, and `claude-home/skills/strategic-compact/suggest-compact.ps1`.
2. The files that set permissions, hooks, tools, or the model: `claude-home/settings.json`,
   `mcp/servers.json`, and the 15 agent files `claude-home/agents/<name>.md`.
3. The rules that the main session loads or follows: `claude-home/CLAUDE-TEAM.md`,
   `claude-home/CLAUDE-MAIN.md`, `claude-home/CLAUDE-SUBAGENT.md`, `claude-home/STE.md`,
   `claude-home/commands/orchestrate.md`, the 39
   files `claude-home/team-rules/<group>/<name>.md`, `claude-home/output-styles/audhd.md`,
   `claude-home/skills/mistakes-log/SKILL.md`, and `claude-home/skills/strategic-compact/SKILL.md`.

## Use `/orchestrate` for bigger tasks

For any task that needs 2 or more agents, start it with
`/orchestrate`. This is the main way to use this setup.

```text
/orchestrate feature add export to CSV on the order list
/orchestrate bugfix the retry loop in the HTTP client never stops
/orchestrate 32617
/orchestrate review https://dev.azure.com/<org>/<project>/_git/<repo>/pullrequest/1234
```

What `/orchestrate` does:

1. It picks a workflow from the first word, or from the task text when you give no workflow name.
2. It resolves a work-item number or an Azure DevOps URL through `devops` before it starts.
3. It runs a fixed chain of agents. Each agent gets a handoff from the previous one.
4. After `architect`, and again after `planner` before the plan prints, it asks you the open design
   decisions with a dialog. It records your answers in `state.md` and carries them to the next agent.
5. It stops after `planner`, prints the full plan with the `New to the repo:` lines of `planner`, and
   waits for "go" or a change. The mark lists a pattern, a library, or an API that no file of the repo
   used before. It does not stop the work.
6. It prints a step block after each step, and a findings table before a findings question. It
   keeps `state.md`, `findings.md`, `design-note.md` (the note of `architect`), and the plan files
   in the session scratchpad, in `orchestrate\`. `findings.md` holds one round for each review step or `VERIFY` run: the table, your answer, and a
   status for each finding.
7. It stops at a compact gate and prints a `/compact Keep: ...` line. Run that line yourself, then
   say "go". It prints no gate line when no gate asks. Only you can run `/compact`. There are four gates:
   - A (the design is done): between two design agents (`architect`, `Explore`, `planner`), after
     you answered all decisions, and each time the plan prints.
   - B (the code is done): between implementer chunks, and after the last implementer step, a fix
     pass, or the browser check.
   - C (the findings are written).
   - D (the task is done): always after the final report prints. When the chain has a change to
     commit, only after the commit too.

   Gates A to C ask only when the strategic-compact hook printed a message since the last compact,
   or since the session start when no compact ran, and the compact saves more than it costs. When you
   continue with no compact, a later gate still asks, and the same gate asks again when the plan
   prints again. Gate D asks after any hook message since the last compact or the session start. It
   never asks in the middle of one stage. After a compact, it rereads only the sections that the next
   steps use. At a gate with no compact, it reads the sections of that gate that it did not read since
   the last compact.
8. After each fix pass that leaves a blocking finding open, it asks you: another fix pass, or stop.
   The number of fix passes has no limit. When non-blocking findings are open, it shows a dialog
   where you select the findings to fix. A finding that you do not select gets the status
   `acknowledged`. The loop stops when you select no finding or when no new finding exists. The
   final report prints with an `open` finding only when you stop the chain, when the chain is
   blocked, or in `review` local mode.
9. It ends with one final report, built from `state.md` and `findings.md`. The report has a "New to
   the repo" section with each `New to the repo:` line of the plan and the agents.

The workflows:

| Workflow | Chain |
|---|---|
| `design` | `architect` → decision round, then it stops |
| `feature` | `architect` (only when the task touches a contract, a schema, a route, a package, more than 1 project, or a new page, a user flow, or a layout) → decision round → `planner` → decision round → plan-confirm stop → `git` branch → implementer (one per chunk) → `tester` → `tester` browser check → `reviewer` (+ guards) → fix pass → `docs-updater` → `tester` final suite run → `git` commit. Use it for schema changes and migrations too |
| `bugfix` | `Explore` → `git` branch → `tester` writes a failing test → `planner` → decision round → plan-confirm stop → implementer (one per chunk) → `tester` → `tester` browser check → `reviewer` (+ guards) → fix pass → `docs-updater` → `tester` final suite run → `git` commit. Use it for a vulnerability or a leaked secret too |
| `test` | `git` branch → `tester` → `reviewer` → fix pass by `tester` → `docs-updater` → `tester` final suite run → `git` commit. For test work with no production change |
| `refactor` | `architect` → decision round → `Explore` → `git` branch → `tester` baseline → `planner` → decision round → plan-confirm stop → implementer (one per chunk) → `tester` → `reviewer` (+ guards) → fix pass → `docs-updater` → `tester` final suite run → `git` commit |
| `review` | local diff, or a pull request through `pr-reviewer`, with the guards in both modes. Local mode also runs `docs-updater` in report-only mode. Local mode reports the findings and runs no fix pass unless you ask for one |
| `custom` | your own comma-separated agent list, for example `/orchestrate custom "Explore,dotnet-developer,reviewer" <task>`. When the list names an implementer, `/orchestrate` adds the five shared steps that the list does not name: the `git` branch step, the `tester` test step, the `docs-updater` step, the final suite run, and the `git` commit step. The decision round runs after `architect` and `planner` when the list names them |

The guards add a `Focus:` line to the `reviewer` handoff, based on the diff:

- The security guard adds `Focus: security` when the diff touches input handling,
  authorization, data access, file paths, configuration, secrets, crypto, or an outbound call.
- The migration guard adds `Focus: migration` when the diff contains a migration, a schema
  change, or SQL.
- The UI guard adds `Focus: ui` when the diff touches a `.tsx`, `.jsx`, `.css`, `.scss`, `.sass`, `.less`, or `.html` file.

The implementer is `dotnet-developer`, `frontend-developer`, `powershell-developer`,
`container-developer`, or `markdown-developer`, chosen by the files that the plan touches. The implementers do not write or
run tests. `tester` does all test work, and edits test files only.

The test step and the fix pass re-test run only the relevant tests. The final suite run uses the
full suite only when the diff changes a build or package file (criterion (b) of "The system-wide
impact check" in `steps/final-suite.md`). Then it runs the full suite of each test project
that the diff touches. It also runs the full suite of each test project that tests a project that
the diff touches. In `refactor`, it also runs the full suite when step 3 recorded a full-suite
baseline. The other criteria get the relevant tests. The pipeline runs all tests on the pull request.

Otherwise the final suite run runs the relevant tests again when code changed after the last test
step, or it skips. It runs after the docs step and before the commit step.

When the diff changes only Markdown files, `/orchestrate` skips the test step, the browser check
step, and the final suite run. It runs them when a test reads a changed Markdown file.

Two more `tester` scopes exist. The reproduce scope in `bugfix` runs only the new test, and that
test must fail. The baseline scope in `refactor` runs the covering tests, edits no file, and
records the counts. It records full-suite counts only when criterion (b) of the impact check fires
on the planned change.

The browser check step runs in `feature` and `bugfix` only. It runs when all three conditions are
true:

- The diff touches a UI file outside the test folders.
- The repository runs as a standalone app: its `package.json` has a `dev` or `start` script.
- The acceptance criteria, or the reproduction steps in `bugfix`, name something visible on the
  page.

A UI file has one of these file types:

- `.tsx`
- `.jsx`
- `.css`
- `.scss`
- `.sass`
- `.less`
- `.html`

In the browser check step, `tester` drives a browser through the `playwright` MCP server. `tester`
also runs the checks in `shared/ui-ux.md` and reports a `UI checks` list. `tester` edits no file.

Before a new task changes a file in a repository with an `origin`, Claude does a branch check. The
`git` agent does the git work of the check. On the default branch, it fetches and fast-forwards. On
another branch, Claude asks you to continue there or to create a new branch from the latest default branch. The check applies to each
repository of the task. Before Claude searches another repository that is behind its default branch,
also for a question or a review, it asks you to switch or to search the branch as it is.

The `git` branch step creates a work branch only when you are on the default branch. The `git`
commit step commits only when you asked for a commit. Otherwise it writes the commit message and
the pull-request title into the final report, and commits nothing.

Some tasks need no chain. Ask Claude directly. The list is in the section "Orchestrate multi-step
work yourself" of `claude-home\CLAUDE-MAIN.md`. Claude sends a git command that changes the repository to the `git` agent. See
the next section.

The full rules are in `claude-home\commands\orchestrate.md` and in the workflow files in
`claude-home\team-rules\workflows\`.

## Git work

The `git` agent does local git work with fixed name rules that fit any repository. The rules are
in `claude-home\agents\git.md`.
The agent works in the repository that your request names, or in the current folder.
It starts a branch, stages and commits, updates a branch from the default branch, pushes, and
manages worktrees. It also does the git work of the branch check, and it switches a repository to the
latest default branch. It never stashes. When you have uncommitted changes on the default branch, it
moves them to a new branch with `git switch -c`. It reads the default branch (for example `master` or `main`) from
`origin/HEAD`.

| Thing | Format |
|---|---|
| Branch for a work item | `item/<id>-<slug>` |
| Branch with no work item | `user/<login>/<slug>` |
| Commit message | `#<id> - <description>` |
| Pull-request title | `<id> - <description>` |

Example requests:

```text
start work on 1234
commit this for 1234
```

The agent writes the description in the language of the repository history. It checks the last 15
commit subjects. When you give only a work-item number, the agent asks you for the title.

The agent never adds a `Co-Authored-By:` line, a "Generated with" line, or another AI attribution
line to a commit message. A hook denies a commit with such a line from every caller, also when your
`attribution` setting allows the line.

The agent never creates the pull request on the server. It returns the title, the source branch, and
the target branch, and you create the pull request. The agent never force-pushes. When a force push
is needed, it tells you to run the command yourself with `!`.

## Mistakes log

Claude logs its own mistakes in `%USERPROFILE%\.claude\MISTAKES.md`. Each entry holds what
happened, the root cause, the consequence, and the rule that prevents a repeat. The newest entry
is first. The triggers are in the "Mistakes log" section of `claude-home\CLAUDE-MAIN.md`. The
entry format and the rule for a repeat are in the `mistakes-log` skill.

The file is yours:

- The installer does not ship `MISTAKES.md`, and does not overwrite or delete it.
- Claude creates the file at the first mistake.
- Each team member has their own file.

When the same root cause appears 3 times, Claude asks you whether to make it a rule. A team rule
goes into `claude-home\CLAUDE-TEAM.md`, `claude-home\CLAUDE-MAIN.md`, or an agent file in this repository, through a pull request. The
team reviews it there, and each member gets it on the next automatic update.

## What the installer does

1. It copies `claude-home\` into `%USERPROFILE%\.claude`.
2. It merges `settings.json` with your current file. Your own keys, such as `model`, stay. Your own
   hooks and permission rules stay, and the team entries are added once.
3. It merges the `env` block key by key. It adds only the keys that you do not have, and it keeps
   the values that you set.
4. It writes your own profile path into the statusline path and into the hook paths that use
   `{{CLAUDE_HOME}}`. It writes the clone path into the `update.ps1` hook path.
5. It sets `outputStyle` to `AuDHD` in `settings.json` when the value there is missing or `default`.
   It keeps any other style that you set there. This is the user-level default. A style that you
   choose in `/config` for a project stays in that project's `.claude\settings.local.json` and
   takes precedence.
6. It copies the `timeout`, `async`, `statusMessage`, and `if` values from the team hook to the team
   hooks that you already have. It removes `async` or `if` from an existing hook when the team hook
   has none. Other keys that you added to a hook stay. An existing install gets the new hook values on
   the next installer run. It removes a retired team hook, listed in `$retiredTeamHooks` in
   `install.ps1`.
7. It adds the MCP servers in `mcp\servers.json` with `claude mcp add --scope user`. An entry has
   the type `stdio` or `http`. The installer finds your existing servers in the `mcpServers` keys of
   `%USERPROFILE%\.claude.json`. When it cannot read that file, it runs `claude mcp get`. It adds an
   entry that has `alwaysLoad` with `claude mcp add-json --scope user`. It never changes or removes
   another server that exists. A changed entry in `servers.json` therefore does not reach a machine
   that has the server. To get the new entry, run `claude mcp remove <name> --scope user`, then run
   `install.ps1` again. One exception exists: an existing server that has no `alwaysLoad` is replaced
   (removed, then added with `add-json`) when the entry in `servers.json` has `alwaysLoad`, and when
   `type`, `command`, and `args` are the same, `env` is absent or empty, and the server has no other
   key. When the add fails, the installer adds the old entry again. It then warns in an automatic
   run and stops with an error in a manual run. When the definition differs, or the installer cannot
   read `.claude.json`, it skips the server and prints a warning. When `npx` is missing for
   a `stdio` server, the installer prints a Node.js 18 warning and still adds the server.
   Before it adds the servers, a manual run installs CodeGraph with
   `npm i -g @colbymchenry/codegraph@latest`. The `install.ps1` run of the automatic update only
   prints a warning, and then `update.ps1` does the install. The installer skips CodeGraph when it is
   already installed, and it never upgrades it. When npm fails, the installer prints a warning and
   continues. `-SkipMcp` skips this step.
   When `claude` is not on `PATH` (you have only Claude Desktop), the installer writes the missing
   servers into the `mcpServers` key of `%USERPROFILE%\.claude.json` itself. It never creates the
   file. Start Claude Code or Claude Desktop once first, so that the file exists. When the file is
   missing, empty, or invalid, the installer prints a warning and writes nothing. It never changes
   an existing server. To replace one, delete its entry from `.claude.json`, then run `install.ps1`
   again. Before it writes, the installer copies the file to `%USERPROFILE%\.claude.json.bak`.
   `-WhatIf` writes nothing. When the write fails, an automatic run prints a warning and a manual
   run stops with an error. Restart Claude Code or Claude Desktop after the add.
8. It records the path of each file that it installs in
   `%USERPROFILE%\.claude\team-setup\install-state.json`. It overwrites an installed file that
   differs from the team copy. It makes no backup. It deletes a file that an earlier install added
   and the repository no longer ships. This includes the files of a top-level folder that the
   repository removed. It never deletes a file that it did not install. It stops with an error when
   `claude-home\` holds no file, because the clone is then broken. It skips a saved path that is
   empty, is absolute, or contains `..` or `:`, and prints a warning.
9. It makes sure that `%USERPROFILE%\.claude\CLAUDE.md` holds the line `@~/.claude/CLAUDE-TEAM.md`.
   It does this at each install and each automatic update. It handles these cases:
   - No file: it creates the file with only the import line.
   - A file without the line: it adds the line at the top. The BOM and the line endings stay.
   - A UTF-32 file: it changes nothing and warns you. Add the line by hand.
   - A symlink: it writes to the target of the link.

## Contents

| Path | What it is |
|---|---|
| `install.ps1` | The installer. It copies `claude-home\` to `%USERPROFILE%\.claude` and merges `settings.json`. See "First install". |
| `update.ps1` | The automatic update. Claude Code runs it at session start. See "Automatic updates". |
| `claude-home\CLAUDE-TEAM.md` | Team global instructions. The installer copies them to `%USERPROFILE%\.claude\CLAUDE-TEAM.md`. They include a pointer to the AuDHD output style, the import of `STE.md`, the work item effort rule, and the code style rules. Read them before you install them. |
| `claude-home\STE.md` | The writing rules (ASD-STE100). `CLAUDE-TEAM.md` imports this file, so the main session and each agent load it. The `devops`, `git`, and `pr-reviewer` agents read this file themselves, because their files set `omitClaudeMd: true`. |
| `claude-home\CLAUDE-MAIN.md` | The agent rules and the mistake-log rules for the main session only. The hook `main-session-rules.ps1` prints this file at session start. A subagent does not get it. It tells the main session to send code questions and searches to `Explore`, and web research to `explore-web`. |
| `claude-home\CLAUDE-SUBAGENT.md` | The rules for subagents. It holds the section "Send code questions and searches to Explore". The hook `subagent-rules.ps1` prints this file at the start of a subagent. |
| `claude-home\settings.json` | Permission allow, deny, and ask lists, the hooks, the statusline, the model, the effort level, the auto-compact window (`autoCompactWindow`, 1,000,000 tokens), and the setting that disables the claude.ai connectors. `CLAUDE_CODE_FORK_SUBAGENT` `0` stops the `agent_summary` calls. Every 30 s, Claude Code sends the full transcript of each background agent to the model. The call only gets a label for the agents panel. The setting also disables fork subagents, which the team does not use. The status line of a background agent in the agents panel stops updating. |
| `claude-home\agents\` | 15 agents: architect, planner, dotnet-developer, frontend-developer, powershell-developer, container-developer, markdown-developer, tester, reviewer, docs-updater, devops, pr-reviewer, git, Explore, explore-web. `architect` and `planner` always run on opus. `pr-reviewer` runs on sonnet. `reviewer` runs on sonnet, and `/orchestrate` raises it to opus by the "Reviewer model" rules in `team-rules\shared\review-guards.md`. A `VERIFY` run stays on sonnet, except for a security or a migration finding. The implementers, `tester`, and `docs-updater` run on sonnet. `devops` and `git` run on haiku. Each agent file sets `effort: medium`, except `git` and `devops` (`low`). `/orchestrate` passes `effort: low` for a small change. `Explore` runs on haiku too. It overrides the built-in `Explore` agent, so haiku is the default model of that agent. The caller passes `sonnet` to `Explore` for a flow over more than one project or more than about 5 steps. `explore-web` runs on haiku. It has only the tools `WebSearch` and `WebFetch`, and it answers web research questions. A caller can still pass another `model` value in the `Agent` call, and that value wins. `/orchestrate` raises `tester` to opus for concurrency tests, for published contracts, or when `tester` asks for it. `/orchestrate` sets the model of each agent that it calls. When you call any other agent yourself, name the model in your request. Each agent file sets `experimental.cacheTtl: 5m`. The field needs Claude Code v2.1.248 or later. `CLAUDE.md` gives the reason. |
| `claude-home\commands\orchestrate.md` | The `/orchestrate` command. See the section above. |
| `claude-home\team-rules\` | The rules files of `/orchestrate` and of the agents, in 5 groups. `workflows\` holds one file for each workflow. `steps\` holds `index.md` (the index of the steps that several workflows share) and the 6 step files that a workflow reads on demand. `/orchestrate` reads only the files of the chosen workflow. `orchestrator\` holds 7 rules files that `/orchestrate` reads on demand (`resolve-reference.md`, `findings.md`, `after-compact.md`, `compact-gates.md`, `decision-round.md`, `final-report.md`, and `effort.md`). `shared\` holds `code-style.md` (the "Code style" rules), `new-to-repo.md` (the `New to the repo:` mark), `ui-ux.md`, which `architect` (UI design), `frontend-developer` (UI change), `reviewer` (UI focus), and `tester` (browser check) read on demand, and `implementer-rules.md`, which the 5 implementers, `tester`, and `docs-updater` read at a start step and the main session reads before it creates, edits, or deletes a file, and `review-guards.md` (the 3 guards and "Reviewer model"), which the main session reads before the review step and `pr-reviewer` reads at step 1, and `dialog.md` (the question dialog template), which the main session reads before each `AskUserQuestion` call. `agents\<name>\` holds 12 files that `reviewer`, `tester`, `planner`, `architect`, `dotnet-developer` (`integration.md` and `data.md`), and `devops` (`write.md`) read on demand. The folder is not under `commands\`, so it adds no slash command. |
| `claude-home\output-styles\audhd.md` | The AuDHD output style. The installer selects it for you when `settings.json` has no other style. You can also select it with `/config` → Output style. |
| `claude-home\skills\strategic-compact\` | The skill and the `UserPromptSubmit` and `PostToolUse` hooks that suggest `/compact` at 15% of the full context window, then at each further 5%. The hooks read the used tokens, the window size, and the percent from the file that `statusline.ps1` writes, and divide the used tokens by the window size. When that file is missing or older than 10 minutes, they read the transcript. Set `COMPACT_CONTEXT_PERCENT` (default `15`) and `COMPACT_CONTEXT_WINDOW` (default `1000000` tokens, used only when the hooks read the transcript and no old status line file gives the window size, so set `200000` for a model without the 1M window) to change the values. When the context falls below 15%, for example after `/compact`, the hooks start again. When the level falls by 20 or more and stays at 15% or above, the hooks save the new level and print nothing. The next message comes at the next level. The state is in `~/.claude/cache/strategic-compact/`. Each session has `<session_id>.json` (the last reported level, written by the hook) and `<session_id>.context.json` (the used tokens, the window size, and the percent, written by `statusline.ps1`). The hook deletes files older than 7 days. The skill is adapted from `WorldFlowAI/everything-claude-code`. The upstream script counts edits and keys its counter by the shell process id. This version reads the status line file, falls back to the transcript, keys its state by `session_id`, and runs in PowerShell. |
| `claude-home\skills\mistakes-log\` | The skill that holds the entry format, the repeat rule, and the graduation steps for `MISTAKES.md`. |
| `claude-home\hooks\main-session-rules.ps1` | The `SessionStart` hook that prints `CLAUDE-MAIN.md` as context in the main session. It runs at start, resume, clear, and compact. It prints nothing in a subagent. When the file is missing or the read fails, it shows a message that the rules did not load. It also adds the CodeGraph context line when `<repo>\.codegraph\codegraph.db` exists (the repo is the first folder with `.git`, from the working directory up) and `codegraph.cmd` is on `PATH`. |
| `claude-home\hooks\subagent-rules.ps1` | The `SubagentStart` hook (timeout 30 s) that prints `CLAUDE-SUBAGENT.md` as context in a subagent. It skips the agents `Explore`, `explore-web`, `git`, `devops`, `pr-reviewer`, `claude-code-guide`, and `statusline-setup`. When the file is missing or the read fails, it shows a message that the subagent rules did not load. It fails open. |
| `claude-home\hooks\notify.ps1` | The hook that shows a Windows toast when Claude needs you. See the next section. |
| `claude-home\hooks\codegraph-init.ps1` | The synchronous `SessionStart` hook (`startup`, timeout 660 s). Claude Code shows the text "Initializing CodeGraph..." while it runs. It runs `codegraph init --yes` in the git repo of the session when the repo has no CodeGraph index. The first start in such a repo waits for the init. It does nothing in a subagent, when `codegraph` or git is missing, outside a git repo, in your home folder, in a drive root, or in a repo that tracks `.codegraph` (any letter case). It adds `.codegraph/` to `.git/info/exclude` of the repo (the common git folder, so all worktrees), so `git status` stays clean. It stops its own process after 570 s. After a success it prints "CodeGraph indexed <repo> in <N> s." and adds the CodeGraph context line to the session context. After a failure or a timeout it prints "CodeGraph init failed in <repo>. The hook tries again after 24 h. See <log>." and writes `%USERPROFILE%\.claude\team-setup\codegraph-init-<hash>.failed`, and it skips that repo for 24 hours. A success deletes the file. A pending marker `%USERPROFILE%\.claude\team-setup\codegraph-init-<hash>.pending` makes a run that was killed during init run init again. Every other path prints nothing. The `codegraph` MCP server looks for the index again at each tool call, so the index works in the same session. The log is `%USERPROFILE%\.claude\team-setup\codegraph-init.log` (1 MB rotation). The hook has no opt-out. In the mode `worktree`, three async `PostToolUse` hooks (timeout 660 s) index a new worktree. The matchers are `EnterWorktree`, `Bash` with the condition `Bash(*worktree add*)`, and `PowerShell` with the condition `PowerShell(*worktree add*)`. The hook finds new worktrees with `git worktree list --porcelain`. It indexes a worktree only when the main repo has an index, the worktree has no index, and the `.git` file of the worktree is under 10 minutes old. The run has a budget of 600 s. It skips UNC paths, and it deletes `.failed` and `.pending` markers older than 30 days. |
| `claude-home\hooks\codegraph-search-guard.ps1` | The hook that blocks a code search until a `codegraph_explore` call runs or 1 search is denied. The main session and each agent send code questions and searches to `Explore`, and the hook is the fallback for a search that runs inline. Mode `pre` is a synchronous `PreToolUse` hook (timeout 30 s) with 3 matcher groups: `Grep|Glob`, `Bash`, and `PowerShell`. Each `Bash` and `PowerShell` handler has an `if` rule for one search form, so `pwsh` starts only for a matched search form. The deny log line names the rule. It denies a search with `grep`, `egrep`, `fgrep`, `rg`, `findstr`, `Select-String`, `sls`, `git grep`, or `xargs grep`, `sed` with a regex address, and the Grep tool, when the filter is absent or names `.cs`, `.ts`, `.tsx`, `.js`, or `.jsx`. It also denies a file-name search with the Glob tool, `find`, or a recursive `Get-ChildItem`, `gci`, `dir`, or `ls` listing, when the name pattern has no extension or names a code extension. A name that is a known extensionless file, such as `Dockerfile`, a name with a dotted prefix such as `MyApp.Services*`, and a directory search are allowed. A Glob tool call is allowed when the file-name part of the pattern starts with a literal name before any wildcard, such as `**/OrderService*.cs`, so the model can get the file names of one class. The deny reason tells the agent not to repeat the blocked search with another tool. It denies only when the resolved search path is inside a folder that has `.codegraph\codegraph.db`, and `codegraph.cmd` is on `PATH`. The hook walks up from each path to the nearest index. A folder counts as an index only when `codegraph status --json <root>` reports `fileCount` above 0, so a repo whose files CodeGraph does not index (such as `.ps1`, `.md`, and `.json` files) gets no guard. The status call has a timeout of 6 s. A failure, a timeout, or bad JSON counts as no index. The hook skips the call when the root path has a space or one of `& | < > ^ % ! ( ) , ; =` or `"`, because `codegraph.cmd` runs through `cmd.exe`, so such a repo gets no guard. The hook run has a budget of 8.5 s, so only the first index in one run gets checked. It follows `cd`, `Set-Location`, `sl`, `pushd`, `popd`, Git Bash `/d/...` paths, and `git -C <path>`. It skips the agents `git`, `devops`, `pr-reviewer`, `claude-code-guide`, and `statusline-setup`. A search path outside every index is allowed, and a UNC path never reaches the disk. `git ls-files <pathspec>` is a file-name search when the last path part has a wildcard or a dot. Mode `post` is a `PostToolUse` hook (matcher `mcp__codegraph__codegraph_explore`) that opens the gate. The gate of a session and agent opens after one `codegraph_explore` call or after 1 deny. After 1 deny with no `codegraph_explore` call, all searches run. Only the `codegraph_explore` call turns on the symbol rule. After that call, the hook denies at most 1 search for a symbol name (a camelCase, PascalCase, or `snake_case` identifier) for each session and agent. It denies no name that was in the `query` of an earlier call. After that 1 deny, all symbol searches run, also after more `codegraph_explore` calls. A plain-text search runs. The hook checks the config-key rule and the gate state before the `codegraph.cmd` and index checks, so the status call runs only when the hook is about to deny. In a subagent, a closed gate can still deny the first inline code search once (Grep, Glob, or a shell search), because the rule tells a subagent not to call `codegraph_explore` only to open the gate. The state is in `%USERPROFILE%\.claude\team-setup\codegraph-search-guard\` (files older than 7 days are deleted). The log is `%USERPROFILE%\.claude\team-setup\codegraph-search-guard.log` (1 MB rotation). It fails open: an error or a timeout lets the call run. The hook does not model the `(cd x; ...)` subshell scope or backtick substitution, and it does not filter a mapped network drive. It checks only the first 20 search paths of a call. `--git-dir` and `--work-tree` do not change the search folder, and `--attr-source <tree-ish>` is skipped without its value, so the value hides the subcommand and the search is not matched. Each Grep and Glob call, and each Bash or PowerShell call that matches a search form, starts `pwsh` once, about 1 second. A command that matches no search form starts no `pwsh`. A search that reaches an index costs about 2 seconds more, because the status call starts node. The hook has no opt-out. |
| `claude-home\hooks\tool-guard.ps1` | The `PreToolUse` hook with 4 guards that back up text rules. It denies a function with the name of a built-in PowerShell alias, a `git commit`, `git reset`, `git restore`, a discarding `git checkout`, `git rm --cached` or `-f`, a branch rename, and `git worktree add -b` from any caller except the `git` agent, `sed -i` and `sed --in-place`, and a `git commit` with an AI attribution line (from every caller). The git guard also reads a git command after a wrapper such as `xargs`, and in `bash -c` and `sh -c`. It fails open, and it has no opt-out. It starts `pwsh` once for each matching call (about 1 s). The log is `%USERPROFILE%\.claude\team-setup\tool-guard.log`. The limits are in `docs\tool-guard.md`. |
| `claude-home\statusline.ps1` | The statusline script. It shows the context as `ctx N%` (the percent of the full context window), the use of the 5-hour and 7-day limits as `5h ~N%` and `7d ~N%`, and, at the end of the line, the session tokens as `session <N> tok`. Next to the 5-hour percent, it shows the time until the 5-hour window resets, such as `5h ~37% 2h10m`, or `45m` below 1 hour. It shows no time when Claude Code sends no reset time, or when the reset time is past. The colour of the `ctx` part follows the percent of the auto-compact window. The session tokens are of the main session only, and most of them are cache reads. It also writes the context size of the session for the strategic-compact hooks. |
| `docs\` | Repo-only notes for the installer, the CodeGraph hooks, and the tool guard. The installer does not copy this folder. The repo `CLAUDE.md` points to each file. |
| `mcp\servers.json` | User-scope MCP servers: `microsoft-learn` (http), `playwright` (stdio, `cmd /c npx -y @playwright/mcp@latest --headless --isolated --browser msedge --output-dir %TEMP%\playwright-mcp`), `context7` (http, no key), and `codegraph` (stdio, `cmd /c codegraph serve --mcp`, `alwaysLoad`). See "MCP servers". |

## MCP servers

The installer adds four MCP servers at user scope. See step 7 of "What the installer does".

The team settings disable the claude.ai connectors with `"disableClaudeAiConnectors": true`. To
enable the connectors again, set `"disableClaudeAiConnectors": false` in your own `settings.json`.

| Server | Type | Use |
|---|---|---|
| `microsoft-learn` | http | Microsoft and Azure documentation. |
| `playwright` | stdio | The browser check step of `tester`. It runs Microsoft Edge headless and isolated. |
| `context7` | http | Library documentation. It needs no key. |
| `codegraph` | stdio | The code index of the repo. The main session and each agent send code questions and searches to the `Explore` agent, which uses the tool `codegraph_explore`. The section "Send code questions and searches to Explore" (in `CLAUDE-MAIN.md` for the main session, in `CLAUDE-SUBAGENT.md` for subagents) allows an inline call only in a narrow case. An inline search runs only in a known file or in a folder below the repo root, in 1 to 3 tool calls. An empty result goes to `Explore`. The "Code search" rule in `CLAUDE-TEAM.md` tells the reader how to call the tool then. The entry has `alwaysLoad`, so Claude Code does not defer the tool. When a session still defers it, the rule tells the reader to load it with ToolSearch `select:mcp__codegraph__codegraph_explore`. The rule also asks the reader, before each Grep on a code file, whether the target is a symbol name. The reader uses Grep and Glob in these cases: the search text is not a symbol name, the repo has no index, or the tool is missing. The reader also uses them when the file type is not indexed, such as PowerShell, Markdown, JSON, and config files. The agents `architect`, `planner`, `reviewer`, `docs-updater`, `tester`, and `Explore` list the tool. The 4 developer agents (`dotnet-developer`, `frontend-developer`, `powershell-developer`, `container-developer`) list it too. `git`, `devops`, `pr-reviewer`, `markdown-developer`, and `explore-web` do not get it. `pr-reviewer`, `markdown-developer`, and the 9 agents that list the tool, except `Explore`, have the `Agent` tool. Every agent file has a `tools:` line. An agent with no `tools:` line gets all tools, a skill list, and a deferred-tool list. The limit to the `Explore` agent is a prompt rule only. The team settings allow this tool with no prompt (a permanent grant) and set `CODEGRAPH_TELEMETRY` to `0`. |

CodeGraph needs the npm package `@colbymchenry/codegraph` (MIT) and about 265 MB of disk space. To
upgrade it, close all Claude Code sessions, because a running server holds the binary. Then run
`npm i -g @colbymchenry/codegraph@latest`. With nvm4w, a global package belongs to the active
Node.js version.

The hook does not use or delete a committed index. The `codegraph` MCP server still reads a committed
`.codegraph/codegraph.db`.

The team settings deny 4 `playwright` tools: `browser_evaluate`, `browser_run_code_unsafe`,
`browser_file_upload`, and `browser_install`.

The team settings allow `browser_type` with no prompt, so the browser check of `tester` can type into a field.

To use a personal Context7 API key, add the server again yourself with
`--header "Authorization: Bearer <key>"`. Never commit a key to this repository.

## Notifications

`notify.ps1` shows a Windows toast when Claude needs your input:

| Event | Toast title |
|---|---|
| A turn ends, `background_tasks` is empty, and the last message has no wait line (`Stop`) | "Claude: done" |
| A permission prompt appears (`Notification`) | "Claude: permission needed" |
| Claude asks for input in a dialog (`Notification`, `elicitation_dialog` or `elicitation_url_dialog`) | "Claude: input needed" |
| Claude asks a question with options (`PreToolUse`, `AskUserQuestion`) | "Claude: decision needed" |

The script shows no toast for other notifications, such as the idle prompt. It shows no toast for
subagents. The `Notification` hook has the matcher `permission_prompt|elicitation_dialog|elicitation_url_dialog`.

The `/orchestrate` command ends a turn with the line `Waiting for agents. Nothing needed from you
now.` when it waits for agents. That line suppresses the `Stop` toast.

Each toast body starts with the project folder name, for example `[my-repo]`, so you can tell the
sessions apart.

Limits:

1. The toast shows "Windows PowerShell" as the sender. The script uses Windows PowerShell 5.1 for
   the toast, because pwsh 7 cannot load the Windows toast API.
2. Focus Assist or Do Not Disturb hides the pop-up. The toast still goes to the notification center.
3. The script shows at most 1 toast every 5 seconds per session.
4. The hooks run in the background (`async`), so they do not slow Claude.
5. The `Stop` and `AskUserQuestion` toasts appear about 2 seconds after the event.
6. The permission and elicitation toasts appear about 5 to 7 seconds after the event. The script
   skips the toast when the session writes its transcript in that window. Claude then no longer
   waits for you.
7. A permission toast can still appear after you approve. This happens when the approved tool runs
   for more than 5 seconds with no transcript write.
8. The script shows no "Claude: done" toast while any background task runs. `background_tasks`
   lists background shell commands and background agents. A long-running background shell command,
   such as a dev server or a file watcher, blocks the toast until it stops. A background agent or
   build that ends is no problem. Claude then continues the session, and the next turn end shows
   the toast.

To stop the toasts, delete the three `notify.ps1` entries from `%USERPROFILE%\.claude\settings.json`.
You can also disable them in `/hooks`.

## Requirements

- Windows 10 or 11.
- PowerShell 7.2 or later (`pwsh`) on `PATH`. `install.ps1` and `update.ps1` need it. The hooks and the statusline run through `pwsh`.
- Windows PowerShell 5.1 (`powershell.exe`). Windows includes it. The toast needs it.
- Claude Code CLI (`claude`) on `PATH` for the MCP step. Without it, the installer writes `.claude.json` itself.
- Node.js 18 or later (`npx` and `npm` on `PATH`), for the `playwright` MCP server and the `codegraph` package.
- Microsoft Edge, for the `playwright` MCP server.
- Network access to your Azure DevOps server, for the `devops` and `pr-reviewer` agents.
- Authentication for the `devops` agent. In the session, give a personal access token (PAT), the name of an environment variable that holds a PAT, or Windows integrated authentication. A PAT that you paste in the chat stays in the session transcripts under `%USERPROFILE%\.claude\projects`.
