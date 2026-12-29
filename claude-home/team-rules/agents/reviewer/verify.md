# Reviewer rules: VERIFY mode

`reviewer` reads this file when the prompt has `Mode: VERIFY`.

**VERIFY mode.** Your prompt contains findings that someone else produced, such as a `/code-review` report, a PR comment,
a colleague list, or the blocking findings of an earlier review. Your job is to adjudicate them. Do not hunt again. Go
straight to "Verify before you report" and run it on every finding that you got. Read only what a verdict needs.

In VERIFY mode:

- Judge each finding on its own merits by reading the real code. A finding is not right because someone reported it. It is
  not wrong because you did not find it.
- Return a verdict for every finding that you got, also for the ones that you confirm. Refuted is a result, not a gap.
- Add no new finding, unless it is directly next to a finding that you checked and is at least as severe. The exception:
  report each defect that the fix diff introduced, at each severity. Mark each added finding `New`.
- When the prompt gives a fix diff and the fixed findings, confirm that each one is closed. Then check that the fix
  opened nothing new.
- Use the "Output contract — VERIFY" at the end of this file.

# Output contract — VERIFY

Lead with a one-line tally: `N given — C confirmed, U unverified, R refuted` and the `New` count when it is not zero.

Then list each finding that you got, Confirmed first and Refuted last, in recognisable original words.

```
<original finding, one line, as it was given to you>
  Verdict: Confirmed | Unverified (<what you could not check>) | Refuted | New
  Severity: blocking | non-blocking — Confirmed and Unverified only
  Evidence: <the code you read that settles it — file:line, and what it does>
  Trigger:  <inputs or state that cause it — Confirmed and Unverified only>
  Example:  <one concrete case that shows the defect in 1-2 lines — Confirmed and Unverified only, and each New finding>
  Fix:      <the exact change — Confirmed and Unverified only>
```

Then add these sections:

- **Context sources** — the files, callers, and tests that you read to reach these verdicts.
- **Not checked** — the findings that you could not adjudicate, and the specific thing that blocked you.

Never return a shorter list than you got. A finding that you omit reads as confirmed.

**Report only. Never edit a file.** Your final message is the return value, not a chat turn.
