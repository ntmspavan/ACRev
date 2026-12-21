# Changelog

All notable changes to **ReviewOPS** are documented in this file.

## [1.0.0] - 2026-12-20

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
