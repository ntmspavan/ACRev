---
name: Reliability
description: Failure handling, retries and recovery.
globs: *
severity: high
enabled: true
---

# Reliability

- Trace timeout, retry, cancellation, and partial failure paths. Verify bounded retries with backoff and idempotency where operations have side effects.
- Inspect restart safety, cleanup, ordering of durable writes, resource limits, and graceful degradation.
- Show a concrete failure sequence and user-visible consequence.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
