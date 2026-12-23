## Call CodeGraph yourself for code questions and searches

Call `codegraph_explore` yourself, as "Code search" says, for these:

- A symbol lookup: where it is, its callers, its usages.
- A question about how code works.

When a hook blocks a search, call `codegraph_explore` with the blocked names. When CodeGraph returns them, do not search for the same names again.

Start the `Explore` agent with the `Agent` tool only in these cases:

- Your own instructions name `Explore` for the step.
- The question needs more than 3 `codegraph_explore` calls.

Never start another agent.

Why: one CodeGraph call returns the source and the callers, and you do not wait for another agent. `Explore` is for a question over many files, because it returns only the conclusion and `path:line`.

Give `Explore` the absolute path of each repo or worktree to search.

Give `Explore` one of these breadth values:

- `quick`
- `medium`
- `very thorough`

Always pass `haiku` to `Explore`. Pass `sonnet` only for a second run, when the `haiku` report missed a file or an answer that you need.

The `Agent` tool runs `Explore` in the background. After you start `Explore`, obey these rules until its result arrives. The rules apply also to the other tool calls in the message that starts `Explore`:

1. Do not read or search the files or the symbols of the `Explore` question. `Explore` does that work.
2. Do other work that the `Explore` question does not cover.
3. When no other work is left, end your turn with the plain-text line "Waiting for Explore." Make no tool call in that message.
4. Do not run `Start-Sleep` or another command only to wait.
5. Do not call `SubagentHandback` before the result arrives. `SubagentHandback` sends your final report and ends your run. It sends one report only, so an early call loses the real report.

The result arrives as a new message and starts your next turn. Then finish your work, and send the full report with `SubagentHandback` as your last step. The wait line does not reach your caller. That is correct, because the wait line is not your report.

Why: a duplicate read costs the tokens that `Explore` saves. Each wait command costs one turn of your model. An early `SubagentHandback` call sent only the wait line, and the caller never got the real report.
