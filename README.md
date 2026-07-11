# DXT Host Workflow

This repository manages the Host-centered workflow for customer VM development.

## Layout

- `customers/<customer>`: customer workspace opened in VSCode
- `customers/<customer>/repo/<module>`: nested Git repository per module
- `customers/<customer>/git/<module>.git`: local bare remote for Host push and VM clone/pull
- `customers/<customer>/baseline`: baseline snapshots for comparison
- `customers/<customer>/issues/_temp`: temporary intake folder for new customer issue files
- `customers/<customer>/issues/yyyy-MM-dd-<slug>`: active per-issue working folder created from `_temp`
- `customers/<customer>/issues/closed/yyyy-MM-dd-<slug>`: completed issue archive
- `customers/<customer>/issues/canceled/yyyy-MM-dd-<slug>`: canceled issue archive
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
4. For a new customer issue, place related files in `customers/<customer>/issues/_temp`, then tell Codex `이슈 만들어줘`.
5. Codex analyzes `_temp`, calls `scripts/New-CustomerIssue.ps1`, moves the files into the issue folder's `source/` subfolder, creates `evidence/`, and leaves `_temp` empty for the next intake.
6. When work is complete, call `scripts/Set-CustomerIssueStatus.ps1` with `-Status Closed` and a non-empty reason; the full issue folder moves to `issues/closed`.
7. When work is abandoned, call the same script with `-Status Canceled` and a non-empty reason; the full issue folder moves to `issues/canceled`.
8. Archived issues are not reopened or reclassified. Put required source material in `_temp` and create a new issue for follow-up work.
9. Commit and tag per module repository.
10. Export a release package with `scripts/Export-ReleasePackage.ps1` when file-level deployment evidence is needed.
11. In the VM, clone or pull the Host module bare remotes, then compile and deploy.

`release` is a generated artifact. It is not a standalone Git repository.
The root repository ignores `customers/**`; customer workspace files are local/generated, while each module repository is committed and pushed independently.

Generated customer workspaces include `AGENTS.md` boundary rules. Release packages include `manifest.json`, `release-notes.md`, and `validation-checklist.md` so validation and rollback evidence stay with the file package.
