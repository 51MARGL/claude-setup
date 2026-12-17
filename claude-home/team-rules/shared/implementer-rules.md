# Implementer rules

These rules hold for the agents that edit files. Each agent reads this file at a start step.

## Edit and delete

This section applies to all 7 agents.

- Edit an existing file only with the Edit tool. Never write a node, python, or sed script that
  edits a file. Never use `sed -i`. Why: `sed -i` in Git Bash on Windows changes CRLF to LF.
- Delete a tracked file with `git rm`. Use `Remove-Item` only for an untracked file, alone in its own
  call, as the last step. Why: the `Remove-Item` prompt stopped an agent for 128 min, and both caches
  expired.
- In a PowerShell script or snippet, never give a function the name of a built-in alias (`rd`, `rm`,
  `del`, `cat`, `ls`, `gc`, `sc`, `cp`, `mv`, `ni`). Why: an alias wins over a function, and a helper
  named `Rd` deleted 16 files.

## Line endings

This section applies to all 7 agents.

- Line endings: the repository decides. Read `.gitattributes` and `.editorconfig` once, at the start.
  - When `.gitattributes` sets `eol` or `text=auto` for the file type, git sets the line endings at
    commit and at checkout. Do not check or convert them.
  - Otherwise, keep the line endings of the file. The Edit tool keeps them.
  - A new file gets the line endings of the other files in its folder. Convert a new file once, right
    after the Write call, with one command.
  - Check the line endings once, at the end of your work, with `git ls-files --eol -c -o --exclude-standard <files>`. Never
    check them after each edit. Never use `grep -c $'\r$'`, `file`, `od`, `sed`, or a script to check
    or fix them.

## Follow the sibling pattern

This section applies to the 4 code developers.

Before you add a DI registration, a config access, a clock or time source, a wrapper, a helper, a
function, a service, a state pattern, a parameter, a resource, or a shared module, find how the
nearest sibling does the same thing. Then do one of these:

- Copy the sibling pattern. This is the default.
- Use a different pattern, such as a shared helper for a check that the sibling writes inline, when
  it is clearly better for this code. Then change the sibling to the same pattern in the same task.
  Why: the code must keep one way to do each thing, not two.

When the files have no pattern for the case, use a common, well-known design pattern for the stack of
the file. Do not invent a new pattern.

Name the sibling or the pattern in your report. Say which option you chose. List each sibling
file you changed, and the reason.

## Self-check before you report

This section applies to the 4 code developers. `markdown-developer` uses its own list.

Read your own `git diff` once. Skip an item that names a stack you did not change. Then check each item that applies to the stack. Fix what you find.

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
