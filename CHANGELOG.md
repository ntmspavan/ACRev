# Changelog

All notable changes to **ACRev** (formerly ReviewOPS) are documented here.

## [ACRev 1.1.0] - 2026-12-21

- Add integration discovery, synthetic review tests, runtime and model selection, and enterprise OIDC discovery.
- Add developer, open-source and enterprise routing preferences and four starter skills (Kubernetes, intent, blast radius and logic/contract verification).
- Validate structured reviewer output, behavior checks, diff evidence and worktree integrity; report incomplete reviews and nonzero CLI exit codes.
- Improve native review details and execution settings. Update documentation and illustrated product settings.
- Live validation: Antigravity CLI (`agy`), Codex, OpenCode with Ollama, and native Ollama completed live public GitHub PR reviews (including human-approved inline comment posting to GitHub). Claude Code and Gemini CLI ship as contract-tested adapters and require user sign-in.

## [ACRev 1.0.0] - 2026-12-21

- Rebranded the app, engine, CLI, website, documentation, and media as ACRev.
- Introduced the folder-based skill library with 12 enabled specialist roles and three optional packs.
- Added custom role selection, skill discovery, validation, saving and CLI/MCP skill IDs.
- Preserved legacy application data and credential identifiers for upgrades.
- Added parallel specialist execution with independent Git worktrees, public GitHub PR review without sign-in (subject to rate limits), and bounded local repository context.
- Require matching PR revision and usable diff for live review. Find and display cited changed lines and keep approval decisions and comment drafts local.
- Redesigned the README and website around a reproducible duplicate-refund review example with interactive failure scenarios.
- Documented the current support for live GitHub PRs, external telemetry and the reviewer's role in verifying findings.

ACRev releases use the tag prefix "acrev-v". Earlier ReviewOPS tags remain in the release history.

## [ReviewOPS 1.0.1] - 2026-12-20

- Updated the ReviewOPS wordmark to “Agentic PR Review” and clarified how each specialist contributes to a review.
- Updated onboarding, reviewer controls, product previews and model routing labels.
- Improved Swift 6 build compatibility for the demo fixtures and brand assets.

- Corrected OTLP span timestamps, separated live GitHub jobs from simulations in telemetry and limited exported source labels.
- Documented CLI, MCP and deep-link inputs, runtime limits and external monitoring.

## [ReviewOPS 1.0.0] - 2026-12-20

### Added
- Native macOS 15+ (`arm64`) SwiftUI + AppKit desktop application (`ReviewOps.app`) and DMG installer.
- Decoupled background orchestration engine (`ReviewOpsEngine.app`) with authenticated Unix domain socket IPC and `SMAppService` / `launchd` support.
- **Merge Radar** flagship workspace with custom animated Git-branch convergence radar, live running agent cards, clickable 5-stage pipeline rail, and 3-column triage board.
- **1-Click GitHub Connect**: RFC 8628 Browser OAuth Device Flow, `gh` CLI auth reuse, and 1-click pre-filled browser token flow.
- Real GitHub bare mirror cloning + isolated detached worktrees per PR (`GitWorktreeManager`) with hardened Git flags and APFS case-collision protection.
- Live specialist execution (`LiveAgentRunner`) supporting **Antigravity CLI (`agy`)**, **Local Ollama**, **Claude Code**, **Codex**, **Gemini CLI**, **OpenCode**, and **OpenAI / Anthropic / LiteLLM / Custom HTTPS gateways**.
- **Native 4-Column AppKit Diff Viewer** with BiDi escaping, 200 KB minified-line guard, verified inline findings, relative timestamps, sorting, and dynamic repo/author filters.
- **Agent Studio** with 12 configurable P0 specialist reviewers, custom `SKILL.md` builder persisted in SQLite, **Shared Context Packs**, and **Dynamic Per-Repo Context Generator** (`AGENTS.md`, `.reviewops/SKILL.md`, `guardrails.md`) with save-to-local-repo support.
- Optional **CLI Companion (`reviewops`)**, privacy-safe Menu Bar popover, Command Palette (`⌘K`), and opt-in external OpenTelemetry (OTLP/HTTP) export.
