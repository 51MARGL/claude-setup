# The question dialog

Read this file before each `AskUserQuestion` call. Each dialog file adds its own rules.

## The tool limits

- One call holds 1 to 4 questions.
- One question holds 2 to 4 options.
- `header` holds up to 12 characters.
- An option `label` holds 1 to 5 words.
- The tool adds the free-text option "Other" itself. Add no "Other" option.
- Set `multiSelect: true` only when the user can select more than one option.

## The fields

- `question`: the full question. The user can read it with no other text.
- `header`: the id, such as `D2`, or the kind of dialog, such as `Findings`.
- option `label`: the short name of the option.
- option `description`: what changes and its cost, in one sentence, unless the dialog file sets other
  parts. For a decision or a finding, add an `Example:` part.
- `preview`: optional. The full item list.

## The rules

1. Put the recommended option first, with the label suffix " (Recommended)". Give a `description` to
   the recommended option too. When no option is recommended, mark none.

   Why: the user reads the first option first, and the mark shows which option the agent chose.

2. Put the items into the question.

   When an `AskUserQuestion` call asks about a list of items, such as findings, put the list into the
   question. Give one short line for each item in the option `description`, or the full list in a
   `preview`. Never refer to numbers or items from the text before the call.

   Why: the question dialog hides the text before it, so "Fix 1-6?" shows numbers with no items.

3. Answer a question in a dialog.

   When a dialog answer is a question, answer it and ask again. Do not act on it.

   Why: a question is not a choice, and an action on it can start a change that I did not pick.

4. Split over more calls. When the items need more than 4 questions, ask the rest in the next call,
   after the answer, in id order. Each call holds up to 4 questions.

   Why: the tool takes 4 questions in one call.

5. Print no text after the call. Rule 13 of the output style holds this rule.

## Examples

### A decision question

Header `D2`, `multiSelect: false`.

```
question: Today the chain stops when architect returns two viable options with a real trade-off. Delete that stop rule, so that the round asks the trade-off?

label: Delete, round replaces it (Recommended)
description: The round asks the trade-off. You answer before planner starts, but the chain does not stop. Example: architect returns 2 places for a cache. You select one in the dialog, and planner starts at once.

label: Keep the stop rule
description: The chain stops at each trade-off. Example: architect returns 2 places for a cache. The chain stops, and you start `/orchestrate` again with your choice.
```

The `Example:` part comes from the `Example:` line of the decision entry. It shows one result for each
option.

### A non-blocking findings question

Header `Findings`, `multiSelect: true`.

```
question: Select the non-blocking findings to fix now. The ones you do not select stay in the final report as acknowledged.

label: R1 Plan printed twice
description: decision-round.md:65-67. The plan prints at round 2 and again at the plan-confirm stop. Example: the user answers the last decision, and the same plan shows two times. Fix: print the plan once, at the plan-confirm stop.

label: R5 Skip line never prints
description: orchestrate.md:196. The skip line has no print step. Example: the frontier is empty, and the chain shows no `Open:` line. Fix: add the print step to the skip rule.
```

### The fix-pass question

Header `Fix pass`, `multiSelect: false`.

```
question: Blocking finding B1 is still open after fix pass 2. Run another fix pass?

label: Run another fix pass (Recommended)
description: B1 steps/test.md:40 the gate letter is wrong. The chain fixes B1 again, and the review step runs once more.

label: Stop the chain
description: B1 steps/test.md:40 the gate letter is wrong. The chain stops with B1 open, and the final report lists B1 under "Findings not fixed".
```
