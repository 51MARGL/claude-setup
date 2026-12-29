# The CodeGraph hook: codegraph-init.ps1

- **`hooks\codegraph-init.ps1`**: a synchronous `SessionStart` hook (`startup`, timeout 660, `async` false,
  `statusMessage` "Initializing CodeGraph..."). It runs `codegraph init --yes <toplevel>` in each git
  repo that has no index. The first start in such a repo waits for the init. It does nothing in a repo
  that tracks `.codegraph` (any letter case), and also when `git ls-files` fails. The script kills
  the process tree of `codegraph init` after 570 s, below the hook timeout. After a success it prints "CodeGraph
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
