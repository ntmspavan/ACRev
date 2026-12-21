---
name: Concurrency
description: Data races, deadlocks and task lifecycle.
globs: *
severity: high
enabled: true
---

# Concurrency

- Identify shared mutable state, simultaneous callers, lock ordering, actor isolation, and synchronization assumptions.
- Trace tasks, channels, queues and cancellation from creation to cleanup. Check reentrancy and cancellation after suspension.
- Provide a feasible interleaving or sequence demonstrating the race, deadlock, or leak.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
