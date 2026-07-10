# {{CUSTOMER_DISPLAY_NAME}} Workspace

Customer code: `{{CUSTOMER_CODE}}`

## Modules

{{MODULE_LIST}}

## Working Rules

- Open this customer folder in VSCode.
- Commit and push inside each module repository under `repo/<module>`.
- Use `git/<module>.git` as the local bare remote for VM clone/pull.
- Keep customer reference documents in `refs`.
- Keep local secrets and environment-specific files in `docs/local-private`.
- Do not edit source directly inside the VM except for emergency recovery.

<!-- DXT: issue-intake:start -->
## Issue Intake

- Put customer-provided issue files under `issues/_temp`.
- Tell Codex `{{ISSUE_INTAKE_PHRASE}}` when the files are ready to convert into an issue.
- The issue generator creates `issues/yyyy-MM-dd-<slug>/source`, moves the source files there, creates `evidence/` for analysis artifacts, and leaves `issues/_temp` empty.
- Do not use status folders such as `open`, `waiting`, or `closed`; create issue folders directly under `issues`.
<!-- DXT: issue-intake:end -->

## VM Workflow

1. VM clones or pulls each required bare module repository from Host.
2. VM compiles and deploys.
3. Host records release tags and release notes.
