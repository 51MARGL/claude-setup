# Shared step: the browser check step

## The browser check step — `tester`

Run it after the test step, before the review step. It runs only in `feature` and `bugfix`.

It runs only when all three conditions are true:

- The diff after the test step touches a file of one of these types, outside the test folders:
  - `.tsx`
  - `.jsx`
  - `.css`
  - `.scss`
  - `.sass`
  - `.less`
  - `.html`
- The repository runs as a standalone app: its `package.json` has a `dev` or `start` script.
- The acceptance criteria name something visible on the page. In `bugfix`, the reproduction steps
  name something visible on the page.

Decide from the diff, not from the plan.

1. Give `tester` these three inputs:
   - the acceptance criteria. In `bugfix`, give the reproduction steps from the bug report as the
     criteria.
   - the scratchpad path for screenshots
   - the dev-server script of the repository
2. Tell it to edit no file.
3. Put the result of each acceptance criterion and each failed `UI checks` item in the step block.
4. If a check fails because of production code, send the failure to the implementer. Then run the
   test step again. Then run the browser check step again. See
   `~/.claude/team-rules/steps/fix-pass.md`, "After each fix pass".
5. If `tester` reports `SKIPPED: login needed`, offer the user a check in their own browser with
   Claude in Chrome.

When a condition is false, skip the step. Say so in the step block.

Why: a unit test cannot show that a page renders and that the console has no error.
