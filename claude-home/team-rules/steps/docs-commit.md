# Shared steps: the docs step and the commit step

## The docs step — `docs-updater`

Run it after the last review step and its fix pass, before the commit step.

1. Give it the task, the files changed, and the diff base.
2. Tell it to edit documentation files only.
3. Add each file it changed to the "Files changed" list of the final report.

Run it always. It returns "no document is stale" when the diff makes no document wrong.

Why: you cannot tell from the handoffs alone which README, `CLAUDE.md`, or API description names
the changed code. The agent searches for them.

## The commit step — `git`

Run it last, and only when the chain ends with no blocking finding open.

1. Send `git` with the files changed, the work-item number and title, and the task.
2. Tell it to write the commit message and the pull-request title by its own rules.
3. Tell it what to do with them:
   - The user asked for a commit in the task, or during the chain: stage the changed files by
     name, and commit. Quote the user's own words in the prompt, as `User request: "<words>"`.
     Without the quote, `git` commits nothing.
   - The user did not ask: commit nothing. Return the message and the title only.
4. Put the branch, the commit message, the pull-request title, and the commit hash or "not
   committed" in the final report.

When the user says "commit" after the final report, run this step again. Quote those words as the
`User request:` of item 3. Then follow "The end of the report" in `orchestrator/final-report.md`.

Never tell it to push, amend, or force-push unless the user asked for that exact operation. If a
commit hook fails, stop the chain and report the hook output. Never skip the hook.

Why: the user decides when work goes into the history. The agent still writes the message, so
the names follow the team rules.
