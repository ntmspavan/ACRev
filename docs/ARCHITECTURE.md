# ReviewOps — Architecture Overview

See the [platform guide](EXTERNAL_TRIGGERS_AND_TELEMETRY.md) for the product vision, live versus simulated inputs, agent and IDE triggers, review results and telemetry setup.

## Stack & Process Model
- **UI**: Native SwiftUI + AppKit (`ReviewOps.app/Contents/MacOS/ReviewOps`), arm64 Macs only. Zero Electron/Tauri/React/WebView.
- **Engine**: Nested background-only helper app (`Contents/Helpers/ReviewOpsEngine.app/Contents/MacOS/reviewops-engine`) registered via `SMAppService.agent` (`BundleProgram`), allowing `UNUserNotificationCenter` delivery when the desktop window is closed and giving ReviewOps a proper Login Items identity.
- **CLI Companion**: Thin IPC client (`Contents/Resources/bin/reviewops`, avoiding macOS APFS case-collision with `Contents/MacOS/ReviewOps`) supporting `--json`, `--dev`, and `--demo`.
- **IPC**: Authenticated local Unix domain socket (`0700` dir, `0600` socket, Darwin `sun_path <= 103` byte guard) with `getpeereid` UID check + `LOCAL_PEERTOKEN` audit-token Team ID validation in Release builds.
- **Storage**: Single-writer SQLite (`libsqlite3`) with `WAL`, `foreign_keys=ON`, `synchronous=FULL`, `fullfsync=ON`, `secure_delete=ON`, and `VACUUM INTO` pre-migration backups. Bare git mirrors and worktrees live in `Application Support/ReviewOps/repos` & `worktrees` (never `Caches/`) with Time Machine and Spotlight exclusions.
- **Credentials**: File-based login Keychain owned solely by the engine in Release builds; isolated `0600` dev secret store in `--dev`/`--demo`/test builds so ad-hoc builds never prompt-loop.
- **Diff Viewer**: Single 4-column virtualized AppKit `NSTableView` (`old gutter | old code | new gutter | new code`) with spacer rows (zero vertical drift), dynamic semantic token colors, 200 KB minified-line guard, visible BiDi/Trojan Source escaping, and clean `Cmd+C`.
- **Security**: Default reviewer is engine-native and no-shell (read-only worktree tools). External CLIs (`claude`, `codex`) are opt-in Tier 2. Unattended publish is opt-in per numeric `repo_id`, blocks forks/drafts, strips `suggestion` blocks/images/HTML, neutralizes `@mentions`, scans secrets, and reconciles `<!-- reviewops:idem:<hash> -->` markers before retry.
- **Telemetry**: Pure-Swift OTLP/HTTP exporter, off by default, strict attribute allowlist & redaction. No internal tracing studio.
