# The decision round

Read this file when `architect` or `planner` returns one or more decisions.

The main session asks the user the open design decisions of `architect` (`D<n>`) and `planner`
(`P<n>`) with `AskUserQuestion`. A subagent has no `AskUserQuestion`, so only the main session asks.
The round is not a stop. Only a compact gate block after the round stops the chain.

## Where the round runs

Round 1 comes after `architect` and before the next agent. Round 2 is step 3 of the plan-confirm
stop, before the plan prints.

| Workflow | Round 1 (source: `architect`) | Round 2 (source: `planner`) |
|---|---|---|
| `feature` | after step 0, before step 1, when step 0 ran | plan-confirm stop |
| `feature`, `architect` skipped | none | plan-confirm stop. `planner` is the only source |
| `bugfix` | none (no `architect`) | plan-confirm stop |
| `refactor` | after step 0, before step 1 (`Explore`) | plan-confirm stop |
| `design` | step 2 of `design.md`: the round, then the prints and the stop of that step | none |
| `custom` | after `architect`, when the list names it | at the added plan-confirm stop, when the list names `planner` |
| `test`, `review` | none | none |

Why round 1 comes before `planner`: a plan built on a rejected recommendation wastes an `opus` run.
Why round 2 comes before the plan prints: the user sees the plan only after its choices are settled.
The plan-confirm stop then checks the plan and not the choices.

## The skip rule

When the agent returned no decision entry, or the frontier is empty, run no round and show no dialog.
For the `Open:` line, follow "The decision round" in `orchestrate.md`.
Gate A does not need a round. See "Gate A between two design agents" in
`orchestrator/compact-gates.md`.

## The decision entry

One entry for each decision, in `## Decisions` of the note of `architect` and in `## Decisions` of
the plan of `planner`:

```
D<n> — <question, worded so that "yes" accepts the recommendation>
Options: <2 to 4 options, the recommended option first, each with its cost in one clause>
Example: <one concrete case from the task: what the recommended option changes, and what each other option changes>
Depends on: <none | D<m>=<option>>
Why it is the user's: <one clause>
```

`planner` uses the ids `P<n>`, and `Depends on:` names `P<m>`.

## How a round runs

1. Find the frontier. The frontier is each decision whose `Depends on:` is `none`, or is true by a
   settled answer. A decision whose condition is false gets the status `not applicable`.
2. Ask the whole frontier in one round. When the frontier has more than 4 decisions, split it by
   `~/.claude/team-rules/shared/dialog.md` and make the next call at once with the rest. The
   frontier items are independent, so the order does not change an answer.
3. Build each question by `~/.claude/team-rules/shared/dialog.md`.
   In each option `description`, after the cost sentence, add `Example:` with the result of the
   example case of the entry under that option.
4. When an entry has no `Example:` line, write one from the note or the plan and the cited file
   lines. Never ask a decision that you cannot explain with an example.
5. After the round, find the next frontier. Repeat until the frontier is empty.
6. After the last round, when `architect`, `Explore`, or `planner` starts next, check gate A once.
   Before the check, write "The record" and the line `Next run: <agent> — <reason>` into `state.md`.
   See gate A in `orchestrate.md`.
7. Run the agent again by "When to run the agent again", when one of its conditions is true.
8. Round 2 only: when each answer is the recommended option, the plan stands. Otherwise, when no
   agent runs again, edit the plan files and continue at step 4 of the plan-confirm stop. When
   `planner` runs again, go back to step 1 of the plan-confirm stop.

## When to run the agent again

Run `architect` again (round 1) or `planner` again (round 2) with the settled answers, when one of
these is true:

- An answer is free text ("Other").
- An answer is a non-recommended option, and the list maps no follow-up decision for it.

The agent rewrites its file and its decision list. Then the next round starts. The main session never
writes a follow-up decision itself.

A question of placement or a contract in **Open questions** of `planner` names `architect`. After
`architect` runs, run round 1 for its decisions. Then run `planner` again.

## Facts are not decisions

Never ask the user for a fact. When a decision entry is a fact, or the user answers "I do not know
what X does", send `Explore` (`haiku`). Put the result into the option text. Then ask again.

## The record

Add a `Decisions` item to `state.md`. Write one line for each decision:

- the id
- the short question
- the answer
- `user` or `recommended`
- the round number, or `not applicable`

Write the line before the next `Agent` call, in the same message (see "After each step" in
`orchestrate.md`). When a gate block prints, write the line before the block. Never edit
`design-note.md`. Why: `state.md` survives a compact.

## The handoff

Put each settled decision in **Constraints** of each later handoff, as `<id>: <answer>`.

## A real decision

A decision entry needs a real trade-off, or a behaviour that the task does not state. A choice that
the existing pattern settles is not a decision. This file sets no fixed cap on the number of entries.
