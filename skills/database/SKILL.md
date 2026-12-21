---
name: Database
description: Query safety, schema migrations and transaction integrity.
globs: *
severity: high
enabled: true
---

# Database

- Check SQL parameterization, transaction boundaries, constraints, nullability, and concurrent writes.
- Trace migrations and rollbacks for existing rows, mixed-version deployments, long locks, and destructive changes.
- Explain how a specific query or data state can cause corruption, loss, or availability impact.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
