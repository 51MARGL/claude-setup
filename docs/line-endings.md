# The line-ending hook: line-endings.ps1

`hooks\line-endings.ps1` is a synchronous `PostToolUse` hook (matcher `Write`, timeout 30). The Write
tool always writes LF. The hook converts the line endings of the written file. It prints nothing,
fails open, and has no opt-out.

## Order of the decision

1. `.editorconfig` gives `crlf` or `lf`.
2. When `.editorconfig` gives no value, the git settings give it.
3. When step 1 or 2 gave a value, the safe ending applies to `.sh` (LF), `.cmd` (CRLF), and `.bat`
   (CRLF). It replaces the value, unless the value came from an `.editorconfig` section that names
   the type.

With no value from step 1 or 2, the file does not change, also for `.sh`, `.cmd`, and `.bat`.

A section names the type when the file name part of its glob holds `sh`, `cmd`, or `bat` as a word.
A folder name does not count. Known limit: `[{a,{b,cmd}}/**]` and `[{src/**,cmd}]` count as a name.

## .editorconfig

The hook reads the files from the folder of the written file up to a file with `root = true`. The
nearest file with a value wins. In one file, a later matching section wins.

| `end_of_line` | Result |
|---|---|
| `crlf`, `lf` | The hook uses the value. |
| `unset` | The git step runs. A parent `.editorconfig` has no effect. |
| `cr` or an unknown value | No change. |
| Any value in an unreadable section | No change, unless a later matching section gives a value. |

A section is unreadable when the hook cannot read its glob, or when the glob is over 1,024
characters.

Supported globs: `*`, `**`, `?`, `[...]`, `[!...]`, `{a,b}`, `{1..9}` (at most 1,000 values), and `\`
as the escape. A glob with no `/` matches at each depth. A glob with `/` is relative to the folder of
the `.editorconfig`.

## The git step

The step runs only when a `.git` folder or file is in the folder of the file or above it. The search
stops at the scratchpad. A file below a `.git` folder gets no git step.

The first call is `git ls-files --eol`. The first row that applies wins:

| Attributes and index | Result |
|---|---|
| `-text`, or the index holds mixed line endings or `-text` content | No change. |
| The index holds CRLF | CRLF |
| `eol=crlf` | CRLF |
| `eol=lf` | LF |

When no row applies, the second call reads `core.autocrlf` and `core.eol`:

| Settings | Result |
|---|---|
| `core.autocrlf` is `true`, `yes`, `on`, or `1` | CRLF |
| `core.autocrlf` is `input` | LF |
| No `text` and no `text=auto` attribute | No change. |
| `core.eol` is `lf` | LF |
| `core.eol` is not set, or is `crlf` or `native` | CRLF |
| Another `core.eol` value | No change. |

## Commands from a repository

The git config and the content of a repository can name a command. The hook stops these starts:

- `-c core.fsmonitor=false` on `ls-files`.
- `GIT_NO_LAZY_FETCH=1` and `GIT_ALLOW_PROTOCOL=none`. Why: in a partial clone, `ls-files --eol` can
  fetch a missing blob, and the transport of the remote can be a command.
- `-c safe.bareRepository=explicit` on both calls. Git then ignores the config of a bare repository
  that is committed as normal files.

A real `.git` folder from an archive keeps its config, and that config can name a network path.

The hook also removes `GIT_DIR`, `GIT_WORK_TREE`, and `GIT_INDEX_FILE` from the environment of git.

## Skipped files

- A file that is empty, over 10 MB, or has no LF.
- A file with a NUL byte or a UTF-16 mark.
- A link (reparse point).

## Log and failure

- The log is `%USERPROFILE%\.claude\team-setup\line-endings.log` (1 MB rotation to
  `line-endings.log.1`). It holds file paths.
- An `[INFO]` line names a rewritten file, or a file that changed during the conversion. The hook
  does not replace a file that changed.
- An error writes an `[ERROR]` line, and the file stays as it is.
- The `.editorconfig` search and parse stops after 5 s. A match of one glob stops after 1 s. Both
  count as errors.
- Each git call has a limit of 5 s. On a very busy machine, git can exceed it. The log then has
  `git failed: timeout`.

## Latency

Each `Write` call starts one `pwsh` process, and 0 to 2 git calls of 0.09 to 0.17 s each. One hook
call takes 0.85 to 1.10 s without git, and 1.18 to 1.36 s with git.

## The tool response

`tool_response.originalFile` holds LF also for a CRLF file. The hook cannot read the old line endings
from it.

## Limits

- Globs are case-sensitive.
- A path with another letter case than the index gives no git result.
- A `.gitattributes` pattern for `.sh`, `.cmd`, or `.bat` does not win over the safe ending. CRLF in
  the index does not win over it.
- An ignored file in a work tree gets the git step too.
- The conversion moves a temporary file over the file. This drops an explicit ACL and the Hidden
  attribute, and breaks a hard link.
- A killed process can leave a `*.tmp` file.
