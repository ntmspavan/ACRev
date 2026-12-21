---
name: API Compatibility
description: Breaking contracts, serialization and API evolution.
globs: *
severity: high
enabled: true
---

# API Compatibility

- Compare changed public interfaces, schemas, response codes, defaults, CLI flags, and documented contracts with existing callers.
- Check backward compatibility for stored data, version skew, optional fields, error handling, and deprecations.
- Describe a specific existing caller or payload that would fail.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
