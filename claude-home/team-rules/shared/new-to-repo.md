# Mark what is new to the repository

A pattern, a library, a package, or a framework API is new to the repository when no file of the repository used it before the task. An example is `TimeProvider` in a repository that reads the clock with `DateTime.UtcNow`.

When your plan, code, or test brings a new item, write one line for it with the mark `New to the repo:`. Give the name, the `file:line` or the plan step, and the reason. When the work brings no new item, write `New to the repo: none`.

The mark does not stop the work. The sibling rule stays: a new pattern in place of a sibling pattern needs a decision in the plan, and then goes into the new code and the sibling.

Why: the user must see each new item early and decide on it. A new item can cost many turns later, such as a long test fix for a time source that the user then removed.
