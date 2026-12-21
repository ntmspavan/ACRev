---
name: Code Quality
description: Maintainability, conventions and clarity.
globs: *
severity: medium
enabled: true
---

# Code Quality

- Look for duplicated state or logic, unnecessary indirection, unreachable code, and misleading error handling that have tangible consequences.
- Check actual repository conventions and preserve public behavior.
- Avoid style-only suggestions that linters can handle. Explain the concrete maintenance or correctness hazard.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
