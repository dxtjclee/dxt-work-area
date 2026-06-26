# Knowledge Management

## Customer Separation

- Open and work from **one customer workspace per Codex session**.
- Treat a session’s active workspace root as the primary boundary:
  - module-level: `customers/<customer>/repo/<module>`
  - customer workspace: `customers/<customer>`
- In durable notes and observations, always include customer and module context as tags/concepts so cross-customer knowledge does not bleed.
- Keep sensitive customer details out of any common knowledge space; store them only in local-only folders like `docs/local-private`.

## agentmemory

`agentmemory` is a local memory server.

- It runs as a shared/default instance by default, so separation is mostly operational, not infrastructural.
- Separation controls:
  - one-customer-per-session discipline
  - explicit workspace path scoping (`customers/<customer>` roots and `customers/<customer>/repo/<module>`)
  - explicit customer/module concepts/tags in stored observations
  - avoiding sensitive data in memory
- Do not store customer credentials, server IPs, certificates, private/internal URLs, or account data in `agentmemory`.
- If stricter isolation is required, we can review a dedicated `agentmemory` instance/port model per customer in a follow-up.

## understand-anything

`understand-anything` writes its graph output at:

- `.understand-anything/knowledge-graph.json` under the analyzed target directory.

Use these scopes:

- `customers/<customer>/repo/<module>`: module-graph scope for implementation and code-level reasoning.
- `customers/<customer>`: customer workspace graph scope for cross-module integration context.
- `siemens/knowledge_base`: common solution graph scope for reusable Siemens knowledge.

For Siemens:

- Use curated wiki-style markdown in `siemens/knowledge_base` as source material.
- Raw manuals or support exports should be summarized into curated markdown before graphing.

## docs/local-private

- Use `docs/local-private` under the customer workspace for deployment notes, private endpoints, and any environment-specific notes.
- This path is intentionally ignored by git in the repo baseline rules and is for local-only evidence/reference.
- Keep these files out of `agentmemory` and out of committed documentation.
