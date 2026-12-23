# The CodeGraph hooks: codegraph-init.ps1 and codegraph-search-guard.ps1

- **`hooks\codegraph-init.ps1`**: a synchronous `SessionStart` hook (`startup`, timeout 660, `async` false,
  `statusMessage` "Initializing CodeGraph..."). It runs `codegraph init --yes <toplevel>` in each git
  repo that has no index. The first start in such a repo waits for the init. It does nothing in a repo
  that tracks `.codegraph` (any letter case), and also when `git ls-files` fails. The script kills
  its own process tree after 570 s, below the hook timeout. After a success it prints "CodeGraph
  indexed <repo> in <N> s." It returns no `additionalContext`. After a failure or a timeout it prints "CodeGraph init failed in <repo>.
  The hook tries again after 24 h. See <log>." and writes
  `%USERPROFILE%\.claude\team-setup\codegraph-init-<hash>.failed`. It skips that repo for 24 h. A
  success deletes the file. A pending marker
  `%USERPROFILE%\.claude\team-setup\codegraph-init-<hash>.pending` makes a run that was killed during
  init run init again. Every other path prints nothing. The `codegraph` MCP server looks for the
  index again at each tool call, so the index works in the same session. It adds `.codegraph/` to `.git/info/exclude` (the common dir, so all worktrees) to keep `git status`
  clean and to stop `git add -A` from adding `.codegraph/.gitignore`. It has no opt-out.
  The log is `%USERPROFILE%\.claude\team-setup\codegraph-init.log` (1 MB rotation).
  The skip rules: no `codegraph` or `git` on `PATH`, an empty or UNC `cwd`, a folder outside a git
  repo, a call from a subagent
  (`agent_id` set, `startup` mode), the home folder or a drive root, a path with a `cmd.exe`
  metacharacter, another session that holds the init lock, an index that exists with no pending marker,
  a repo that tracks `.codegraph`, and a repo with a `.failed` marker under 24 h old.
  - `worktree` mode (`codegraph-init.ps1 worktree`): three async `PostToolUse` hooks, timeout 660. The
    matchers are `EnterWorktree`, `Bash` with `if` `Bash(*worktree add*)`, and `PowerShell` with `if`
    `PowerShell(*worktree add*)`. The hook finds new worktrees with `git worktree list --porcelain`.
    It indexes a worktree only when the main repo has an index, the worktree has no db, and the
    `.git` file of the worktree is under 10 minutes old. The run has a budget of 600 s. For a shell
    call, it reads `git -C` only in the `worktree add` segment. It skips UNC paths. It deletes
    `.failed` and `.pending` markers older than 30 days. The `SessionStart` behaviour is the same.
- **`hooks\codegraph-search-guard.ps1`**: one script with the mode `pre` or `post`.
  - `pre`: a synchronous `PreToolUse` hook (timeout 30). It has 2 matcher groups, `Grep|Glob` and
    `Bash|PowerShell`, with 1 handler of this script each and no `if`. The `Bash|PowerShell` group
    also holds the handler of `tool-guard.ps1`. It denies a
    code search when all of these are true: the call is a search (the Grep tool, or a shell segment
    that starts with `grep`, `egrep`, `fgrep`, `rg`, `findstr`, `Select-String`, `sls`, `git grep`,
    `xargs grep`, `sed` with a regex address, or `Select-String` after `Get-ChildItem`, `gci`, `dir`, or `ls`) and the filter is
    absent or names `.cs`, `.ts`, `.tsx`, `.js`, or `.jsx`; or the call is a file-name search (the
    Glob tool, `find`, or a listing with `Get-ChildItem`, `gci`, `dir`, or `ls`) and the name
    pattern has no extension, or names a code extension; the resolved search path is inside an index
    (the hook walks up from each path to the nearest `.codegraph\codegraph.db` whose index holds at
    least 1 file, and stops at a folder with `.git` and no db; a path outside every index is allowed;
    a UNC path never reaches the disk; see "Index check" below);
    `codegraph.cmd` is on `PATH`; `agent_type`
    is not `git`, `devops`, `pr-reviewer`, `claude-code-guide`, or `statusline-setup`; and the gate of
    this session and agent is closed, or the search is a blocked symbol search (see below).
  - Search forms in the shell: the hook gets each `Bash` and `PowerShell` command, so its search
    list holds for both shells and for each way to write a command. It also denies these forms:
    - In PowerShell: `egrep`, `fgrep`, `xargs grep`, `grep.exe`,
      `Microsoft.PowerShell.Utility\Select-String`, and `git --no-pager grep`.
    - In Bash: `Select-String`, `sls`, `gci -Recurse`, `Get-ChildItem -Recurse`,
      `git --no-pager grep`, `git -c <x> grep`, `git --no-pager ls-files`, `/usr/bin/grep`, and
      `\grep`.

    Why: Claude Code ignores `if` when it cannot split a Bash command, and then starts each handler.
    So the script, not an `if` rule, decides what a search is. The team accepts that these rare
    forms are denied too.
  - Path and command rules:
    - Before the split into segments, `Remove-NonCommandText` removes comments, heredoc bodies,
      here-string bodies, and PowerShell block comments, and it joins continued lines (`\` in Bash,
      the backtick in PowerShell). It keeps a heredoc body when `bash`, `sh`, `pwsh`, or `powershell`
      is a word on the opener line. It and the tokenizer are copies of the functions in
      `tool-guard.ps1`, so change both copies together.
    - A search of a folder that is an ancestor of the index folder is gated. The hook follows `cd`,
      `Set-Location`, `sl`, `pushd`, `popd`, and Git Bash `/d/...` paths.
    - The hook uses the folder of `git -C <path>` for `git grep` and `git ls-files`. Several `-C`
      combine as in git. Before the subcommand, it skips `-c <k=v>`, and `--git-dir`, `--work-tree`,
      `--namespace`, `--config-env`, `--super-prefix` with their value, and `-p`, `-P`, and each
      other `--` option as one word. Any other option with one dash stops the match.
    - A negated glob (`!...`) is not a filter.
    - An assignment, a shell keyword, `$(`, `(`, or `{ }` does not hide the search command. The hook
      skips `xargs` flags, and `xargs grep` counts also with no pipe. A search inside a
      `ForEach-Object` block uses the filter of the listing before the pipe. PowerShell common value
      flags such as `-ErrorAction` are not path operands.
    - The hook checks a comma list and `{a,b}` braces part by part, up to 32 parts. More than 32
      parts is a code search.
    - `git ls-files <pathspec>` is a file-name search when the last path part has a wildcard or a
      dot. A bare folder is allowed. A `:` pathspec is not a name pattern.
  - Index check: a folder with `.codegraph\codegraph.db` counts as an index only when
    `codegraph status --json <root>` reports `fileCount` above 0. An index with 0 files counts as no
    index, and the walk continues up. A repo whose files CodeGraph does not index (such as this
    repo: `.ps1`, `.md`, `.json`) gets no gate. The hook runs the status call at each check that
    reaches an index. It keeps no cache on disk, and one hook run checks each root once. The call
    has a timeout of 6 s, and runs in `%USERPROFILE%\.claude\team-setup`. A status failure, a
    timeout, or bad JSON counts as no index, so the search runs. The hook skips the call, and the
    search runs, when the root path has one of `& | < > ^ % ! ( ) , ; =`, whitespace, or `"`,
    because `codegraph.cmd` runs through `cmd.exe`, which parses these characters in an unquoted
    argument. One stopwatch covers the hook run, with a budget of 8500 ms. The hook starts a status
    call only when the call can finish inside the budget, so only the first index in one run gets
    checked. A later index counts as no index.
  - Order of the checks: the config-key check, the `.open` marker check, and the deny-count check run
    before `Get-Command codegraph.cmd` and the index check. The status call runs only when the hook is
    about to deny. A search that the gate state lets through starts no node process.
  - `sed` rule: a `sed` segment is a search only when its script has a regex address, such as
    `/pattern/p` or `/a/,/b/p`. The pattern is the regex in the first address. `sed` with only
    line-number addresses (`sed -n '10,40p' file`), with `-i` or `--in-place`, or with `-f` is
    not a search. The filter and repo checks are the same as for `grep`.
  - Symbol rule: for a content search, the hook takes the pattern (the Grep tool `pattern`, the value
    of `-e`, `--regexp`, or `-Pattern`, or else the first word that is not a flag or a flag value, or
    the `sed` address regex). It strips `\b`, `\<`, `\>`, `^`, `$`, a trailing `(` or `\(`, and a
    leading `\.` from each alternative (split on `|` and `\|`). The pattern is a symbol pattern when
    each alternative is an identifier of at least 4 characters that is camelCase or PascalCase, or
    has `_` between letters and at least one lowercase letter. A plain word such as `error`, and an
    UPPER_SNAKE name such as `CHECK_CLIENT`, is not a symbol pattern. When the gate is
    open, the hook denies a symbol search, with two exceptions:
    - (a) Each symbol name was in the `query` of an earlier `codegraph_explore` call of this gate key,
      or in an earlier symbol deny with a `codegraph_explore` call after it. A symbol that CodeGraph
      cannot find can be searched after one try.
    - (b) 1 symbol deny already ran with the gate open. All later symbol searches of this gate key
      run, also after more `codegraph_explore` calls.
    A symbol search with a closed gate follows the normal closed-gate rule (the 1-deny rule). The deny
    also records the names, so exception (a) applies after the next `codegraph_explore` call.
  - Allowed searches (the hook exits with no deny, also with a closed gate):
    - A file list: a Grep `glob` or a Glob `pattern` where each name (after brace expansion and a
      split on `,`, up to 32 parts) has no `*`, `?`, `[`, `{`, or `}` in the file-name part, has a
      letter, and has an extension, such as `SasCryptoUtils.cs` or `{A,B}.cs`. A name that starts
      with `!` is not a file list. A `**/` folder prefix is allowed. A Grep with `path` of one existing file is allowed, and the file extension is not
      used as a filter. A shell `grep` or `rg` is allowed when every path operand is an existing
      file (1 to 20 operands, none with `*`, `?`, `[`, `{`, `$`, `%`, or a backtick).
    - A folder with no code file: a search path that is a directory below an indexed root (not the
      root, not a folder above it) and holds no `.cs`, `.ts`, `.tsx`, `.js`, or `.jsx` file does not
      reach the index. The check walks up to the index and stops at a `.git` folder or file. It
      scans the folder before the status call, so it starts no node process. At 5,000 files or
      300 ms it counts the folder as code. An error counts as code.
    - A config key: a content pattern where each alternative matches
      `^[A-Z][A-Z0-9]*(_[A-Z0-9]+)+$` (the strip rules of the symbol rule apply), such as
      `CHECK_CLIENT_CERTIFICATE`. CodeGraph does not index JSON, YAML, or environment keys. The
      check runs before `Get-Command codegraph.cmd` and the index check. `CHECK_CLIENT|FooBar` is not a config key, and it is not a
      symbol pattern.
  - `post`: a `PostToolUse` hook (matcher `mcp__codegraph__codegraph_explore`, timeout 30) in the
    same array as the `Agent|Task` strategic-compact hook. It writes the `.open` marker, also when
    CodeGraph returns an error text. It adds each identifier of 4 or more characters from `query` to
    `.symbols-explored`. It also moves the names from `.symbols-denied` to `.symbols-explored`, and
    deletes `.symbols-denied`. It keeps `.symbol-denies`.
  - The gate key is `<session_id>-<agent_id|main>`. The gate state has two parts. After 1 deny with no
    `codegraph_explore` call, the deny count is 1, and all searches run, also a symbol search. A deny
    writes no `.open` marker. Only the `.open` marker (a `codegraph_explore` call) turns on the symbol
    rule: after it, a plain-text search runs freely, and the symbol rule gives at most 1 deny for each
    gate key. The count stays in `.symbol-denies`. The state is in
    `%USERPROFILE%\.claude\team-setup\codegraph-search-guard\` (`.open`, `.denies`, `.symbol-denies`,
    `.symbols-denied`, `.symbols-explored`). The deny path deletes files older than 7 days, also
    these new files. The log is
    `%USERPROFILE%\.claude\team-setup\codegraph-search-guard.log` (1 MB rotation). It has one line
    for each deny, with only the tool name, the agent type, and the search command word. A symbol
    deny adds the word `symbol`. The log has no pattern and no symbol name.
    The deny reason also tells the agent not to repeat the search with another tool. It depends on
    `agent_id`. A subagent (`agent_id` set) gets the text "Call the `codegraph_explore` tool first",
    and a symbol deny names the blocked symbols and says that a search for the same names runs after
    one CodeGraph call. The main session (no `agent_id`) gets the text that tells it to send the
    search to `Explore` with the `Agent` tool, and not to call `codegraph_explore` and then repeat
    the search. A symbol deny gives the blocked symbol names to `Explore`. Why a subagent calls
    CodeGraph itself: it does not wait for another agent, and it uses the source for its own work.
  - Accepted cost: the source fills the context of the subagent. A subagent can also run the same
    search again after the CodeGraph call.
  - File-name search rules: `find` counts its `-name`, `-iname`, `-path`, `-ipath`, `-wholename`, and
    `-iwholename` values. It counts `-path` only with a wildcard, and `-regex` only with a code
    extension. A listing counts its `-Filter`, `-Include`, and wildcard values, and only with
    recursion (`-Recurse`, `-R`, or `**`). `find -type d` and `-Directory` are skipped, and so is
    `-Exclude`. A name with no extension is a search, except a name on the allow list (`Dockerfile`,
    `Makefile`, `README`, `LICENSE`, ...). A Glob tool call is allowed when the file-name part of
    the pattern starts with a literal name (`[A-Za-z0-9_-]` with a letter) before any wildcard, such
    as `**/OrderService*.cs`. This lets the model get the file names of one class (item 5 of "Code
    search" in `CLAUDE-TEAM.md`). A Glob that starts with a wildcard, such as `**/*.cs`, is a search.
  - It fails open: an error, a timeout, or a malformed or empty input lets the call run. It only
    denies or prints nothing, and never returns "allow". The catch block logs only the exception type
    and the line number.
  - Limits: the `(cd x; ...)` subshell scope and backtick substitution are not modelled. An operand
    with `$`, `%`, or a backtick uses the directory instead. A mapped network drive is not filtered.
    The hook checks only the first 20 search paths of a call. It does not check a path after the 20th.
    `--git-dir` and `--work-tree` do not change the search folder. `--attr-source <tree-ish>` is
    skipped without its value, so the value hides the subcommand and the search is not matched. A dotted name such as `MyApp.Services*` is allowed. A listing with no recursion is
    allowed. `Where-Object -like` after a listing is not matched. `find -regex` with a group, such
    as `.*\.(cs|ts)`, is allowed. `awk` and `perl` are not matched. The symbol test is a heuristic
    for the shape of a name, so a symbol in a pattern with regex syntax is not found, and a
    camelCase word that is not a symbol is blocked. The no-code folder check counts a folder as code
    after 5,000 files or 300 ms. The file-list and shell-operand exceptions need a file that exists
    now. A name that does not exist yet is searched as usual. The deny count is not atomic. Each Grep, Glob,
    Bash, and PowerShell call starts `pwsh` once for this guard (about 1 s). A command with no search
    word exits before the JSON parse. A search that
    reaches an index costs about 2 s more, because the status call starts node. A repo path with a
    space or one of the characters in "Index check" gets no guard. The hook has no opt-out.
