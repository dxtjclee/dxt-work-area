# {{CUSTOMER_DISPLAY_NAME}} Workspace Rules

- Work in one customer workspace per Codex session.
- Treat `{{CUSTOMER_CODE}}` as the active customer boundary for code, notes, release evidence, and memory.
- Read and change files only under this workspace or its module repositories unless the user explicitly directs otherwise.
- Keep credentials, server addresses, certificates, private URLs, and account data out of tracked files and out of memory.
- Store local-only sensitive notes under `docs/local-private`.
- Do not run production server commands or production database changes from this workspace.
- Do not save memory automatically. Propose memory items for human review first.
- For release work, create evidence with changed files, deleted files, validation status, and rollback notes before VM or operations handoff.
