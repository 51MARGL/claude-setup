# Shared step: the final suite run

## The system-wide impact check

The main session decides this check from the diff, like the guards. Run `git diff --name-only`.
Also run `git status --porcelain -uall`. Read each `??` file of the task in full.
Read the hunks that you need. Decide before the final suite run.

Before a diff exists, as in `refactor` step 3, the main session decides from the planned change. It
uses the `architect` and `Explore` output.

The check fires when the diff changes one of these:

- (a) a public member of a project that 2 or more other projects reference. A private change in
  such a project does not fire it.
- (b) a build or package file:
  - `Directory.Build.props`
  - `Directory.Packages.props`
  - `global.json`
  - a solution file
  - the dependencies in `package.json`
  - a lock file
- (c) startup, DI registration, or middleware that all endpoints use, such as:
  - `Program.cs`
  - `Startup.cs`
  - the DI extension methods
- (d) one of these:
  - a message contract
  - a public API contract
  - a database schema
- (e) shared test code

Print `full suite: (b)`, `relevant tests: <criterion>`, or `relevant tests: no criterion fired` in the
step block of the final suite run.

`steps/final-suite.md` is the only copy of the criteria. `tester.md` and `README.md` point here.

Why: the full suite costs the most tokens, and only a shared change can break a test that no earlier
step ran. The pipeline runs all tests on the pull request. Only a build or package change can break
tests in many projects at once, so only (b) gets the full suite here.

## The final suite run — `tester`

Run it at most once, at the end of the chain, except after a failure, by item 4. Run it after the
review step, the fix pass, and the docs step, and before the commit step. It runs also when no fix pass ran. It does not run when the diff
changes only Markdown files. See `~/.claude/team-rules/steps/index.md`.

1. Decide by "The system-wide impact check" in this file. Use the first case that
   fits:
   - In `refactor`, step 3 recorded a full-suite baseline: tell `tester` to run the full suite. Name the full-suite baseline from step 3 as the reason.
   - Criterion (b) fired: tell `tester` to run the full suite of each test project that the diff
     touches. Also tell it to run the full suite of each test project that tests a project that the
     diff touches. A build or package file touches each project in its folder and in the folders
     below it.
   - Criterion (a), (c), (d), or (e) fired: tell `tester` to run the relevant tests. Give it the
     union of the scopes of the earlier test steps. Add the tests that reference the changed member,
     contract, startup or DI code, schema, or shared test code, found with a test filter. Never add a whole test project
     for these criteria.
   - Code changed after the last test step: tell `tester` to run the relevant tests again. Give it
     the union of the scopes of the earlier test steps.
   - Otherwise: skip the run. Print one line that gives the reason.

   In the `test` workflow, the `tester` step 2 and the fix pass count as test steps, and a test file
   counts as code.
2. Tell it to edit no file.
3. Put its counts (passed, failed, skipped) in the step block.
4. If the suite fails because of production code, do these steps in order:
   - Send the failure to the implementer.
   - Run the test step on the failed tests.
   - Run one `reviewer` pass in `HUNT` mode on the new diff only.
   - Run the final suite run again.

   See `~/.claude/team-rules/steps/fix-pass.md`, "After each fix pass".
5. In the `test` workflow, a failure caused by production code stops the chain. Print the failure,
   and offer the `bugfix` workflow.

If `planner` or `tester` reported that the repository has no tests, skip this step.

Why: the test step and the fix pass run only the relevant tests. The full suite finds a break in a
test that no earlier step ran, and only a build or package change can cause that break in many
projects. Other changes need at most one more run of the relevant tests. The pipeline runs all tests
on the pull request.
