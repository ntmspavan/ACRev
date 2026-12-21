---
name: Security
description: Authentication, authorization, injection and credential safety.
globs: *
severity: critical
enabled: true
---

# Security

- Trace attacker-controlled input to sensitive sinks including SQL, shell commands, templates, paths, network requests, and deserialization.
- Check authentication and authorization on every changed route, token scope, signature verification, and isolation boundary.
- Inspect changes for credentials, personal data in logs or telemetry, unsafe redirects, and dangerous defaults. Explain the prerequisites and impact.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
