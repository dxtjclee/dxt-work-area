# DXT Host Workflow

This repository manages the Host-centered workflow for customer VM development.

## Layout

- `customers/<customer>`: customer workspace opened in VSCode
- `customers/<customer>/repo/<module>`: nested Git repository per module
- `customers/<customer>/baseline`: baseline snapshots for comparison
- `customers/<customer>/release`: generated release packages
- `customers/<customer>/refs`: customer reference documents
- `customers/<customer>/docs`: customer notes, architecture, and release history
- `siemens`: common Teamcenter, Active Workspace, BMIDE, and support knowledge
- `scripts`: workspace automation
- `templates`: generated file templates
- `config/customers.json`: customer registry
- `config/policies/default_policy.json`: default action approval policy

## Default Workflow

1. Create or update a customer workspace with `scripts/New-CustomerWorkspace.ps1`.
2. Open the customer folder with `scripts/Open-CustomerWorkspace.ps1`.
3. Work inside the relevant module repository under `repo/<module>`.
4. Commit and tag per module repository.
5. Export a release package with `scripts/Export-ReleasePackage.ps1` when file-level deployment evidence is needed.
6. In the VM, clone or pull the Host module repositories, then compile and deploy.

`release` is a generated artifact. It is not a standalone Git repository.
The root repository ignores `customers/**`; customer workspace files are local/generated, while each module repository is committed and pushed independently.

Generated customer workspaces include `AGENTS.md` boundary rules. Release packages include `manifest.json`, `release-notes.md`, and `validation-checklist.md` so validation and rollback evidence stay with the file package.
