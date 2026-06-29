# {{RELEASE_NAME}} Validation Checklist

- Customer: {{CUSTOMER_DISPLAY_NAME}}
- Customer code: `{{CUSTOMER_CODE}}`
- Task ID: `{{TASK_ID}}`
- Base ref: `{{BASE_REF}}`
- Target ref: `{{TARGET_REF}}`
- Policy level: `{{POLICY_LEVEL}}`
- Validation status: `pending`

## Reproduction conditions

- [ ] Document the condition, input, workflow, or log pattern that triggered this change.

## Root cause candidates

- [ ] List confirmed causes separately from assumptions.

## Before-change evidence

- [ ] Capture the command, log, screenshot, or file comparison used before the change.

## Change summary

- [ ] Summarize the intended code, configuration, BMIDE, AWC, or workflow change.

## Impact scope

- [ ] Identify affected modules, templates, workflows, integrations, and deployment paths.

## Test procedure

- [ ] Compile or build the affected module when applicable.
- [ ] Run the relevant unit, smoke, route, handler, or configuration test.
- [ ] Record any VM-side validation that must be completed by a human.

## Rollback procedure

- [ ] Confirm the previous tag, package, template, or configuration can be restored.
- [ ] Note deleted files that must be restored or removed during rollback.

## Operations handoff

- [ ] Confirm L6 production work remains human-approved and outside automated Codex execution.
