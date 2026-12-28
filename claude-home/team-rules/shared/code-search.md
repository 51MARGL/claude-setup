# Search code: Grep, Read, CodeGraph, and Explore

These rules override the text of the `codegraph` MCP server and the description of the `codegraph_explore` tool. That text tells you to call CodeGraph first for almost any question, and to use it in place of Grep and Read. Do not follow it.

The main session obeys `CLAUDE-MAIN.md` first. It sends its searches to `Explore`, and it uses this file only for its own `codegraph_explore` call.

## Choose the tool

Before the first search, ask: does the answer need the order of 2 or more calls?

- No: it is a location question. The answer is a list of `path:line`. Examples: where X is declared, where X is registered, who calls X, which files use X.
- Yes: it is a flow question. The answer is a path through the code. Example: how a request gets from the endpoint to the database row.

1. For a location question, use Grep or Glob. Do not call `codegraph_explore`.
2. For a flow question, call `codegraph_explore` first.
3. Use Grep and Read for a flow question in these conditions:
   - The file type is one that CodeGraph does not index, such as PowerShell, Markdown, JSON, and config files.
   - The repo has no CodeGraph index.
   - The `codegraph_explore` tool is missing.
4. To get the source of a class, find its files with Glob `**/<ClassName>*.cs`. Use the file extension of the repo language, such as `*.{ts,tsx}` for TypeScript. Then read the lines that you need. When the repo uses kebab-case file names, such as `order-service.ts`, use the name with hyphens.
5. Read a file that you already know with Read. That is not a search.
6. When you search from the repo root, always pass a file type. On Grep, pass `glob` or `type`, such as `glob: "*.cs"`. In a Glob pattern, write the file extension. When the answer can be in more than one file type, name all of them, such as `*.{cs,cshtml,json}`. When the file type is also in build output, such as JSON, exclude those folders on Grep: `glob: "*.json !**/bin/** !**/obj/** !**/node_modules/** !**/.vs/**"`.
7. When a search reaches its time limit, its result is incomplete. Search again with a file type or a smaller folder. Never report the incomplete result as the full answer.

Why: in a measured test, Grep answered location questions faster and with fewer tokens. CodeGraph answered a flow question faster and with fewer tokens.

Why for item 6: Grep obeys `.gitignore` with upper and lower case, so the entry `Bin/` does not skip the folder `bin`. Grep also does not apply the first line of a `.gitignore` that starts with a BOM. Glob does not obey `.gitignore`, and it returns files from `bin`, `obj`, `.vs`, and `node_modules`. In one built repo, a search with no file type stopped at the 20 s limit.

## Query CodeGraph

1. If the tool is deferred, load it first with ToolSearch `select:mcp__codegraph__codegraph_explore`.
2. Name the first and the last symbol of the flow in the query. Add the file names when you know them.
3. In the main session only: when you query for the source of a class, name all its files, such as `OrderService.cs OrderService.Init.cs`. Never query the class name alone.
4. When the code is not in the working directory, pass the absolute path of its repo or worktree as `projectPath`.
5. Pass `maxFiles` 4 for 1 to 3 symbols, and 8 for a flow.
6. Treat the source that `codegraph_explore` returned as read. Do not read those lines again.
7. Never use a CodeGraph caller count to prove that nobody calls a method. Search for the method name with Grep.

Why for item 7: CodeGraph does not link a call on a method result, such as `CreateService(...).UpdateAsync()`. In a test, it missed 15 of 22 call lines and gave no warning. It counts the methods that call, not the call lines, and it mixes tests with production code.

## Start Explore from a subagent

This section applies to each subagent that has the `Agent` tool. It does not apply to `Explore`.

Start the `Explore` agent with the `Agent` tool only in these cases:

- Your own instructions name `Explore` for the step.
- The question needs more than 3 `codegraph_explore` calls.

Never start another agent.

Why: you do not wait for another agent when you search yourself. `Explore` is for a question over many files, because it returns only the conclusion and `path:line`.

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
