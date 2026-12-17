# Shared step: the test step

## The test step — `tester`

Run it after an implementer, before the review step that follows.

1. Give it the files changed, the behaviours that the implementer report lists, and the path of
   `plan-test.md` when `planner` made one.
2. Tell it to edit test files only.
3. Tell it to look for an existing test of each behaviour first, and to extend that test. Tell it
   to write one test for each behaviour in the list. Tell it to write each test that `plan-test.md`
   names, or to report it as covered or skipped with the reason.
4. Tell it to run the new tests and the tests that cover the change. It never runs the full suite.
   Tell it to use a test filter and quiet switches. See `tester`, "Keep test output small".
5. Put its counts (passed, failed, skipped) in the step block.
6. When `planner` made `plan-test.md`, compare the Tests list of the report with it.
   Send each planned test with no entry back to `tester` once, in the same test step.
   Put each planned test that still has no entry into the final report as a non-blocking finding.
7. If a test fails because of production code, send the failure to the implementer, then run the
   test step again. See `~/.claude/team-rules/steps/fix-pass.md`, "After each fix pass".

Why: the implementers do not write or run tests. Without this step, nothing in the chain runs
them.
