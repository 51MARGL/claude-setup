# After a compact

Read this file when the user says "go" or "continue" after a gate.

Why: a compact turns the earlier reads into a summary, and a step must not run from memory. Read
only the files that the next steps use.

After a compact, Claude Code injects `orchestrate.md` again only when `/orchestrate` or the Skill
tool loaded it. When the playbook is not in your context, load it with the Skill tool
(`orchestrate`), not with Read. Do not start Step 0 again. Continue at the step in `state.md`.
Read the files in the table below.
Find the gate in the table.

| Gate | Other files | Step files |
|---|---|---|
| A, between two design agents | `orchestrator/decision-round.md`, `orchestrator/compact-gates.md`, `orchestrator/effort.md` | `steps/index.md`, `steps/branch.md`, `steps/final-suite.md` (`refactor` only) |
| A, plan-confirm stop | `orchestrator/compact-gates.md`, `orchestrator/findings.md`, `orchestrator/effort.md` | `steps/index.md`, `steps/branch.md`, `steps/test.md`, `steps/browser-check.md` (`feature` and `bugfix` only) |
| B, between chunks | `orchestrator/compact-gates.md`, `orchestrator/effort.md`, the next `<scratchpad>\orchestrate\plan-implement-<n>.md` | `steps/index.md`, `steps/test.md` |
| B, other | `orchestrator/compact-gates.md`, `orchestrator/findings.md`, `orchestrator/effort.md` | `steps/index.md`, `steps/fix-pass.md`, `steps/test.md`, `steps/browser-check.md` (`feature` and `bugfix` only) |
| C | `orchestrator/compact-gates.md`, `orchestrator/findings.md`, `orchestrator/effort.md`, `orchestrator/final-report.md`, `orchestrator/resolve-reference.md` (only when `state.md` names a work item) | `steps/index.md`, `steps/fix-pass.md`, `steps/final-suite.md`, `steps/docs-commit.md` |
| D | `orchestrator/final-report.md` (only for a commit) | `steps/docs-commit.md` (only for a commit) |

The rows are not cumulative. A gate can pass with no compact. Then read at that gate only the
files of its row that you did not read since the last compact. Use the steps below.

Do these steps. Replace `~` with the `%USERPROFILE%` path.

1. Read `<scratchpad>\orchestrate\state.md`. It names the next gate and its reread list. Its
   `Next run:` line names the run that "go" starts.
2. Read each listed file with the Read tool.
3. Read `~/.claude/team-rules/workflows/<workflow>.md` in full. It is short.
4. Read `<scratchpad>\orchestrate\findings.md` when `state.md` names it.
5. When the user gives a change at gate A and not "go", read "The plan-confirm stop" in
   `orchestrate.md` too.
6. If a read fails, stop and say so.

Gate D always comes after the final report prints. When the chain has a change to commit, it
comes only after the commit too. So no commit of the chain waits at gate D. For a commit of
follow-up work, read `state.md`, `steps/docs-commit.md`, and `orchestrator/final-report.md`
first. A new task in the same session starts at Step 0, which reads the files of its own workflow.
