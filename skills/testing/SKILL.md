---
name: Testing
description: Regression coverage and missing edge cases.
globs: *
severity: medium
enabled: true
---

# Testing

- Map each changed behavior to meaningful assertions, including failure paths and boundary values.
- Look for brittle mocks, tests that cannot fail for the targeted defect, and missing regression coverage for high-risk changes.
- Propose a focused deterministic test with a specific expected outcome.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
