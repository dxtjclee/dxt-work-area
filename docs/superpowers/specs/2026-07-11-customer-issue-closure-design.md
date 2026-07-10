# Customer Issue Closure Design

## Goal

Allow each customer workspace to archive completed and canceled issues outside the active issue list while preserving the full issue folder as an immutable record.

## Scope

- Add `closed` and `canceled` archive folders under every customer `issues` directory.
- Keep active issues directly under `issues`.
- Support only `Open -> Closed` and `Open -> Canceled` transitions.
- Record the new status, processing date, and reason for newly processed issues.
- Automatically migrate existing issues whose README status is `Completed` into `closed`.
- Do not support reopening or moving issues between archive states.
- When follow-up work is needed, restore the relevant source material to `_temp` and create a new issue.

## Directory Model

```text
customers/<customer>/issues/
|-- _temp/
|-- _template/
|-- closed/
|-- canceled/
`-- yyyy-MM-dd-<slug>/
```

The direct issue directories represent active work. Closing or canceling an issue moves the entire issue directory, including its source files, evidence, request, analysis, and worklog, into the matching archive folder.

The names `_temp`, `_template`, `closed`, and `canceled` are reserved and cannot be processed as issue names.

## Status Transition Command

Add `scripts/Set-CustomerIssueStatus.ps1` with this interface:

```powershell
.\scripts\Set-CustomerIssueStatus.ps1 `
    -Customer <customer-code> `
    -Issue <issue-directory-name> `
    -Status <Closed|Canceled> `
    -Reason <processing-reason> `
    [-Date <yyyy-MM-dd>] `
    [-Root <repository-root>]
```

`Customer`, `Issue`, `Status`, and `Reason` are mandatory. `Date` defaults to the current local date. The command accepts only an active issue directory located directly below the selected customer's `issues` directory.

For a newly processed issue, the command updates the README metadata before archiving it:

```markdown
- Status: Closed
- Processed: 2026-07-11
- Reason: Reindexing completed and normal behavior was verified.
```

Canceled issues use `Status: Canceled` with the same `Processed` and `Reason` fields. Existing occurrences of these metadata fields are replaced rather than duplicated.

## Validation and Failure Handling

Before changing data, the status command validates:

- The customer exists in `config/customers.json` and has a safe path-segment code.
- The issue name is a single safe directory name and is not reserved.
- The source issue is a direct child of `issues`.
- The requested status is exactly `Closed` or `Canceled`.
- The reason is not empty or whitespace.
- The date uses `yyyy-MM-dd` format.
- The issue contains `README.md`.
- The destination archive does not already contain the same issue name.

The operation preserves the original README content. If metadata update or directory movement fails, it restores the original README and leaves or returns the issue to its original active path. A partial transition must produce an error that identifies both the original failure and any rollback failure.

## New Issue Naming

`scripts/New-CustomerIssue.ps1` continues creating active issues directly under `issues`, but its uniqueness check covers all three possible locations:

- `issues/<issue-name>`
- `issues/closed/<issue-name>`
- `issues/canceled/<issue-name>`

If the base dated slug exists in any location, the generator tries `-02`, `-03`, and subsequent suffixes until the name is unique across the customer workspace.

## Workspace Generation and Documentation

`scripts/New-CustomerWorkspace.ps1` ensures that `issues/closed` and `issues/canceled` exist for both new and existing customer workspaces. After creating those folders, it performs the legacy migration described below. Re-running the generator remains idempotent and does not overwrite customer-specific issue templates or unrelated content.

The managed Issue Intake sections in the customer README and AGENTS templates document:

- Active issues remain directly under `issues`.
- Completion invokes `Set-CustomerIssueStatus.ps1` with `Closed` and a reason.
- Cancellation invokes the same command with `Canceled` and a reason.
- Archived issues are not reopened or transitioned again.
- Follow-up work is started as a new issue through `_temp`.

The root README documents the same directory model and lifecycle at repository level.

## Existing Data Migration

The legacy migration is an automatic, idempotent part of `New-CustomerWorkspace.ps1`. It inspects only direct issue directories under the selected customer's `issues` root, excluding the four reserved directories. Applying the workspace generator to all five configured customers therefore creates the archive structure and migrates their completed issues without a separate manual migration command.

For an existing issue whose README contains `Status: Completed`:

- Change the status to `Closed`.
- Do not add `Processed` or `Reason` metadata.
- Move the complete issue directory into `closed`.

Issues with `Status: Open`, missing status, or any other status remain active. Existing contents under `closed` and `canceled` are not modified. The current workspace inspection identified four `Completed` issues for migration.

## Test Strategy

Extend `scripts/Test-WorkflowAutomation.ps1` using test-first changes that verify:

- New and regenerated customer workspaces contain `closed` and `canceled`.
- Closing an active issue updates its status, processing date, and reason, then moves it to `closed`.
- Canceling an active issue performs the equivalent operation under `canceled`.
- The source path no longer exists after a successful transition.
- Empty reasons, invalid statuses, invalid dates, unsafe issue names, reserved names, missing README files, missing issues, and duplicate destinations are rejected without data loss.
- A simulated post-update movement failure restores the original README and active location.
- Already archived issues cannot be processed again.
- New issue names remain unique across active, closed, and canceled locations.
- Migration moves only legacy `Completed` issues, normalizes their status to `Closed`, and does not add processing date or reason.
- Workspace regeneration and managed documentation updates remain idempotent.

After automated tests pass, run `git diff --check`. Then apply workspace generation and migration to the real customer directories and verify that all configured customers have both archive folders, the four legacy completed issues are under `closed`, and active issues remain directly under `issues`.

## Non-Goals

- Reopening archived issues.
- Moving an issue from `closed` to `canceled` or vice versa.
- Deleting archived issues.
- Introducing an `open` or `waiting` directory.
- Inferring a processing date or reason for legacy completed issues.
- Changing the contents of source or evidence files during a status transition.
