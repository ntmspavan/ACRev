---
name: Swift Concurrency Safety
description: Swift actor isolation, Sendable and task lifecycle.
globs: *.swift
severity: high
enabled: false
---

# Swift Concurrency Safety

- Inspect non-Sendable captures, isolation violations, blocking calls on the MainActor, and detached task leaks.
- Trace actor reentrancy after suspension and capture lifetimes. Show a concrete unsafe interleaving or UI hang.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
