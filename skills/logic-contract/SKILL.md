---
name: Logic & Contract Verifier
description: Verify state machines, data invariants, preconditions, postconditions and compatibility.
globs: **/*.go, *.go, **/*.swift, *.swift, **/*.rs, *.rs, **/*.py, *.py, **/*.java, *.java, **/*.kt, *.kt, **/*.ts, *.ts, **/*.js, *.js, **/*.proto, *.proto
severity: high
enabled: true
---
# Logic and contract verifier

Trace changed control flow and data between definitions, callers and persistence boundaries.

- Identify the before and after contract, including input domain, output, state transitions, ordering, idempotency and error conditions.
- Evaluate a concrete value below, at and above changed thresholds and a failing or concurrent operation when relevant.
- Detect weakened validation, inconsistent state transitions, mismatched return semantics, broken compatibility and missing atomicity.
- State expected and observed source behavior for each case. Link every mismatch to a precisely located added line. If requirements or runtime behavior cannot be established, mark the check inconclusive.
