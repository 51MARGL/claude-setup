# Shared step: the branch step

## The branch step — `git`

Run it before the first implementer.

1. Run `git branch --show-current` yourself. Compare it with the default branch from
   `git symbolic-ref --short refs/remotes/origin/HEAD`.
2. If the current branch is a work branch, skip the agent. Print the branch name in the step block.
3. If the current branch is the default branch, send `git`. Tell it to create a work branch and
   switch to it.
   - Give it the work-item number and title when step 0 resolved one.
   - Tell it to keep the uncommitted changes. It must not stash, reset, or discard them.

Why: a commit on the default branch cannot go into a pull request without extra history changes.
