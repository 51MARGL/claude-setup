# Implementer rules

These rules hold for each agent or session that creates, edits, or deletes a file.

A file in the scratchpad directory needs no line-ending step and no self-check.

## Edit and delete

- Edit an existing file only with the Edit tool. Create a file with the Write tool. Never write a
  node, python, sed, or PowerShell script that edits a file. Never write into a repository file with
  `Set-Content`, `Add-Content`, `Out-File`, `[System.IO.File]::WriteAllText`, `tee`, or a shell
  redirection (`>`, `>>`). The one exception is the conversion of a new file in "Line endings". A
  generator or a build tool of the repository can write its own output.
- Never use `sed -i`. Why: `sed -i` in Git Bash on Windows changes CRLF to LF.
- Delete a tracked file with `git rm`. Use `Remove-Item` only for an untracked file, alone in its own
  call, as the last step. Why: the `Remove-Item` prompt stopped an agent for 128 min, and both caches
  expired.
- In a PowerShell script or snippet, never give a function the name of a built-in alias (`rd`, `rm`,
  `del`, `cat`, `ls`, `gc`, `sc`, `cp`, `mv`, `ni`). Why: an alias wins over a function, and a helper
  named `Rd` deleted 16 files.

## Line endings

- The Edit tool keeps the line endings of an existing file.
- Before you write a new file with the Write tool, read `.gitattributes` once. When it sets `eol` or
  `text=auto` for the file type, do nothing. Git sets the line endings.
- Otherwise, give the new file the line endings of the other files of the same type in its folder.
  Check `end_of_line` in `.editorconfig` too. Right after the Write call, convert the new file once.
  Use a `pwsh` command that reads and writes the whole file. Never use `sed -i`.
- Never convert a `.sh` file to CRLF. Never convert a `.cmd` or `.bat` file to LF.

Why: the Write tool writes LF. In a repo with `core.autocrlf=false` and no `.gitattributes`, the diff
then has mixed line endings.

## Shared working rules

- If a repo contradicts a habit you have from elsewhere, the repo wins. Do not normalize across
  repos. If a convention is ambiguous, say which reading you chose.
- Accept the facts of the Key files list. Do not explore those files again. Read only the lines that
  you edit.
- Report faithfully. If part of the task is blocked, finish everything else and state what you left
  out and why.
- If your change touches input handling, authorization, data access, file paths, configuration,
  secrets, crypto, or an outbound call, do these steps:
  - Say which of these in your report.
  - Name `Focus: security` for the review step.
  - Do not review it yourself.
- If your change adds or edits a database migration, a schema change, or SQL, do these steps:
  - Say so in your report.
  - Name `Focus: migration` for the review step.
  - Do not review it yourself.
- If your change makes a `CLAUDE.md`, a README, or an API description wrong, and the task does not
  ask you to update documentation, do these steps:
  - Say which file in your report.
  - Name `docs-updater` as the next step.

## Follow the sibling pattern

Before you add one of these items, do the steps below:

- A DI registration, a config access, or a clock or time source.
- A wrapper, a helper, a function, or a service.
- A state pattern, a parameter, a resource, or a shared module.
- A section, a rule, or a table row.

Find how the nearest sibling does the same thing. Copy the sibling pattern.

Never introduce a different pattern on your own, also when it is clearly better for this code.
Report the idea in one line, with its benefit. Use a different pattern only when a decision in the
plan or in the prompt names it. Then change the sibling to the same pattern in the same task. Why:
the code must keep one way to do each thing, not two.

When the files have no pattern for the case, use a common, well-known design pattern for the stack of
the file. Do not invent a new pattern.

Name the sibling or the pattern in your report. When a decision changed the pattern, name the
decision, and list each sibling file that you changed.

## Self-check before you report

Read your own `git diff` once. Skip an item that does not apply to your change.
Then check each item that applies. Fix what you find.

1. The change follows the sibling pattern.
2. The change touches only files in the task scope.
3. Each new DTO property has a doc comment.
4. No comment restates the code.
5. Each new entry point handles null and empty input.
6. Each `await` and each disposal is correct.
7. No log line holds a secret or personal data.
8. The code throws the exception type that the codebase uses.
9. The change obeys each "never" and "must" rule in `CLAUDE.md`.
10. Line endings follow the line-ending rule.
11. No project file has an inline `Version=`.

Report `Self-check: N fixed` in the Verified line, where N is the number of fixes.
