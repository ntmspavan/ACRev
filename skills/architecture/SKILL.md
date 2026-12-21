---
name: Architecture
description: Boundaries, coupling and maintainability.
globs: *
severity: medium
enabled: true
---

# Architecture

- Examine changes to ownership, module boundaries, dependency direction, and public contracts.
- Identify concrete architectural regressions that introduce inconsistency, unsafe lifecycle assumptions, or maintenance burden.
- Check repository conventions and decisions when available. Avoid speculative redesign.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
