# Compact gates: decide and ask

Read this file when the `[StrategicCompact]` hook printed a message since the last compact, or since
the session start when no compact ran. The gates and the no-ask rule are in "Compact gates" of
`orchestrate.md`.

## How to decide

At gates A to C, ask for a compact only when both of these are true. Otherwise continue and say
nothing.

1. The `[StrategicCompact]` hook printed a message since the last compact, or since the session
   start when no compact ran. Use the latest such message. Take C, the context size, from the
   `(Nk of ...)` part of the message. The hook prints a message when the context reaches 15% of the
   full context window, and again at each further 5%.
2. (C - F) x T >= 40 x F.
   - F is the floor after a compact: 90k.
   - T is the number of main-session turns left: about 4 for each remaining step, plus 4 for each
     expected fix pass. A chunk counts as a step.

A declined compact does not silence a later gate, and the same gate asks again when the plan prints
again.

Gate D uses only this condition: the hook printed a message since the last compact, or since the
session start when no compact ran. A message that the user declined counts too. Why: the task is
done, so the next task does not need this context.

Why 40: the main session writes the 1h cache at 2x of the input price and reads it at 0.05x.
2 / 0.05 is 40. The prices are from Opus 5.6: input 4, 1-hour write 8, and read 0.20. Example:
C = 200k and F = 90k give T >= 33.

Write T into `state.md` at each gate.

## Gate A between two design agents

The 2 moments are in gate A of "Compact gates" in `orchestrate.md`. Before the check between two
design agents, write the answers of the round, when one ran, and the `Next run:` line into
`state.md`. "go" starts that run. Never put a gate between two dialogs of one round. When no design
agent and no plan print comes next, there is no gate.

## How to ask

First print one line with the links of `state.md` and `findings.md` (rule 15 of the output style).
Leave out a file that does not exist, and a link that this message already has.

Then print these three lines, stop, and wait for the user. The third line is the end line. Print the
block as a code block with no language tag. Why: Claude Code gives it a color, so the user does not
miss it (rule 15 of the output style). At gates A to C, use this block:

```
Compact gate <A|B|C>: <gate name> — <the reason in one clause>
Run: /compact Keep: <the facts the next step needs, one line>
Next: run the /compact line, then say "go". I resume at step <n> of <N>.
```

At gate D, use this block:

```
Compact gate D: the task is done — <the reason in one clause>
For more work on this task: /compact Keep: <the facts the next step needs, one line>
Next: run /clear for a new task, or the /compact line for this task.
```

Print no gate line when you do not ask.

The `Keep:` line is the focus text for `/compact`. Put the full path of `state.md` first, then the
full path of `findings.md` when it exists. Then put the workflow name, the next gate, the step,
whether the workflow uses `steps/index.md`, the plan decisions, the file paths, the acceptance
criteria, and the open findings in it. Leave out search results and file contents. Write each path
there as plain text, not as a link. Why: the user copies the line.

## After a compact

When the user says "go" or "continue" after a gate, read `~/.claude/team-rules/orchestrator/after-compact.md`
and follow it. It holds the reread table and the steps.
