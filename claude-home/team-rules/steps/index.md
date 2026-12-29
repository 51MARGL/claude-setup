# Shared steps

Five shared steps: the branch step, the test step, the docs step, the final suite run, and the
commit step. The workflows `feature`, `bugfix`, `refactor`, and `test` run them, except that `test`
has no separate test step, because its `tester` step writes and runs the tests. The fix pass runs
when the review step returns a blocking finding or an open non-blocking finding. Never skip a shared step in these four
workflows to save time.

This file is the index. Each step is in its own file in `~/.claude/team-rules/steps/`. Read the file of a
step with the Read tool when the table says so.

| Step | File | Read it |
|---|---|---|
| The branch step | `steps/branch.md` | before the first implementer |
| The test step | `steps/test.md` | before each test step |
| The browser check step | `steps/browser-check.md` | when the 3 conditions below are true |
| The fix pass | `steps/fix-pass.md` | when a review step returns any finding, or a test or the browser check returns a blocking finding |
| The system-wide impact check and the final suite run | `steps/final-suite.md` | before the final suite run, and in `refactor` step 3 |
| The docs step and the commit step | `steps/docs-commit.md` | after the last review step |

Read a step file once per compact. Read it again after a compact only when the next step needs it.

In the shared steps, "the diff" includes each `??` file of the task. `git status --porcelain -uall`
lists these files.

The browser check step runs only when all three conditions are true:

- The diff after the test step touches a file of one of these types, outside the test folders:
  `.tsx`, `.jsx`, `.css`, `.scss`, `.sass`, `.less`, `.html`.
- The repository runs as a standalone app: its `package.json` has a `dev` or `start` script.
- The acceptance criteria name something visible on the page. In `bugfix`, the reproduction steps
  name something visible on the page.

If `planner` or `tester` reported that the repository has no tests, skip each later test step and
the final suite run. Say so in one line, and name the build as the only check in the final report.

If the diff changes only Markdown files, skip the test step, the browser check step, and the final
suite run. Print one line that says so. Run them when a test reads a changed Markdown file.
