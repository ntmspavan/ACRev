---
name: Performance
description: Latency, allocation and scaling regressions.
globs: *
severity: medium
enabled: true
---

# Performance

- Follow the changed hot path and look for repeated network or database calls, unbounded work, or unnecessary allocation.
- Check cache invalidation, pagination, batching, indexes, and blocking calls in asynchronous or UI code.
- State the input size or workload where the regression appears and why the change increases cost.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
