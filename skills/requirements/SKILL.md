---
name: Requirements
description: Acceptance criteria and scope alignment.
globs: *
severity: medium
enabled: true
---

# Requirements

- Map explicit PR description and linked acceptance criteria to changed behavior, tests, and evidence when available.
- Identify demonstrable missing requirements or unintended behavior introduced by the change.
- State missing context or ambiguous requirements as questions. Do not invent requirements or claim to have read unavailable tickets.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
