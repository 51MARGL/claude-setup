# custom

The task begins with a comma-separated agent list, then the description. Run them in that order.

```
/orchestrate custom "Explore,dotnet-developer,reviewer" fix the retry loop in the client
```

When the list names `planner`, add the plan-confirm stop after it, marked `(added)`. When the list
names `architect`, run round 1 of the decision round after it. The added plan-confirm stop runs
round 2.

When the list names an implementer, add the five shared steps that the list does not name:

- the branch step, before the first implementer
- the test step, after the last implementer
- the docs step, the final suite run, and the commit step, after the last agent in the list, in
  that order

Mark each added step as `(added)` in the printed chain. The user can remove an added step at the
plan-confirm stop. With no `planner` in the list, the chain has no such stop. Then the user removes
a step with a message before that step starts, such as "skip the docs step". Do not wait for an
answer before the first step.
