# Before you ask about findings

Read this file before the first findings table.

Write the findings file first: `<scratchpad>\orchestrate\findings.md`. Create it with the Write
tool. Add to it with the Edit tool. Write its full path into `state.md`.

Add one section for each review round, with the heading `Round <n>`. A round is one review step or
one `VERIFY` run. Put these items in the section:

1. The full table. Use one row for each finding. Use these columns:
   - severity
   - `path:line`
   - defect
   - trigger and what breaks
   - example (one concrete case that shows the defect)
   - owner
   - fix
2. For each finding, whether the main session checked it, and how.
3. The answer of the user.
4. The status of each finding: `open`, `fixed`, `verified`, `acknowledged`, or `skipped`.
   `acknowledged` means that the user saw the finding in a dialog and did not select it.

Write items 1 and 2, and the status `open`, before you print the table. Write item 3 and the new
status when the user answers. After each fix pass and each `VERIFY` run, update the status of each
finding. Write round 1 to `findings.md` when the first review step returns a finding, before the
first fix pass.

Then print the link of `findings.md` (rule 15 of the output style) and the table in the chat, with
the same rows. Then ask by `~/.claude/team-rules/shared/dialog.md`.
After the answer is in `findings.md`, check gate C.

The exception applies only to `feature`, `bugfix`, `test`, `refactor`, and `custom` with an
implementer: when the first round has only blocking findings, ask nothing. Check gate C, then start
the fix pass. Why: the chain must fix each blocking finding, so the user has no choice to make.
`review` local mode prints no table, asks nothing, and starts no fix pass, as `workflows/review.md`
says.

A review round with no blocking finding gets a section too. Write it before the docs step, and then
check gate C.

## The non-blocking dialog

Show this dialog when a non-blocking finding is `open`. Do not show it in the 3 cases of
`orchestrator/final-report.md`. Do these steps:

1. Ask with `AskUserQuestion` and `multiSelect: true`. Use one option for each open non-blocking
   finding. Build the questions by `~/.claude/team-rules/shared/dialog.md`. When a question would
   have 1 finding, add a second option "None of these".
2. The option `label` holds the finding id and a short name of the defect. The whole label has 5
   words or less, such as "N3 Wrong gate in test.md".
3. The option `description` holds 4 parts, in this order:
   - the `path:line`
   - the defect, in one plain sentence
   - `Example:` one concrete case that shows the defect. Give an input and the wrong result, or the
     old line and the new line.
   - `Fix:` what changes, in one sentence
4. Write the example from the file line, not from memory. When the reviewer report has no example
   for a finding, read the cited line and write one. Never forward a finding text that you cannot
   explain with an example.
5. The question text says what happens: "Select the non-blocking findings to fix now. The ones you
   do not select stay in the final report as acknowledged."
6. When a blocking finding is still open after a fix pass, the "another fix pass or stop the
   chain" question comes first in the same `AskUserQuestion` call. It counts in the 4 questions of
   the call, so the call holds up to 3 finding questions.
7. Write the answer to `findings.md`. Each selected finding stays `open` with the note "selected".
   Each finding that the user did not select gets `acknowledged`.