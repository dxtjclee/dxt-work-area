# {{CUSTOMER_DISPLAY_NAME}} Workspace

Customer code: `{{CUSTOMER_CODE}}`

## Modules

{{MODULE_LIST}}

## Working Rules

- Open this customer folder in VSCode.
- Commit and push inside each module repository under `repo/<module>`.
- Keep customer reference documents in `refs`.
- Keep local secrets and environment-specific files in `docs/local-private`.
- Do not edit source directly inside the VM except for emergency recovery.

## VM Workflow

1. VM clones or pulls each required module repository from Host.
2. VM compiles and deploys.
3. Host records release tags and release notes.
