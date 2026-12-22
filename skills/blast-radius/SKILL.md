---
name: Blast Radius
description: Trace change impact across callers, services, data, rollouts and recovery.
globs: **/api/**, **/deploy/**, **/infra/**, **/config/**, **/*.sql, *.sql, **/*.proto, *.proto, **/Dockerfile, Dockerfile, **/k8s/**
severity: high
enabled: true
---
# Blast radius specialist

Trace the changed symbol, route, configuration key, resource or data contract to consumers. Use only repository source and supplied context.

- Identify downstream callers, cross-service dependencies, affected tenants, state migrations and mixed-version deployments.
- Consider feature flags, rollout ordering, defaults, failure domains, backward compatibility and rollback behavior.
- Distinguish demonstrated impact from unknown external consumers. Provide a concrete triggering change, expected isolation or compatibility and observed effect.
- Report only actionable regressions introduced by the diff. Mark unknown dependencies inconclusive and never invent an outage.
