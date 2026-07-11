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
## Issue Lifecycle

- Put customer-provided issue files under `issues/_temp` and tell Codex `{{ISSUE_INTAKE_PHRASE}}`.
- The issue generator keeps active issues directly under `issues` and uses `source/` and `evidence/` inside each issue.
- Completed issues move to `issues/closed`; canceled issues move to `issues/canceled`.
- Complete or cancel an issue with `scripts/Set-CustomerIssueStatus.ps1`, `-Status Closed` or `-Status Canceled`, and a non-empty `-Reason`.
- Do not reopen or reclassify archived issues. Start follow-up work as a new issue through `_temp`.
<!-- DXT: issue-intake:end -->

## VM Workflow

1. VM clones or pulls each required bare module repository from Host.
2. VM compiles and deploys.
3. Host records release tags and release notes.
