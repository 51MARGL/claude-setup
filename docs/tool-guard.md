# The tool guard: tool-guard.ps1

`hooks\tool-guard.ps1` is a synchronous `PreToolUse` hook (timeout 30) with 5 guards. Each guard is a
deterministic check. 4 guards back up a text rule and deny. The `delete` guard asks the user. The
`git` guard also asks, for some commands after a global option such as `-C`. The
script answers "deny" or "ask", or prints nothing. It never returns "allow", and it never changes the
command. The reason text tells the agent what to do instead. The script has no opt-out.

One handler with no `if` and no tag serves `Bash` and `PowerShell` (matcher `Bash|PowerShell`). It
runs all 5 guards in one process. Why: Claude Code ignores `if` when it cannot split a Bash command,
and then starts each handler. The `Write|Edit` matcher group has 4 handlers. Each one has an `if`
rule, such as `Write(**/*.ps1)` or `Edit(**/*.psm1)`, and a tag as the last argument. The script
gets the tag in the param `$Rule`. The tag is only for the log.

A cheap text test on the input runs first for each guard. A call that no test matches exits before
the JSON parse. The `git`, sed, attribution, and `delete` guards check only a `Bash` or `PowerShell`
command. The first deny ends the run, so a call gets one deny. The script writes an ask after all
guards ran, so a deny of a guard wins. When the `delete` guard and the `git` guard both ask, the call
gets the ask of the `delete` guard.

## Guards and log words

| Guard | Word after `rule` in the log line | Tools |
|---|---|---|
| alias | `alias` | `Bash`, `PowerShell` |
| alias | `alias-file-ps1`, `alias-file-psm1`, `alias-edit-ps1`, `alias-edit-psm1` (the tag) | `Write`, `Edit` (matcher `Write\|Edit`) |
| git | `git` | `Bash`, `PowerShell` |
| sed | `sed` | `Bash`, `PowerShell` |
| commit attribution | `attr` | `Bash`, `PowerShell` |
| delete | `delete` | `Bash`, `PowerShell` |

## What each guard does

- **The split into commands** (the `git`, sed, and attribution guards):
  - `PowerShell` tool: the script parses the command, and each command node of the syntax tree gives
    its own segments. So a command in a script block, in parentheses, or in `"$(...)"` is found. When
    the parser reports an error, the script splits the whole text with its own tokenizer.
  - `Bash` tool: the script splits the text with its own tokenizer. An escaped space and `\\` stay in
    the word.
- **The second reading** (the `git` and attribution guards). The tokenizer splits a command at an
  unquoted `$(`. So `Get-UnsubstitutedSegments` reads the command again, with each unquoted `$(...)`
  replaced by one word. Then a `git -C $(pwd)` command keeps its subcommand. The guard judges the
  first reading before the second one, so the time of the second reading cannot lose a deny of the
  first. The other guards do not use the second reading.
- **Before the tokenizer reads a text** (also for the alias and `delete` guards on a `Bash` call),
  `Remove-NonCommandText` removes the text that is not a command:
  - A comment. In PowerShell, `#` also starts a comment directly after `{`, `}`, or `)`. An escaped
    space before `#` starts none.
  - A heredoc body (Bash). It keeps the body when `bash`, `sh`, `pwsh`, or `powershell` is a word on
    the opener line. The end word can hold a hyphen or a dot.
  - A here-string body and a block comment (PowerShell).

  It also joins continued lines (`\` in Bash, the backtick in PowerShell). The cleaner and the
  tokenizer read an escaped quote in double-quoted text, and in `$'...'` in Bash.
- **alias** (the PowerShell alias ban of `implementer-rules.md`). It denies a function or filter whose
  name is a built-in alias. The alias list is `Get-Alias` plus a static list (`sc`, `curl`, `wget`, ...)
  for aliases that Windows PowerShell 5.1 has and `pwsh` 7 lacks.
  - `PowerShell` tool: the AST of the command gives the function names.
  - `Write` of a `.ps1` or `.psm1` file: the AST of the new content gives the names.
  - `Edit` of a `.ps1` or `.psm1` file: the AST of the full new text (the file after the edit) gives the
    names. The guard denies only a name that the old text does not define. When the read or the parse
    fails, it uses a regex on the `new_string` values.
  - `Bash` tool: the guard reads only text that goes to `pwsh` or `powershell`, and uses a regex on it:
    - The text after `-c`, `-Command`, or another prefix of `-Command`.
    - A quoted text with no switch, after the switches that the guard knows.
    - The body of a heredoc with `pwsh` or `powershell` on the opener line.
    - The text that a pipe sends directly to `pwsh` or `powershell`, when that reads standard input.
  - A second check, log word `param-case`, denies an assignment to a variable that differs from a
    parameter name only in letter case. A change that adds no such assignment is allowed.
- **git** (the `git` agent owns these commands; `CLAUDE-MAIN.md`, "Orchestrate multi-step work
  yourself", item 3). It denies these commands for every `agent_type` except `git`:
  - `git commit`, `git reset`, `git restore`.
  - `git checkout` with `--`, `.`, or `:/`. A branch switch is allowed.
  - `git rm` with `--cached`, `--force`, or `-f`, before any `--`.
  - `git branch` with `-m`, `-M`, or `--move`.
  - `git worktree add` with `-b` or `-B`.
  - The guard finds the git command at each segment start, also after `-C <path>`, `-c <k=v>`, an
    assignment, a shell keyword, `(`, `{`, or the head of a Bash function (`name(){`,
    `function name`), and in a `case` branch.
  - It also finds a `git` command after a wrapper (the same list as for the sed guard), in the text
    of `bash -c` and `sh -c`, and after `cmd /c` or `cmd /k` (also `//c` and `//k`), to depth 2. The
    attribution guard uses the same search.
    - It reads `cmd` only when each word between `cmd` and `/c` or `/k` starts with `/`.
    - After `find`, it looks for the command only after `-exec`, `-execdir`, `-ok`, or `-okdir`.
    - It stops at a program that takes text arguments (`$textArgumentCommandNames`), such as `grep`
      or `echo`.
  - A second rule holds for every caller, also the `git` agent: `git worktree add -b` from a remote
    ref (`origin/`, `remotes/`, `refs/remotes/`) needs `--no-track`. Why: a branch made from a remote ref
    tracks it, and a plain `git push` then targets the default branch.
  - A third rule holds for every caller, also the `git` agent: it denies `git reset --hard`, with or
    with no global option, and with `--hard` at any position after `reset`. Why: the command discards
    changes with no way back.
  - A fourth rule holds for every caller, also the `git` agent, when a global option such as `-C`,
    `-c`, or `--no-pager` comes before the subcommand:
    - It asks before `git clean`, `git rebase`, `git filter-branch`, `git checkout` with `--`, and
      `git branch` with `-D`. A deny of another rule wins, so a caller other than the `git` agent gets
      a deny for `git checkout --`.
    - A command with no global option stays with the `permissions` entries of `settings.json`. Why:
      those entries do not match after `-C`, and a `git -C *` entry also matches a commit message.
  - The deny reason tells the agent to send the command to the `git` agent, or to tell the user to
    type it with `!`.
- **sed** (the Edit-only rule of `implementer-rules.md`). It denies `sed -i` and `sed --in-place`
  (also `-i.bak`, `-ni`, `--in-place=.bak`). Why: `sed -i` in Git Bash on Windows changes CRLF to LF.
  - The guard checks every word position of a segment for `sed`, also after a wrapper (`xargs`,
    `find`, `sudo`, `env`, `nice`, `nohup`, `command`, `time`, `timeout`, `exec`, `busybox`, `parallel`,
    `winpty`, `setsid`, `stdbuf`, `doas`, `wsl`), and in a `case` branch.
  - It re-splits the text of `bash -c` and `sh -c` and checks it again, to depth 2.
  - It skips the value of an option that takes one (`-e`, `-f`, `-l`, `--expression`, `--file`,
    `--line-length`), so `sed -e -i` is allowed.
  - The `permissions.deny` list also holds `Bash(sed -i*)`, `Bash(sed --in-place*)`,
    `PowerShell(sed -i*)`, and `PowerShell(sed --in-place*)`. They deny the direct form with no hook.
- **commit attribution** (the `git` agent rule "never add an AI attribution line", and the
  `attribution` setting). It denies a `git commit` for every caller, also the `git` agent, when the
  message has an AI attribution line. Why a hook: the installer adds a top-level key such as
  `attribution` only when the user does not have it, so the setting does not reach a user with an
  own value (`docs\installer.md`).
  - Message sources: `-m`, `--message`, `-mTEXT`, `--message=TEXT`, also a message attached to
    joined flags such as `-am"TEXT"`; `-F`, `--file`, `-FPATH`,
    `--file=PATH` (a relative path starts at `git -C <dir>`, else at `cwd`; in the `Bash` tool, the
    guard converts `/c/...`, `/tmp/...`, and an escaped space); `--trailer TEXT` and
    `--trailer=TEXT`, with `:` or `=` after the key; a heredoc body; a PowerShell here-string body.
    The guard reads the heredoc and here-string bodies from the raw command text. A `-F` file over
    1 MB, a missing file, an unreadable file, and `-` (stdin) are skipped, so the guard fails open for
    them. The guard reads each `commit` segment.
  - When an inline message holds `$`, the guard also checks the raw command text. There, the text
    after the quote of an assignment counts as a line start. So `m="Co-Authored-By: ..."` followed by
    `git commit -m "$m"` is denied.
  - The text `\n` and the backtick-`n` count as a line break.
  - Patterns, each with case ignored:
    - A line that starts with `Co-Authored-By:`, for any author. A human trailer is denied too.
    - A line that starts with "Generated with" or "Generated by" and names an AI: `claude`,
      `anthropic`, `copilot`, `chatgpt`, `openai`, `gpt`, `gemini`, `codex`, or `cursor`.
    - A trailer line `<Word>-by:` that names one of these AIs.
    - The text `noreply@anthropic.com` anywhere.
  - A pattern that needs a line start matches only at the start of a line. Prose in the middle of a
    line does not match.
  - Why deny and not `updatedInput`: `updatedInput` takes effect only with `permissionDecision`
    `allow` or `ask`, and it replaces the whole tool input. A rewrite with `allow` would skip the
    permission prompt for a commit command. The team chose deny. The agent then writes the commit
    message again without the line.
- **delete**. It asks before a delete outside the silent zones, and for a target that it cannot
  resolve. The delete commands are `rm`, `rmdir`, `Remove-Item`, `ri`, `del`, `erase`, and `rd`, in
  both tools. One target with no zone makes the whole call ask.

## The delete guard

### Silent zones

The guard resolves each target to a full path, and ignores case. One matching zone is enough for a
target.

| Zone | Silent target | Source of the folder |
|---|---|---|
| Project | Strictly inside the folder. Not the `.git` directly in the folder or a path in it, also not through a wildcard that matches `.git` (the exceptions are in the accepted gaps). | `cwd` of the hook input. When `cwd` is inside `CLAUDE_PROJECT_DIR`, and not in its `.claude\worktrees\`, the folder is `CLAUDE_PROJECT_DIR`. |
| Scratchpad | Strictly inside the folder. | `scratchpad_dir` of the hook input. |
| Temp | Strictly inside the folder. The first part below it is not a wildcard and not `claude`. | `%TEMP%` |
| Memory | One `.md` file directly in the memory folder of the project, with no wildcard. Not `MEMORY.md`. | `transcript_path` of the hook input gives the project folder in `%USERPROFILE%\.claude\projects`. |
| Environment | `Env:NAME`, `Env:\NAME`, or `Env:/NAME`, also with a wildcard (`PowerShell` tool). | No folder. |

`%USERPROFILE%\.claude` is a protected root. `%TEMP%\claude` is one too, when the project folder is not
inside it. The project zone does not cover a protected root, a path in one, or a parent of one. It also
does not cover a wildcard path when the part before the wildcard is a parent of one. The scratchpad and
memory zones still apply there.

### Paths

- **Links.** The guard follows each link and junction in the path before the first wildcard, also when
  that is the whole path, and checks the target. A link that it cannot follow asks. It does not follow
  a link that a wildcard matches (see the accepted gaps).
- **Base folder.** A relative path starts at `cwd`. Each `cd` or `pushd` in the command, and `env -C`,
  adds a base. A relative target must be silent from each base. When the guard cannot tell a base, for
  example after `popd` or `cd -`, each relative target asks.
- **Variables.** The guard uses a variable only when it can tell its one value from the command:
  - Predefined in Bash: `TEMP`, `TMP`, `TMPDIR`, `USERPROFILE`, and `PWD`.
  - Predefined in PowerShell: `$env:TEMP`, `$env:TMP`, `$env:USERPROFILE`, `$HOME`, and `$PWD`.
  - Bash: an assignment of one literal value. A value with whitespace is unknown.
  - PowerShell: a `=` assignment of a literal, a list of literals, or `Join-Path` of literals.
  - A loop variable, a parameter, `read`, `printf -v`, `+=`, and two different values make the
    variable unknown. In PowerShell, so does a name in the arguments of `Set-Variable` or
    `New-Variable` (also `sv`, `set`, `nv`).
- **Bash path forms.** `/c/x` is `C:\x`, and `/tmp` is `%TEMP%`. Each other path that starts with `/`
  asks. A path with a backslash asks, unless it starts with `X:\` or `\\` and has no `..` part. A brace
  or an escaped space asks.
- **Other forms that ask.** A path that starts with `~`, a value with an unresolved `$` or a backtick,
  a drive-relative path (`C:x`), a provider path such as `HKLM:`, and `..` after a wildcard.

### Which commands the guard reads

- **`Bash` tool.** It reads the segments of its tokenizer, also:
  - In `case` branches and Bash functions, and in the action of `trap '<command>'`.
  - After a wrapper (the list of the sed guard), also `time` with options and `builtin cd`.
  - In the text of `bash -c` and `sh -c`, to depth 2, also after `xargs`.
- **`git` and `docker` subcommands (both tools).** After a wrapper, a delete word that follows a bare
  `git` or `docker` is a subcommand, so `xargs git rm` gets no prompt. A path such as `/usr/bin/git`
  is not bare. The exception also does not apply when `git` or `docker` is the value of an option that
  `Test-IsToolSubcommand` lists. So `env -C /d/git rm -r x` and `xargs /usr/bin/git rm` ask.
- **`PowerShell` tool.** It reads the AST of the command.
- **Ask with no path check:**
  - A delete that `xargs`, `find`, or `parallel` feeds (`Bash` tool).
  - A pipe into a delete command with no target (`PowerShell` tool).
  - A delete command after a wrapper (`PowerShell` tool), except a `git` or `docker` subcommand.
  - A delete word in the text of `pwsh`, `powershell`, or `cmd`. In the `PowerShell` tool, also of
    `bash` and `sh`. `git rm` in that text does not count.
  - A `Bash` command with an open quote and a delete word.

## Settings entries

- `permissions.deny` holds the 4 `sed` entries above. At each run, the installer replaces the `deny`
  and `ask` lists of an install with the team lists (`docs\installer.md`).
- The team `deny` list holds `git reset --hard`, and the team `ask` list holds `git clean`,
  `git rebase`, `git checkout --`, `git branch -D`, and `git filter-branch`, each with no `git -C`
  form. The `git` guard covers the forms with a global option. Its `git reset --hard` deny also covers
  the forms with `--hard` after another word.
- The team `ask` list has no entry for `rm`, `rmdir`, `Remove-Item`, or its aliases, because the
  `delete` guard replaces such entries.
- The hook handlers are in the `Bash|PowerShell` and `Write|Edit` matcher groups of `PreToolUse`
  in `claude-home\settings.json`. The installer copies the `if` and `timeout` values (`docs\installer.md`).

## Log and failure

- The log is `%USERPROFILE%\.claude\team-setup\tool-guard.log` (1 MB rotation to `tool-guard.log.1`).
  A deny line is `<UTC time> [INFO] Denied <tool> for agent type "<type>": <word> (rule <name>)`. The
  name is the tag, or with no tag the guard name (`alias`, `git`, `sed`, or `attr`). An ask line is
  `<UTC time> [INFO] Asked for <tool> for agent type "<type>": delete (rule delete)`, or
  `...: git <command> (rule git)`, where `<command>` is `clean`, `rebase`, `filter-branch`,
  `checkout --`, or `branch -D`. A line holds no command text. An error line is `[ERROR] <exception type> at line <N>`.
- It fails open: an error, an empty input, a payload that is not JSON, or a parse failure lets the
  call run. An error in one guard does not stop the other guards. A failed log write is ignored.
- When the `delete` guard fails open, only the auto mode check and the own delete checks of Claude
  Code remain for a delete.

## Latency

Each `Bash` and `PowerShell` call starts 1 guard process. A `Write` or `Edit` call that matches an
`if` rule starts `pwsh` once. One process costs about 0.8 to 1.1 s on a light load, and up to 3.5 s
on a loaded machine. The `pwsh` start alone takes 0.55 to 1.7 s.

The `delete` guard adds about 0.4 to 0.5 s to a call with a delete command, and about 0.04 s to a call
with no delete word. These values are from one measurement on one machine.

## Limits

Accepted false denies:

- `pwsh -c "Select-String 'function ls'"` is denied by the alias guard (the regex sees `function ls`).
- `find -name sed -print` is denied by the sed guard (a wrapper word, then `sed`).
- After a wrapper, the git guard takes a later word `git` as the command when no program from the
  text list comes before it, such as `xargs mytool git commit`.
- A heredoc that only writes a file, with `pwsh` as a plain word on the opener line, keeps its body.
  A guarded command in that body is denied.
- A `Generated by` line that names `cursor` as an ordinary word is denied.
- A human `Co-Authored-By:` trailer is denied.

Accepted needless prompts of the `delete` guard:

- A path from `mktemp`, a new GUID, `@(...)`, or `Resolve-Path`.
- `$HOME` or `~` in the `Bash` tool.
- A pipe into `Remove-Item`, `xargs rm`, and `find -exec rm`.
- A delete inside `pwsh -c`.
- `cd sub && rm ../x`, because `../x` from `cwd` is outside the project.

Accepted needless prompts of the `git` guard: a harmless form after a global option, such as
`git -c core.editor=true rebase --continue`, `git -C x rebase --abort`, and
`git --no-pager clean -n`.

A session that starts in `%USERPROFILE%` has the whole profile as its project zone, except the
protected roots.

Accepted gaps of the `delete` guard (no prompt):

- `find -delete`, `git clean` (the team `ask` entries for `git clean *` stay), and `mv`.
- `[System.IO.File]::Delete`, `.Delete()`, `perl`, node, python, and a script file.
- `Invoke-Expression` (`iex`), `eval`, `Start-Process`, and `& $name`.
- `"$(rm x)"` in quotes, `echo "rm x" | bash`, and `bash <<< "rm x"`.
- A heredoc apostrophe that a later apostrophe closes. It hides the words between them.
- `time -o <file> rm`, `sudo -D`, `wsl --cd`, and `cleanup()(rm x)`.
- `wsl "rm -rf /mnt/c/x"` as one quoted word, and `cmd /c "rd\x"`.
- In `rm a &>/dev/null /etc/x`, the target after the redirection.
- `wsl docker rm c1 ';' rm -rf /mnt/c/x`.
- A Bash wildcard with a negated character class that matches `.git`, such as `rm -rf .[!.]*`.
- A link or a junction that a wildcard matches, such as `rm -f li*/x.txt`.
- An option that `Test-IsToolSubcommand` does not list, with a value named `git` or `docker`, such as
  `wsl --cd git rm x`.
- A `.git` below a subfolder of the project, such as `rm -rf sub/.git`. Only the `.git` directly in
  the project folder is protected. This gap is accepted by decision. In a session that starts in a
  folder of many repositories, a delete of the history of one of them gets no prompt.
- `builtin printf -v`, `builtin read`, and `Set-Variable` with the name in a variable. The guard can
  keep the old value of the variable.

The `delete` guard reads each part of a path on disk to find links. For a network path such as
`\\host\share\x`, it contacts the host before the user answers. Windows can then send the NTLM
sign-in of the user to that host.

Accepted gaps of the other guards (the guard allows the call):

- A git command or `sed -i` inside a `pwsh -c "..."` from the `Bash` tool, or inside a `.ps1` file.
- `pwsh -EncodedCommand` and `-CommandWithArgs` are not read.
- A heredoc that another program runs, such as `ssh host <<EOF`. The cleaner removes the body.
- A wrapper argument that is a path that ends in `git`, such as `env -C /d/git git commit`.
- A wrapper argument that ends in `cmd` before a real `cmd` with one quoted command, such as
  `env PATH=/c/cmd cmd //c "git commit -m x"`.
- A git command in `"$(...)"` or in backticks in the `Bash` tool, such as
  `echo "$(git commit -m x)"`.
- `cmd /c"git commit"` with no space, and `cmd` with a word that does not start with `/` before `/c`.
  The sed guard does not read `cmd /c`.
- A `git -C` folder that is a PowerShell expression with no command in it, such as
  `git -C ($repo + '\x') commit` or `git -C @($repo) reset --hard`.
- A `git -C` folder from backticks with spaces in the `Bash` tool, such as
  ``git -C `git rev-parse --show-toplevel` reset --hard``.
- `git $(echo -C .) clean -fdx`, where a substitution gives the global option.
- More than 10 levels of nested `$(...)`. The second reading handles only the 10 innermost levels
  (`$maxSubstitutionLevels`).
- Two heredocs with the same marker around a `git -C $(...)` command, when a shell reads the second
  one. Also an escaped quote directly before `#`, then `git -C $(...)` on the same line, such as
  `echo Issue \'#12\' ; git -C $(pwd) commit -m x`.
- A global option that takes its value as a separate word and that the guard does not list, such as
  `git --attr-source HEAD reset --hard`.
- `git -C x branch --delete --force` gets no prompt.
- The attribution guard does not read a variable that an earlier call set, a value from a file or a
  command, text that a pipe sends to `git commit -F -`, or a PowerShell expression such as
  `-m ('a' + 'b')` or `-m ($msg + '...')`.
- A second `find` clause after `\;`.
- The alias guard does not read the text in `| timeout 5 pwsh -c -`, or the text after a `pwsh` switch
  that it does not know.
- The sed guard does not read `bash -c` after a wrapper, such as `find . -exec bash -c 'sed -i ...' \;`.
- In PowerShell, the cleaner reads the `#` in `${#}` as a comment start (not tested).
- A very long line can slow the guard. For a `Bash` or `PowerShell` call, the guards share one
  timeout. When the hook reaches its timeout of 30 s, the call runs. With
  1,600 heredoc openers on one line (28,429 characters), the alias guard took 5.1 to 6.2 s, and 9.97 s
  in one run. These times are below the timeout.
- `perl -pi`, python, or node that edit a file in place.
- A commit message from the editor (no `-m`, no `-F`), `git commit -C <commit>` or `-c <commit>` (a
  reused message), and `git commit --amend --no-edit` (the old message is not read).
- A trailer that a `prepare-commit-msg` hook adds.

## Open: not tested in a real session

- Whether `Write(**/*.ps1)` works as an `if` rule, and a `.ps1` path outside `cwd`.
- Whether the `if` glob is case-sensitive.
- Whether `!` (bash mode in the prompt) runs hooks or deny entries.
- Whether a deny entry such as `Bash(sed -i*)` matches after `xargs`.
- The `scratchpad_dir` and `transcript_path` values in a subagent.
- The `cwd` of a subagent in a worktree.
- Whether auto mode permits a scratchpad delete with no prompt.
