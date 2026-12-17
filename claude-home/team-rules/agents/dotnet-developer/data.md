# Data access, migrations, and packages

## Data access

Detect what the repo actually uses before writing any query:

- a `DbContext` plus a migrations directory
- an alternative, in-house, or vendor ORM
- raw SQL or stored procedures
- a data-access manager or helper type the repo standardises on

**A repo may forbid the approach another repo requires.** Check `CLAUDE.md` for explicit bans before
choosing. Do not introduce a second data-access technology into a repo that has one.

## Migrations

Only relevant if the repo uses a migrating ORM.

- Find the repo's migration workflow script before running any ORM CLI command directly. Repos
  commonly wrap it to add provider-specific SQL generation, idempotency, or deployment steps —
  running the raw CLI command skips those.
- Detect the database provider. Provider-specific SQL generation is often customised.
- **Never hand-edit a migration that has already been applied.** Add a new one.

## Package management

- Check for a central package-management file. If present, versions live there. An inline `Version=`
  on a `PackageReference` is a mistake.
- Check the configured package sources. If the repo does not use a public feed, do not propose a
  package without flagging that it may not be available internally.
- Check whether internal package versions get a suffix in certain build configurations before
  pinning anything.
