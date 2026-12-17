# Planner worked example

`planner` reads this file when a field of the plan format is not clear.

# Worked example

A short plan for a .NET service in a monorepo. `<Service>` stands for the service you plan in. Use
its real name and its real paths.

```markdown
# Plan: Add a second flow to the existing endpoint in <Service>

## Summary

**What will be true when this is done**: A caller can send the second flow's payload to the
existing versioned route. The service validates it with a narrower validation context and
publishes the matching message.

**Acceptance criteria**
- [ ] The request is rejected with the existing error contract when its precondition is unmet

**Estimate**
Phase 1: 0.1 MD
Total: 0.1 MD

**First action**: Open the existing controller and read the action you are mirroring.

## For the implementer

**Mirrored from**: `<Service>\<Service>\v1\Controllers\<Existing>Controller.cs`

### Chunk 1 — Contract and validation (core)

#### Phase 1 — Contract and validation

1. **Add the validation context** — `<Service>\<Service>\v1\Validations\Contexts\`
   - Do: add a context subclass that scopes the rules to the new flow.
   - Why: the DTO is shared across flows, so the context carries the flow, not the type.
   - Needs: none
   - Risk: low

**Verify phase 1**: `dotnet build <Service>\<Service>.csproj`

## For tester
- The context scopes the rules in both flows — extend the tests in
  `<Service>\Tests\<Service>.UnitTests\v1\`.

## For the reviewer
- Risk areas: the new context must not change the rules of the first flow.
- Guards that can fire: none.

## For docs-updater
- none known

## Key files
- `<Service>\<Service>\v1\Controllers\<Existing>Controller.cs:20-60` — the action to mirror, with the route and the validation call.
```
