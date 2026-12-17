# Compact gates: decide and ask

Read this file when the `[StrategicCompact]` hook printed a message since the last gate. The gates
and the block are in "Compact gates" of `orchestrate.md`.

## How to decide

Ask for a compact at a gate only when both of these are true. Otherwise continue and say nothing.

1. The `[StrategicCompact]` hook printed a message since the last gate. Use the latest message
   since the last gate. Take C, the context size, from the `(Nk of ...)` part of the message. The
   hook prints a message when the context reaches 15% of the window, and again at each further
   10%.
2. (C - F) x T >= 20 x F.
   - F is the floor after a compact: the value in `state.md`, or 105k when none.
   - T is the number of main-session turns left: about 3 for each remaining step, plus 3 for each
     expected fix pass.

Gate D uses only condition 1.

Why 20: the main session writes the 1h cache at 2x and reads it at 0.1x. Example: C = 166k and
F = 105k give T >= 35.

Write F and T into `state.md` at each gate. After a compact, record the real context size as F.

## How to ask

Print these three lines, then stop and wait for the user. The third line is the end line.

```
Compact gate <A|B|C|D>: <gate name> — <the reason in one clause>
Run: /compact Keep: <the facts the next step needs, one line>
Next: run the /compact line, then say "go". I resume at step <n> of <N>.
```

At gate D, the third line is `Next: run the /compact line. Then say "commit", or start a new task.`
Print no gate line when you do not ask.

The `Keep:` line is the focus text for `/compact`. Put the full path of `state.md` first, then the
full path of `findings.md` when it exists. Then put the workflow name, the next gate, the step,
whether the workflow uses `steps/index.md`, the plan decisions, the file paths, the acceptance
criteria, and the open findings in it. Leave out search results and file contents.

## After a compact

When the user says "go" or "continue" after a gate, read `~/.claude/team-rules/orchestrator/after-compact.md`
and follow it. It holds the reread table and the steps.
