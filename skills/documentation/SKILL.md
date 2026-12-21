---
name: Documentation
description: Accuracy of user-facing docs and runbooks.
globs: *
severity: low
enabled: true
---

# Documentation

- Compare changed flags, endpoints, behavior and migration requirements with associated documentation.
- Flag misleading instructions, incorrect examples, and omissions that prevent users from upgrading or operating safely.
- Provide the specific mismatched code and documentation reference.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
