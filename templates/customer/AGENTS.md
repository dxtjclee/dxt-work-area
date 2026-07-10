# {{CUSTOMER_DISPLAY_NAME}} Workspace Rules

- Work in one customer workspace per Codex session.
- Treat `{{CUSTOMER_CODE}}` as the active customer boundary for code, notes, release evidence, and memory.
- Read and change files only under this workspace or its module repositories unless the user explicitly directs otherwise.
- Keep credentials, server addresses, certificates, private URLs, and account data out of tracked files and out of memory.
- Store local-only sensitive notes under `docs/local-private`.
- Do not run production server commands or production database changes from this workspace.
- Do not save memory automatically. Propose memory items for human review first.
- For release work, create evidence with changed files, deleted files, validation status, and rollback notes before VM or operations handoff.

<!-- DXT: issue-intake:start -->
## Issue Intake

When the user says `{{ISSUE_INTAKE_PHRASE}}`:

- Inspect `issues/_temp` for customer-provided files.
- Summarize and analyze the source files before creating the issue.
- Call the root `scripts/New-CustomerIssue.ps1` with the customer code, summary, and any request, analysis, or worklog text.
- Create a direct issue folder under `issues`, move source files into `source/`, create or use `evidence/`, and leave `issues/_temp` empty.
- Do not use status folders such as `open`, `waiting`, or `closed`.
<!-- DXT: issue-intake:end -->
