---
name: strategic-compact
description: Use when a [StrategicCompact] hook message appears.
---

# Strategic Compact

Ask the user to run `/compact` at a task boundary. Do not wait for auto-compact. Only the user can
run `/compact`. You cannot run it, and no agent can.

Auto-compact triggers when the context window fills. That point is arbitrary. It often lands
in the middle of a task and it drops context that the next step needs.

## Inside an agent chain

Use the "Compact gates" section of `~/.claude/commands/orchestrate.md` for the gates and the no-ask rule.
Read "How to decide" in `~/.claude/team-rules/orchestrator/compact-gates.md` for the decision rules.

## Outside an agent chain

Ask for a compact at the end of the current answer, and only when all 3 of these are true:

1. A hook message arrived since the last compact, or since the session start when no compact ran.
2. The no-ask rule of `orchestrate.md` does not apply.
3. Condition 2 of "How to decide" in `~/.claude/team-rules/orchestrator/compact-gates.md` is true.
   T is the number of main-session turns that you expect until the task ends.

When the task is done, condition 3 does not apply.

Print the `/compact Keep:` line in a code block with no language tag (rule 15 of the output style).
Why: the color makes the line easy to see.

Pick the moment from this list:

1. After the plan is final and before the first edit.
2. After a milestone is done and before the next phase starts.
3. After a debug session ends and the error is fixed.
4. Before the task changes to a different area of the code.

## The hook

`suggest-compact.ps1` runs at each user prompt (`UserPromptSubmit`) and after each `Agent` and
`Task` call (`PostToolUse`).

The hook divides the context tokens by the full context window, and rounds down. It reads both
values from the file `<session_id>.context.json`. The status line script (`statusline.ps1`) writes
this file at each redraw. The hook uses the file when it is less than 10 minutes old. When the file
has no token values, the hook uses the percent in the file.

After `/compact`, the status line script deletes the file until the next reply. When the file is
missing or older, the hook reads the transcript of the session. It takes the context size from the
last reply of the main session. It reads no reply from before the last compact. Then it divides that
size by the window size of the old file, or by `COMPACT_CONTEXT_WINDOW`.

1. At 15% of the full context window it prints one message.
2. After that, it prints one message at each further 5%: 20%, 25%, 30%, and so on.
3. When the context falls below 15%, for example after `/compact`, it starts again.
4. When the level falls by 20 or more and stays at 15% or above, it saves the new level and prints
   nothing. The next message comes at the next level. A smaller drop does not reset it. Example: the
   level falls from 45% to 25%. The next message comes at 30%.

The hook never compacts anything. It states the size. You decide.
