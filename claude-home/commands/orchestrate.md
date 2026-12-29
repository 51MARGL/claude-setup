---
description: Run a fixed chain of agents over one task — plan, implement, test, review, update the docs, commit.
argument-hint: <design|feature|bugfix|test|refactor|review|custom> <description | pull-request URL or number>
---

# Orchestrate

Run a named agent chain over this task: `$ARGUMENTS`. You are the orchestrator. You do not write
the code yourself. Each step is one agent invocation.

## Step 0 — pick the workflow, then show the chain

1. Read the first word of the task text. If it names a workflow, use it. The rest is the task.
2. **If the task is a reference instead of a description, resolve it first.** A reference is an
   Azure DevOps URL, a pull-request URL, or a bare work-item number. Read
   `~/.claude/team-rules/orchestrator/resolve-reference.md` and follow it. Skip this for a pull request.
3. Classify with the routing table below, using the resolved task text. A resolved work item is
   classified on what it asks for, not on where it came from — a defect report routes
   to `bugfix`, a schema change routes to `feature`.
4. Read `~/.claude/team-rules/workflows/<workflow>.md` with the Read tool. Replace `~` with the
   `%USERPROFILE%` path. The table in "Workflows" names the file. If the read fails, stop and say
   so. Never print a chain from memory.
5. Read `~/.claude/team-rules/steps/index.md` with the Read tool when the table in "Workflows"
   says so. If the read fails, stop and say so.
6. Print the chosen workflow and the reason in one clause. Then print the chain from the workflow
   file as a numbered list, with the model of each step.
7. Create the file `<scratchpad>\orchestrate\state.md` with the Write tool. First delete each old file in that
   session scratchpad folder by its literal path, except `design-note.md` and a file that the task names. Put
   these items in `state.md`: the workflow,
   whether it uses `steps/index.md`, the chain, the step as "0 of N", the next gate with its reread
   list (read `~/.claude/team-rules/orchestrator/after-compact.md`), the task, and the work item or "none".
8. Start immediately. Do not ask for permission to begin. In `custom`, show the chain and ask only
   when the agent list is missing. Exception: in `feature`, `bugfix`, `test`, `refactor`, and
   `custom` with an implementer, first run "The branch check" of
   `~/.claude/team-rules/steps/branch.md`. Its question is allowed. In every workflow, its question
   for a search in another repository is allowed too.

### Routing table

Match top to bottom. The first row that fits wins.

| The task | Workflow |
|---|---|
| Asks where something belongs, what it breaks, or which option to take | `design` |
| Is a pull-request URL, or asks to review a pull request by number | `review`, pull-request mode |
| Is only a reference: a work-item number, or a work-item URL | resolve it in step 2, then classify on the resolved text |
| Asks to add tests, fix a test, or find a flaky test, or reports a test that fails because of the test code, with no production change | `test` |
| Reports wrong behaviour: an error, a test that fails because of production code, a wrong result, a vulnerability, a leaked secret | `bugfix` |
| Asks to review, check, or audit local work or code that already exists, including "is this safe" | `review`, local mode |
| Moves, renames, extracts, or deduplicates code with no behaviour change | `refactor` |
| Adds or changes behaviour, including a database schema, an entity, or a migration | `feature` |

Some tasks get no chain. The list is in `CLAUDE-MAIN.md`, section "Orchestrate multi-step work
yourself". A git operation goes to the `git` agent, because it knows the team rules.

When you skip the chain, say so in one clause. Never start a chain for a one-agent task.

### Model policy

Pass `model` on every `Agent` call. Default to these, and say in one line when you deviate.

| Step | Model | Effort | Why |
|---|---|---|---|
| `architect` | `opus` | `medium` | Judgement. A wrong decision gives a wrong plan |
| `planner` | `opus` | `medium` | Judgement. A wrong plan gives wrong code |
| `pr-reviewer` (`review`, pull-request mode) | `sonnet` | `medium` | The agent file holds the procedure. Its `reviewer` does the judgement |
| implementer agents (`dotnet-developer`, `frontend-developer`, `powershell-developer`, `container-developer`, `markdown-developer`), fix pass | `sonnet` | `medium` | Run one implementer for each chunk, in order. A `mechanical` chunk stays `sonnet`, also when a raise rule applies. The plan holds the decisions, so the step is execution |
| `tester` | `sonnet` | `medium` | The test plan already names what to assert. Raise it to `opus` when its report says "Recommend `opus`", or when the tests must control concurrency or guard a published contract |
| `reviewer` | `sonnet` | `medium` | Raise it to `opus` by the rules in "Reviewer model" of `~/.claude/team-rules/shared/review-guards.md` |
| `devops`, `git` | `haiku` | `low` | Lookup and fixed rules. Raise it to `sonnet` when the report misses a rule or a file that you can see |
| `Explore`, `explore-web` | `haiku` | `medium` | Search and flow summaries. Raise it to `sonnet` only for a second run, when the `haiku` report missed a file or an answer that you need |
| `docs-updater` | `sonnet` | `medium` | It decides which document the change made wrong, and it writes new text |
| `general-purpose`, any other helper agent | `sonnet` | none | The task is open, so the agent file holds no rules for it |

The main session plans, decides, and resolves agent questions.

Raise any other step to `opus` when one of these is true:

- The task is cross-repository.
- The task touches a published contract.
- The user says the change is risky.

#### Effort

Read `~/.claude/team-rules/orchestrator/effort.md` before the first `Agent` call that can pass `effort`. It holds
the small-change test and the rules for the `effort` parameter.

## Workflows

The files are in `~/.claude/team-rules/workflows/`. Step 0 reads one.

| Workflow | File | Read `steps/index.md` |
|---|---|---|
| `design` | `design.md` | no |
| `feature` | `feature.md` | yes |
| `bugfix` | `bugfix.md` | yes |
| `test` | `test.md` | yes |
| `refactor` | `refactor.md` | yes |
| `review` | `review.md` | only when the user asks for a fix pass in local mode |
| `custom` | `custom.md` | only when the agent list names an implementer |

## The guards

A guard adds a `Focus:` line to the `reviewer` handoff. Decide each guard from the diff after the
test step, not from the plan. Why: the plan can miss a SQL file or a configuration change that the
implementer added. Also run `git status --porcelain -uall`. Read each `??` file of the task in full.

The 3 guards are in `~/.claude/team-rules/shared/review-guards.md`.

Print each guard that fired, and the reason in one clause, in the step block of the review step.

## The handoff

You write the handoff. Each agent gets a prompt built from the previous agent's report, not the
raw report pasted in. Keep a handoff under 30 lines.

```markdown
## Handoff: <previous agent> -> <next agent>

**Task**: <the original task, one line>
**Done so far**: <what the previous steps produced>
**Files touched**: <paths, or "none">
**What you must do**: <the concrete job for this agent>
**Constraints**: <repository rules, decisions already made, paths not to touch>
**Open questions**: <unresolved items, or "none">
```

Rules for the handoff:

- Carry forward every decision that was already made, so the next agent does not re-decide it.
  Put each answer of a decision round in **Constraints**.
- Carry forward every constraint the previous agent detected, such as an analyzer ban or a
  convention.
- Never carry forward a finding as a fact when the previous agent marked it a question.
- Give `reviewer` the diff base, the scope, the mode (`HUNT` or `VERIFY`), and each `Focus:` line.
  Before the review step, read `~/.claude/team-rules/shared/review-guards.md` in the same message as
  the last `git status --porcelain` compare. If the read fails, stop and say so.
  Never paste the diff or the implementer summary.
- Name the plan file of the step by its path, such as `<scratchpad>\orchestrate\plan-implement.md`.
  The agent reads it. Never paste the plan into the handoff.
- Name the output path `<scratchpad>\orchestrate\design-note.md` in the `architect` handoff. The
  agent writes the note there.
  Name the same path in the `planner` handoff. Never copy the note. Tell `planner` that the
  `Files read` list holds the reads of `architect`. Name `<scratchpad>\orchestrate\` as the output
  folder in the `planner` handoff. `planner` writes the plan files there.
- Name the sibling that the new code must match. Tell the implementer to copy the sibling pattern.
  Allow a different pattern only when a decision in the plan names it. Then the implementer changes
  the sibling to that pattern too. Why: the code keeps one way to do each thing.
- Put the files in the task scope in **Constraints**, and tell the agent to change no other file,
  except a sibling that it aligns by the rule above.

## After each step

Before each implementer or `tester` step, run `git status --porcelain` and keep the output. After
the step, run it again and compare. A file that changed outside the task scope is a finding,
unless the agent report names it as an aligned sibling. Send it back before the next step.

Then print the step block. It has up to 8 lines:

```text
Step <n> of <N> done: <agent> — <outcome>
Changed: <up to 5 paths, then +N more>
Verified: <build result, test counts>
Findings: <one line for each blocking finding: path:line — defect>
Open: <questions or assumptions>
Then: <agent> — <job>
```

Omit an empty line, except the first line and `Then:`. At a stop, print no `Then:` line. Then update
`state.md` with the Edit tool. Put these items in it: the step, the next gate and its reread list,
the next step file of `steps/`, the decisions, each `New to the repo:` line, the files, the
counts, the guards, the open findings with `path:line`, and the chunk done (k of m). Before a gate
block, add the line `Next run: <agent> — <reason>`. `state.md` must hold every count, path,
and caveat that the final report needs. Why: a compact can come first.

Put the `state.md` Edit in the same message as the next `Agent` call. Do not send it alone in the
message before or after that call. While another agent runs, keep the change for the next `Agent`
call. Send the Edit alone only before a stop or the final report. Do the same for the `findings.md`
write when the next step starts at once.

Then check the compact gates below. At each gate, read the sections of its reread list that you
did not read since the last compact (see `orchestrator/after-compact.md`), also when no compact runs. When no
gate applies, run the next step. Never print the full report of an agent.

End each turn by rule 13 of the output style (one end line). When you end a turn only to wait for a
background agent, make this the end line:

```text
Waiting for agents. Nothing needed from you now.
```

Why: `notify.ps1` matches this line and shows no "Claude: done" toast.

## Before you ask about findings

Before the first findings table, read `~/.claude/team-rules/orchestrator/findings.md` and follow it.
After the answer of the user is in `findings.md`, check gate C.

## The decision round

When `architect` or `planner` returns one or more decisions, read
`~/.claude/team-rules/orchestrator/decision-round.md` and follow it. If the read fails, stop and say
so.

When the agent returns no decision, run no round. Print `Decision round: no open decision.` as the
`Open:` line of the step block. Gate A still applies after an `architect` run with no round. Round 1
comes after `architect`. Round 2 is step 3 of the plan-confirm stop.

## The plan-confirm stop

The stop comes after `planner` in `feature`, `bugfix`, and `refactor`. In `custom`, it comes after
`planner` when the list names `planner`. The main session never builds a plan itself.

1. Check that `planner` wrote these files in `<scratchpad>\orchestrate\`. When `planner` returned
   the full plan, split it by its headings into the same files:
   - `plan-summary.md` from `## Summary`
   - `plan-implement.md` from `## For the implementer`, or `plan-implement-<n>.md` from each
     `### Chunk <n>` when the plan has more than one chunk
   - `plan-test.md` from `## For tester`
   - `plan-review.md` from `## For the reviewer`
   - `plan-docs.md` from `## For docs-updater`

   `## Decisions` goes into no plan file. Read it from the return of `planner` for step 3.
2. In each file that you wrote, except `plan-summary.md`, add the acceptance criteria from
   `## Summary` and the `## Key files` list. Skip a file when its section says none. Add the `New to the repo:` lines to each plan-implement file.
3. Run round 2 of the decision round for the decisions of `planner`. When an answer runs `planner`
   again, go back to step 1.
4. Write the plan file paths and the decisions into `state.md`.
5. Print the links of the plan files and `state.md` (rule 15 of the output style).
   Then print the plan from the plan files, `plan-summary.md` first, the phase list of `planner`,
   and its `New to the repo:` lines. When `orchestrator/compact-gates.md` says to ask, print the three compact lines too.
6. Stop. End the message with `Next: say "go" to start step <n>, or tell me a change.` When a gate
   block prints, the gate block replaces this line.
7. On a change that adds no file and no phase, edit the plan files yourself. Then do steps 4 to 6
   again. On any other change, run `planner` again with the change, so that it writes the files
   again. Then do steps 1 to 6 again.

## Compact gates

Only the user can run `/compact`. This section holds the gates and the no-ask rule.
`orchestrator/compact-gates.md` holds "How to decide", "How to ask", and "After a compact". `CLAUDE-MAIN.md` and
the `strategic-compact` skill point here.

### The four gates

In time order:

1. **Gate A — the design.** Check it at 2 moments:
   - Between two design agents: `architect` or `planner` ended, and `architect`, `Explore`, or
     `planner` starts next. When there are decisions, ask all of them first. Then check the gate once.
   - Each time the plan prints, also after a small edit. The first print is the plan-confirm stop.

   `design-note.md`, the plan files, and `state.md` are on disk, and `planner` reads the note there.
2. **Gate B — the code.** After each implementer chunk when another chunk follows, before that
   chunk. After the last implementer step: after its test step, or after the implementer step when
   the test step is skipped (Markdown-only diff). Also after each fix pass: after its re-test. Also
   after the browser check step when that step runs. Gate B comes before the next review step or
   `VERIFY` run. The next agent reads the plan file or the diff from disk.
3. **Gate C — the findings are written.** At each findings question, after the round is in
   `findings.md`. Also after a first round with only blocking findings (no question). Also after a
   review or `VERIFY` run with no blocking finding, before the docs step.
4. **Gate D — the task is done.** Always after the final report prints. When the chain has a
   change to commit, only after the commit too. See `orchestrator/final-report.md`. The next task
   does not need this context. In `review` pull-request mode, no gate applies.

Gate B and gate C come again in each fix pass.

The `test` workflow has no design step and no implementer. Gate A does not apply to it. Gate B applies only after the re-test of a fix pass.
The `design` workflow has gate A only when `architect` runs again.

### The no-ask rule

Never ask for a compact in the middle of one stage. This includes the time while a background agent
runs, the time before its report is in `state.md`, and the time between two dialogs of one
decision round. Why: the next step needs that context.

### How to decide and ask

When the `[StrategicCompact]` hook printed a message since the last compact, or since the session
start when no compact ran, read `~/.claude/team-rules/orchestrator/compact-gates.md`. Otherwise print
no gate line.

After a gate, when the user says "go" or "continue", read `~/.claude/team-rules/orchestrator/after-compact.md`.

## Stop rules

Stop the chain and report, when:

- An implementer reports the task is blocked.
- A build or a test fails and the implementer could not fix it.
- The user chooses "stop the chain" at the question after a fix pass. See "After each fix pass" in
  `steps/fix-pass.md`. Never stop at that point without the answer of the user.
- `tester` cannot reproduce the bug in the `bugfix` workflow. Do not fix a bug that no test or
  reproduction shows.
- The user interrupts.
- The fix needs a behaviour change for existing callers, and nobody asked for it. Describe the
  choice and stop.

Say which step stopped it and why, in one line. Then print the last step block. When the user chose
"stop the chain", or an agent reported a block or a failure that it could not fix, print the final
report too. It lists each open finding. For each other stop, print the findings table when
`findings.md` has an `open` finding. A stop asks no question, except the question after a fix pass.
The decision round is not a stop.

## Final report

Read `~/.claude/team-rules/orchestrator/final-report.md` before the final report.

## Rules

- Run independent agents in parallel, in one message. Never run two implementers on the same file
  at the same time. Never run `tester` and an implementer at the same time.
- In `feature`, `bugfix`, `test`, and `refactor`, never skip one of these steps to save time:
  - the review step
  - the test step (not in `test`, see `steps/index.md`)
  - the docs step
  - the final suite run
  - the commit step

  The skips in `steps/index.md` are not a skip to save time.
- Never report a step as done when its agent reported a failure.
- Keep every fact from an agent's report: a path, a number, a caveat.
- The words "go" and "continue" mean the same at every stop.
