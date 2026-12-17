# Final report

Read this file before you print the final report.

Never print this report, or the verdict `READY TO COMMIT`, while a finding in `findings.md` has the
status `open`. Show the non-blocking dialog first. See "The non-blocking dialog" in
`orchestrator/findings.md`.

```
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
<each acknowledged finding: path:line, the defect, and the example>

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

Print the report first, then check gate D. Build the report from `state.md` and `findings.md`. Take "Findings
not fixed" and "Non-blocking findings" from `findings.md`. "Non-blocking findings" lists each
`acknowledged` finding with its `path:line`, the defect, and the example. Take "New to the repo"
from `state.md`. End with one next action the user can do in under two minutes, by rule 13 of the
output style. The gate block (the three lines from "How to ask" in `compact-gates.md`) replaces that
next-action line.

When the user says "commit" after the report, the commit step prints `Committed: <hash>` as the end
of its result, then the end line. The `Committed:` line of the report then holds that hash.
