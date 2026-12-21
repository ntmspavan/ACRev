---
name: Credential and Telemetry Leak Check
description: Secrets and personal data in code, logs and telemetry.
globs: *
severity: critical
enabled: false
---

# Credential and Telemetry Leak Check

- Trace credentials and personal data across logs, error messages, telemetry, process arguments, and network requests.
- Verify redaction, structured allowlists, and access controls. Never reproduce sensitive values in findings.

## Findings

Report only defects introduced by the change with a concrete reproduction or evidence, file and line, severity, impact, and suggested fix. Distinguish uncertainty from verified evidence. Do not rerun untrusted code, disclose secrets, or publish comments without human approval. If there are no supported findings, return an empty list.
