# Shared step: the branch check and the branch step

## The branch check

Run the check once for each task and repository, before one of these:

- **Edit**: the first agent or edit of a new task that changes a file in the repository. A follow-up
  to the same task is not new work.
- **Search**: the first search, read, or `Explore` handoff in a repository other than the working
  directory, also for a question or a review. A later edit there needs the edit check too.

Skip it when the user already named the branch, when the repository has no `origin`, and for a review
by `pr-reviewer` (it uses its own worktree).

The `git` agent does all git work, because it holds the team git rules. The main session asks the
user. Never stash, reset, or discard.

1. Send `git` with the workflow "Branch check". Give it the path and the purpose (edit or search) of
   all known repositories in one call.
2. If a fetch failed, tell the user that the state of `origin` can be stale. Then continue.
3. On the default branch, `git` already ran the fast-forward. Ask the user only if it failed.
4. On another branch or a detached HEAD, ask with a dialog (`~/.claude/team-rules/shared/dialog.md`)
   and wait for the answer. Use one question for each repository. Name the repository, the branch,
   the missing commit count, and the uncommitted files.

   | Purpose | Ask when | Options |
   |---|---|---|
   | Edit | always | continue on this branch, or create a new branch from the latest default branch |
   | Search | the missing commit count is above 0 | switch to the latest default branch, or search this branch as it is |

   For an edit with an empty diff, say that the branch is probably merged. Recommend the new branch.
   On a detached HEAD, an edit offers only a new branch: from the latest default branch
   (recommended), or from the current HEAD.
5. Send `git` with the answer. If git refuses, show the reason and ask the user.
   - New branch: the workflow "Start work on a work item". Give it the work-item number and title, or
     a short task description. Tell it to keep the uncommitted changes, which the user saw. When the
     branch starts from the current HEAD, tell it that.
   - Switch: the workflow "Switch to the latest default branch".
6. In an `/orchestrate` chain, write the report and the answer into `state.md`.

Why: a stale or merged branch gives conflicts in the pull request and wrong search results.

## The branch step — `git`

Run it before the first implementer.

1. Read the branch from the last `git` report, in context or in `state.md`. With no report, run the
   branch check first. If a skip case applies, only send `git` with the workflow "Branch check".
2. On a work branch, send no other agent. Print the branch name in the step block.
3. On the default branch, send `git` to create a work branch, as in step 5 of the check.
4. With no `origin`, the repository has no default branch from a server. On `master`, `main`, or a
   detached HEAD, send `git` to create a work branch from the current HEAD. Tell it to keep the
   uncommitted changes. Any other branch is a work branch.

Why: a commit on the default branch cannot go into a pull request without extra history changes.
