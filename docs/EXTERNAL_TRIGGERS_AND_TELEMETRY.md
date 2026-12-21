# External Triggers & Telemetry Architecture (Orca, T3, Rex, IDEs, MCP & OTLP)

**Core Product Rule:** ReviewOPS is **100% standalone** — users never need Orca, T3, Rex, any specific IDE, Docker, or a hosted SaaS backend to use ReviewOPS.

At the same time, developers shouldn't have to abandon their favorite coding environments. ReviewOPS acts as the **universal local macOS review engine** that any external workspace, coding agent, IDE, terminal, or Git hook can trigger locally — while forwarding sanitized OpenTelemetry **traces** and **structured logs** to your configured observability endpoints.

---

## Architecture Overview

```text
  Orca · T3 · Rex · Cursor · Antigravity · VS Code · Zed · Ghostty · Git Hooks · Raycast
                    │                      │                       │
         [1. Universal CLI]     [2. Stdio MCP Server]    [3. reviewops:// URL]
           reviewops review       reviewops mcp-serve     reviewops://review?...
                    └──────────────────────┼───────────────────────┘
                                           ▼
                   Authenticated Local AF_UNIX Socket (0600, getpeereid)
                                           ▼
                    ReviewOPS Standalone Engine (SMAppService / launchd)
                (Bare Mirrors · Isolated Worktrees · 12 Specialists · SQLite)
                                           │
                      ┌────────────────────┴────────────────────┐
                      ▼                                         ▼
           Native macOS SwiftUI App               External OTLP/HTTP Endpoint
           (Human Approval & Publish)         (/v1/traces + /v1/logs — Opt-In Only)
                                               Grafana · Datadog · Honeycomb ·
                                               Langfuse · Jaeger · OTel Collector
```

---

## 1. Universal CLI Trigger (Orca, T3, Rex, Terminals, Git Hooks)

Install the bundled CLI symlink once (`~/.local/bin/reviewops`) from Onboarding or Integrations, then invoke from any coding tool or terminal:

```bash
# Trigger review on uncommitted changes from Rex, Orca, or T3 and wait for JSON result
reviewops review --repo . --uncommitted --source rex --wait --json

# Trigger review on a branch diff (exits 2 if BLOCKED / critical findings found — ideal for pre-push)
reviewops review --repo . --branch main..HEAD --source orca --wait

# Trigger review on a GitHub PR / GitLab MR URL asynchronously
reviewops trigger https://github.com/owner/repo/pull/42 --source t3 --agent agy
```

Exit codes when `--wait` is set:
- `0` — Clean or advisory-only completion
- `2` — Blocking / critical findings detected (safe gate for Git `pre-push` hooks or agent loops)
- `1` — Execution or IPC error

---

## 2. Native Stdio MCP Server (`reviewops mcp-serve`)

Any MCP-compatible agent or IDE (**Orca, T3, Rex, Antigravity, Cursor, Claude Code, Zed, VS Code**) can register ReviewOPS with zero extra servers or open ports:

```json
{
  "mcpServers": {
    "reviewops": {
      "command": "/Users/<you>/.local/bin/reviewops",
      "args": ["mcp-serve"]
    }
  }
}
```

Exposed MCP tools:
- `reviewops_trigger_review` — Trigger review on a PR/MR URL or local `repoPath`, tagged with `source` (`orca`, `t3`, `rex`, etc.)
- `reviewops_get_review` — Poll status, gate verdict, and verified diff findings
- `reviewops_list_reviews` — Inspect recent reviews across repositories
- `reviewops_service_status` — Engine health, queue depth, and local memory footprint

---

## 3. Native macOS Deep Links (`reviewops://`)

Registered via `CFBundleURLTypes` in `ReviewOps.app/Contents/Info.plist`:

```bash
# Trigger a PR review from Raycast, browser bookmarklets, or workspace buttons
open "reviewops://review?url=https://github.com/owner/repo/pull/42&source=orca"

# Trigger a local repository review
open "reviewops://review?repo=/path/to/repo&mode=uncommitted&source=rex"

# Jump directly to an existing review job
open "reviewops://open?job=job-1234abcd"
```

**Security Boundary:** Deep links strictly trigger read-only reviews or UI navigation. They can **never** publish comments to GitHub/GitLab, modify credentials, or execute arbitrary shell commands.

---

## 4. External OpenTelemetry Traces & Structured Logs (`/v1/traces` + `/v1/logs`)

ReviewOPS intentionally does **not** build an internal tracing studio or time-series database. Instead, when enabled in **Settings → Telemetry**, `OTLPExporter` forwards both:
- **OTLP/HTTP Traces** → `<endpoint>/v1/traces`
- **OTLP/HTTP Structured Logs** → `<endpoint>/v1/logs`

Strict privacy allowlist (`OTLPExporter.allowedAttributeKeys`):
- Allowed metadata: `reviewops.job_status`, `reviewops.gate_status`, `reviewops.agent_role`, `reviewops.agent_kind`, `reviewops.findings_count`, `reviewops.duration_ms`, `reviewops.attempt`, `reviewops.trigger_source`, `reviewops.input_tokens`, `reviewops.output_tokens`, `reviewops.worktree_isolated`.
- **Never exported**: source code, diffs, prompts, file contents, repository secrets, or Keychain tokens.
