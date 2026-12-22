# Review guards and reviewer model

The main session reads this file before the review step of `/orchestrate`. `pr-reviewer` reads it at step 1.

## The guards

A guard adds a `Focus:` line to the `reviewer` handoff.

- **The security guard** adds `Focus: security` when the diff touches input handling,
  authorization, data access, file paths, configuration, secrets, crypto, or an outbound call. It
  also fires when the task reports a vulnerability or a leaked secret, or asks whether code is safe,
  or when an implementer report names `Focus: security`.
- **The migration guard** adds `Focus: migration` when the diff contains a migration, a schema
  change, or SQL. It also fires when an implementer report names `Focus: migration`.
- **The UI guard** adds `Focus: ui` when the diff touches a `.tsx`, `.jsx`, `.css`, `.scss`,
  `.sass`, `.less`, or `.html` file outside the test folders. It also fires when an implementer
  report names `Focus: ui`.

## Reviewer model

A `VERIFY` run uses `sonnet`. It uses `opus` only when a finding under check is a security finding
or a migration finding. Why: the findings are already written, so the run only checks them.

For a `HUNT` run, `reviewer` goes to `opus` when one of these is true:

- The diff is over about 300 lines or over 5 files.
- The diff touches a published contract.
- The task is cross-repository.
- The user says the change is risky.
- `Focus: security` is on, and the diff changes authentication, authorization, crypto, or secret
  storage. Also when the diff changes a hook, an installer, an update script, or an MCP server entry,
  or when the task reports a vulnerability or a leaked secret.
- `Focus: migration` is on, and the migration drops or renames a column or a table, changes a column
  type, or moves data in a table that already holds data.
