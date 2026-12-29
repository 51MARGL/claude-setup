# Shared step: the fix pass

## The fix pass

A finding is **blocking** when it is one of these:

- a wrong result, a crash, data loss, or a broken contract
- a security finding rated Critical or High
- a break of a rule that the repository `CLAUDE.md` marks as required
- a UI finding that `shared/ui-ux.md` marks blocking
- an acceptance criterion with the result `not met`

Fix every blocking finding before the commit. Every other finding is non-blocking. Mark each finding `blocking` or `non-blocking`.

One fix pass is one fix-and-re-run of one stage. The stages are the test step, the browser check
step, the review step, and the final suite run.

Read the findings from `<scratchpad>\orchestrate\findings.md`, not from the context. Each handoff to
an implementer or `tester` in a fix pass names the path of `findings.md`, the round, and the finding
rows that the agent must fix. See `~/.claude/team-rules/orchestrator/findings.md`.

A review step can return two kinds of findings. Route each finding to its owner:

- a defect in production code: the implementer that owns the stack
- a missing test, or a defect in a test: `tester`

Run the implementer first when both have findings. After the implementer changed code, run the test
step again, with only the relevant tests: the failed tests, the new tests, and the tests that cover
the fixed code. Tell `tester` to use a test filter and quiet switches. See `tester`, "Keep test output
small". Never run the full suite in a fix pass. Also run the browser check step again when
that step ran before.

When the fix pass fixed a finding of the review step, run `reviewer` again in `VERIFY` mode on the
fix diff. Take the model from "Reviewer model" of `~/.claude/team-rules/shared/review-guards.md`.
Give it the path of `findings.md`, the round, and the rows of each finding that the fix pass fixed,
blocking or non-blocking. It confirms that each one is closed and that the fix opened nothing new.
Update the status of each finding in `findings.md`.

After each review step and each `VERIFY` run, when a non-blocking finding is `open`, show the
non-blocking dialog. See "The non-blocking dialog" in `orchestrator/findings.md`. Run a fix pass for the
blocking findings and the selected non-blocking findings. Then run `VERIFY` on the fix diff. A new
non-blocking finding from `VERIFY` is `open`, so the dialog comes again.

The loop ends when no blocking finding is open and one of these is true:

- (a) The user selected no finding in the last dialog.
- (b) The last `VERIFY` run returned no new finding, and no finding is `open`. Show no dialog. Then
  go to the docs step.

Say in the step block when no fix pass runs. The final report takes each `acknowledged` finding from
`findings.md`.

### After each fix pass

After the fix pass, its re-test, and its `VERIFY` run, check these conditions:

- A blocking finding is still open.
- The `VERIFY` run found a new blocking finding.
- A test still fails because of production code. In `refactor`, the baseline rule below applies.
- The browser check step fails again.
- In `refactor`, a baseline test that passed does not pass now. A test that failed at the baseline
  and still fails is not a failure of the refactor. Count the new tests separately. This applies to the
  covering tests of the test step. It applies to the full suite of the final suite run only when the
  baseline step of `refactor` recorded a full-suite baseline. Each set has its own baseline from the
  baseline step of `refactor`.

After the final suite run, the `HUNT` pass on the new diff takes the place of the `VERIFY` run.

When one condition is true, do these steps in order:

1. Write the new round to `findings.md`. See `~/.claude/team-rules/orchestrator/findings.md`.
2. Print the findings table.
3. Ask the user with `AskUserQuestion`: run another fix pass (recommended), or
   stop the chain. Put the open findings into the question. This question counts in the 4
   questions of the call. Build it by `~/.claude/team-rules/shared/dialog.md`.

Never start another fix pass without the answer of the user. The number of fix passes has no
limit. When the user chooses to stop, stop the chain. See "Stop rules" in `orchestrate.md`.
