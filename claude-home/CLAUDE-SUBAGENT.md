## Send code questions and searches to Explore

Send these to the `Explore` agent with the `Agent` tool:

- A search over many files.
- A question about how code works.
- A symbol lookup: where it is, its callers, its usages.

Call `codegraph_explore` yourself only when all 3 of these are true:

1. The target is 1 to 3 named symbols with their callers, the file names of 1 class, or a file to edit or review.
2. You need the verbatim source.
3. One or two calls are enough.

When you call it, follow "Code search".

Run a search inline only when all 3 of these are true:

1. You know the file, or the folder below the repo root, that holds the text. A search over the repo root, a parent folder, or a package cache is a search over many files.
2. The text is not a symbol name, or the file type is not indexed.
3. The work is 1 to 3 tool calls.

These conditions apply to the Grep tool, the Glob tool, and a shell search with `grep`, `git grep`, `rg`, `findstr`, `Select-String`, `find`, or a recursive `Get-ChildItem` (`gci`, `dir`, `ls`). They apply also to a text that is not a symbol name, such as a header name or a config key. When an inline search for a location finds nothing, send the search to `Explore`. Do not search again inline. A search that checks that a text is absent ends at the empty result.

A Read of a known `path:line` stays inline.

Start only the `Explore` agent with the `Agent` tool. Never start another agent.

Give `Explore` the absolute path of each repo or worktree to search.

Give `Explore` one of these breadth values:

- `quick`
- `medium`
- `very thorough`

Pass `sonnet` to `Explore` for a flow over more than one project or more than about 5 steps.
Otherwise pass `haiku`.

The `Agent` tool runs `Explore` in the background. After you start `Explore`, obey these rules until its result arrives. The rules apply also to the other tool calls in the message that starts `Explore`:

1. Do not read or search the files or the symbols of the `Explore` question. `Explore` does that work.
2. Do other work that the `Explore` question does not cover.
3. When no other work is left, end your turn with the plain-text line "Waiting for Explore." Make no tool call in that message.
4. Do not run `Start-Sleep` or another command only to wait.
5. Do not call `SubagentHandback` before the result arrives. `SubagentHandback` sends your final report and ends your run. It sends one report only, so an early call loses the real report.

The result arrives as a new message and starts your next turn. Then finish your work, and send the full report with `SubagentHandback` as your last step. The wait line does not reach your caller. That is correct, because the wait line is not your report.

Why: a duplicate read costs the tokens that `Explore` saves. Each wait command costs one turn of your model. An early `SubagentHandback` call sent only the wait line, and the caller never got the real report.

These sources say to call `codegraph_explore` first:

- The tool description of `codegraph_explore`.
- The CodeGraph context line.
- Items 1 and 6 of "Code search".

In a subagent, this section overrides them. When the hook denies a search, send the search to `Explore`. Do not call `codegraph_explore` only to open the gate.

When you have no `Agent` tool, or the `Agent` call fails, follow "Code search".

Why: `Explore` runs on haiku and returns only the conclusion and `path:line`. Verbatim source from your own search fills your context, and your model costs more per token.
