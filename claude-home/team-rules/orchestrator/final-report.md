# Final report

Read this file before you print the final report.

When a finding in `findings.md` has the status `open`, show the non-blocking dialog before this
report. See "The non-blocking dialog" in `orchestrator/findings.md`. Print the report with an `open`
finding only in these cases, and show no dialog:

1. The user chose "stop the chain". The verdict is `NEEDS WORK`.
2. The chain is blocked: an agent reported a block, or a failure that it could not fix. The verdict
   is `BLOCKED`.
3. The workflow is `review` in local mode, with no fix pass. The verdict is `NEEDS WORK` when a
   blocking finding is `open`. Otherwise it is `READY TO COMMIT`. Leave out the "Commit" section.

Never use the verdict `READY TO COMMIT` or `COMMITTED` while a blocking finding is `open`.

Print one line with the links of `state.md` and `findings.md` above the report (rule 15 of the
output style). Leave out a file that does not exist.

```text
ORCHESTRATION: <workflow>
Task: <description>
Chain: <agent> -> <agent> -> <agent>

What now works
--------------
<concrete, verified outcomes>

Files changed
-------------
<path — one line each>

Verified
--------
<the builds and tests that ran, and their result. Name what could not run.>

Findings not fixed
------------------
<blocking findings left open, and why>

Non-blocking findings
---------------------
<each acknowledged finding, and each open one in the 3 cases above: path:line, the defect, and the example>

New to the repo
---------------
<each `New to the repo:` line from the plan and the agent reports: the name, the path, the agent, and the reason. Leave out an item that the user removed. Or "none".>

Commit
------
Branch: <branch name>
Commit message: <from the commit step>
Pull-request title: <from the commit step>
Committed: <commit hash | not committed — the user did not ask>

Verdict: <COMMITTED | READY TO COMMIT | NEEDS WORK | BLOCKED>
```

Build the report from `state.md` and `findings.md`. Take "Findings not fixed" and "Non-blocking
findings" from `findings.md`. "Non-blocking findings" lists each `acknowledged` finding, and each
`open` one in the 3 cases above, with its `path:line`, the defect, and the example. Take "New to the
repo" from `state.md`.

## The end of the report

A change is not committed when the chain made it and no commit holds it. Use the first row that fits:

1. A change is not committed and the verdict is `READY TO COMMIT`: end with `Next: say "commit".`
   Print no gate block.
2. The verdict is `NEEDS WORK` or `BLOCKED`, also with nothing to commit: end with one next action
   for the open problem. Print no gate block.
3. Otherwise, nothing is left to commit: check gate D. The gate block (see "How to ask" in `compact-gates.md`)
   replaces the next-action line. With no gate block, end with one next action.

Each next action takes the user under two minutes, by rule 13 of the output style.

When the user says "commit" after the report, run the commit step. Then print `Committed: <hash>`
first. Then check gate D, and print the gate block or the end line.
