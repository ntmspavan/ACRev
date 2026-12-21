---
name: Correctness
description: Logic and behavioral regressions.
globs: *
severity: high
enabled: true
---

# Correctness

- Trace modified control flow from concrete caller inputs through outputs and state transitions. Check boundary conditions, nullability, type conversions, and error propagation.
- Identify reachable behavior that differs from the API contract or requirements. Check resource cleanup and partial failure paths.
- Describe a specific counterexample and the changed line that introduces the defect.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
