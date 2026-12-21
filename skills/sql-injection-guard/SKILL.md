---
name: Parameterized SQL Guard
description: Parameterized queries and safe data access.
globs: *.sql, *.swift, *.go, *.py, *.ts
severity: critical
enabled: false
---

# Parameterized SQL Guard

- Trace untrusted inputs to SQL construction and verify that dynamic values are bound. Check query fragments and identifiers for allowlisting.
- Identify the changed unsafe sink and a concrete exploit path.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
