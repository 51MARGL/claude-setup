# The tool guard: tool-guard.ps1

`hooks\tool-guard.ps1` is a synchronous `PreToolUse` hook (timeout 30) with 4 guards. Each guard backs up
a text rule with a deterministic check. The script only denies or prints nothing. It never returns
"allow", and it never changes the command. The deny reason tells the agent what to do instead.
The script has no opt-out.

One handler with no `if` and no tag serves `Bash` and `PowerShell` (matcher `Bash|PowerShell`). It
runs all 4 guards in one process. Why: Claude Code ignores `if` when it cannot split a Bash command,
and then starts each handler. The `Write|Edit` matcher group has 4 handlers. Each one has an `if`
rule, such as `Write(**/*.ps1)` or `Edit(**/*.psm1)`, and a tag as the last argument. The script
gets the tag in the param `$Rule`. The tag is only for the log.

A cheap text test on the input runs first for each guard. A call that no test matches exits before
the JSON parse. The `git`, sed, and attribution guards check only a `Bash` or `PowerShell` command.
The first deny ends the run, so a call gets one deny.

## Guards and log words

| Guard | Word after `rule` in the deny log | Tools |
|---|---|---|
| alias | `alias` | `Bash`, `PowerShell` |
| alias | `alias-file-ps1`, `alias-file-psm1`, `alias-edit-ps1`, `alias-edit-psm1` (the tag) | `Write`, `Edit` (matcher `Write\|Edit`) |
| git | `git` | `Bash`, `PowerShell` |
| sed | `sed` | `Bash`, `PowerShell` |
| commit attribution | `attr` | `Bash`, `PowerShell` |

## What each guard does

- **Before the split** (the `git`, sed, and attribution guards, and the alias guard for a `Bash` call),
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
    assignment, a shell keyword, `(`, or `{`. It reads the segments with its own tokenizer.
  - It also finds a `git` command after a wrapper (the same list as for the sed guard) and in the text
    of `bash -c` and `sh -c`, to depth 2. The attribution guard uses the same search.
    - After `find`, it looks for the command only after `-exec`, `-execdir`, `-ok`, or `-okdir`.
    - It stops at a program that takes text arguments (`$textArgumentCommandNames`), such as `grep`
      or `echo`.
  - A second rule holds for every caller, also the `git` agent: `git worktree add -b` from a remote
    ref (`origin/`, `remotes/`, `refs/remotes/`) needs `--no-track`. Why: a branch made from a remote ref
    tracks it, and a plain `git push` then targets the default branch.
  - The deny reason tells the agent to send the command to the `git` agent, or to tell the user to
    type it with `!`.
- **sed** (the Edit-only rule of `implementer-rules.md`). It denies `sed -i` and `sed --in-place`
  (also `-i.bak`, `-ni`, `--in-place=.bak`). Why: `sed -i` in Git Bash on Windows changes CRLF to LF.
  - The guard checks every word position of a segment for `sed`, also after a wrapper (`xargs`,
    `find`, `sudo`, `env`, `nice`, `nohup`, `command`, `time`, `timeout`, `exec`, `busybox`, `parallel`).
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
  - Message sources: `-m`, `--message`, `-mTEXT`, `--message=TEXT`; `-F`, `--file`, `-FPATH`,
    `--file=PATH` (a relative path starts at `git -C <dir>`, else at `cwd`); `--trailer TEXT` and
    `--trailer=TEXT`, with `:` or `=` after the key; a heredoc body; a PowerShell here-string body.
    The guard reads the heredoc and here-string bodies from the raw command text. A `-F` file over
    1 MB, a missing file, an unreadable file, and `-` (stdin) are skipped, so the guard fails open for
    them. The guard reads each `commit` segment.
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

## Settings entries

- `permissions.deny` has 4 new entries (the `sed` entries above). The installer adds a deny entry and
  never removes one. A deleted entry stays on every machine, because there is no retire list for
  permission entries.
- The hook handlers are in the `Bash|PowerShell` and `Write|Edit` matcher groups of `PreToolUse`
  in `claude-home\settings.json`. The installer copies the `if` and `timeout` values (`docs\installer.md`).

## Log and failure

- The log is `%USERPROFILE%\.claude\team-setup\tool-guard.log` (1 MB rotation to `tool-guard.log.1`).
  A deny line is `<UTC time> [INFO] Denied <tool> for agent type "<type>": <word> (rule <name>)`. The
  name is the tag, or with no tag the guard name (`alias`, `git`, `sed`, or `attr`). The line holds
  no command text. An error line is `[ERROR] <exception type> at line <N>`.
- It fails open: an error, an empty input, a payload that is not JSON, or a parse failure lets the
  call run. An error in one guard does not stop the other guards. A failed log write is ignored.

## Latency

Each `Bash` and `PowerShell` call starts 2 guard processes: this one and
`codegraph-search-guard.ps1`. They run in parallel, so the wait is about 1 s in total. A `Write` or
`Edit` call that matches an `if` rule starts `pwsh` once. One process costs about 0.8 to 1.1 s on a
light load, and up to 3.5 s on a loaded machine. The `pwsh` start alone takes 0.55 to 1.7 s.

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

Accepted gaps (the guard allows the call):

- A git command or `sed -i` inside a `pwsh -c "..."` from the `Bash` tool, or inside a `.ps1` file.
- `pwsh -EncodedCommand` and `-CommandWithArgs` are not read.
- A heredoc that another program runs, such as `ssh host <<EOF`. The cleaner removes the body.
- A wrapper argument that is a path that ends in `git`, such as `env -C /d/git git commit`.
- A second `find` clause after `\;`.
- The alias guard does not read the text in `| timeout 5 pwsh -c -`, or the text after a `pwsh` switch
  that it does not know.
- The sed guard does not read `bash -c` after a wrapper, such as `find . -exec bash -c 'sed -i ...' \;`.
- In PowerShell, the cleaner reads the `#` in `${#}` as a comment start (not tested).
- A very long line can slow the guard. For a `Bash` or `PowerShell` call, the 4 guards share one
  timeout. When the hook reaches its timeout of 30 s, the call runs. With
  1,600 heredoc openers on one line (28,429 characters), the alias guard took 5.1 to 6.2 s, and 9.97 s
  in one run. These times are below the timeout.
- `perl -pi`, python, or node that edit a file in place.
- A commit message from the editor (no `-m`, no `-F`), `git commit -C <commit>` or `-c <commit>` (a
  reused message), and `git commit --amend --no-edit` (the old message is not read).
- A trailer that a `prepare-commit-msg` hook adds.
- `ConvertTo-CommandSegments` (the tokenizer) and `Remove-NonCommandText` are copies of the functions
  in `codegraph-search-guard.ps1`. This is technical debt: a fix in one copy does not reach the other.

## Open: not tested in a real session

- Whether `Write(**/*.ps1)` works as an `if` rule, and a `.ps1` path outside `cwd`.
- Whether the `if` glob is case-sensitive.
- Whether `!` (bash mode in the prompt) runs hooks or deny entries.
- Whether a deny entry such as `Bash(sed -i*)` matches after `xargs`.
