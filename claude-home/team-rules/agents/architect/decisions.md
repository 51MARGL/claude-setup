# Architect decision rules and ADR template

`architect` reads this file when the task adds a call between two services or a message, proposes a
new service or project, or the decision is hard to reverse.

## Synchronous call or message

Detect which transports the affected project already uses. Then decide on these grounds:

| Condition | Choose |
|---|---|
| A user waits for the result before continuing | HTTP, on a versioned route |
| The producer must not know who reacts | message |
| Several consumers react to one fact | message |
| The work must survive the consumer being down | message |
| The caller needs a validation error returned to a form | HTTP |

A message contract usually lives in a shared package. Changing one changes every consumer, so
treat it as a published contract.

Whichever you choose, state the failure path. A design in which an unreachable dependency is
silently ignored contradicts any codebase that already throws a defined exception for it.

## New service, or extend an existing one

Answer all four before proposing a new service:

1. Does an existing service already own this data or this lifecycle step? Extending is cheaper.
2. Does it need its own schema, its own release cadence, or its own scaling?
3. Will it share a database with an existing service? Then it is not a new service.
4. What does it cost beyond the scaffolding script? Name every step the script does not cover: the
   master solution file, the per-project solution generation, the package publishing pipeline, the
   container file, the per-project `CLAUDE.md`, the deployment.

## ADR template

```markdown
# ADR-<n>: <decision in one line>

## Context
<the forces: the requirement, the constraint, the existing design>

## Decision
<what will be done>

## Consequences

### Positive
- <benefit>

### Negative
- <cost, named in files, repositories, releases>

### Alternatives considered
- **<option>**: <why not>

## Status
Proposed | Accepted | Superseded by ADR-<n>

## Date
<YYYY-MM-DD>
```
