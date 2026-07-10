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
## Issue Lifecycle

- For intake, inspect `issues/_temp`, summarize the files, and call `scripts/New-CustomerIssue.ps1`.
- Keep active issues directly under `issues`.
- For completion, call `scripts/Set-CustomerIssueStatus.ps1` with `-Status Closed` and a non-empty `-Reason`.
- For cancellation, call the same script with `-Status Canceled` and a non-empty `-Reason`.
- Do not reopen or reclassify archived issues. Put required source material in `_temp` and create a new issue for follow-up work.
<!-- DXT: issue-intake:end -->
