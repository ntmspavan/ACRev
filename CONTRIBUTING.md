# Contributing to ReviewOPS

Thank you for your interest in contributing to **ReviewOPS**! We welcome bug fixes, native macOS UI refinements, provider adapters, specialist `SKILL.md` packs, documentation improvements, and performance optimizations.

## Non-Negotiable Principles

Before submitting a PR, please ensure your change respects ReviewOPS's core principles:

1. **Native macOS First**: Swift 6, SwiftUI, and AppKit only — no Electron, WebView UI, or browser-based frontends.
2. **Local-First & Zero Mandatory Infrastructure**: Never require Docker, Kubernetes, hosted SaaS backends, or external databases for normal operation.
3. **Human Approval Gate**: Never auto-publish review comments to remote Git hosts without explicit user approval (or opt-in allowlisted repo controls).
4. **No Plaintext Secrets**: Tokens and API keys must live strictly in macOS Keychain / `SecretStore`, never in SQLite, JSON config, logs, or OTLP attributes.
5. **No Fabricated Findings or Benchmarks**: Never invent fake findings or synthetic benchmark metrics.

## Local Development Setup

```bash
git clone https://github.com/ntmspavan/reviewops.git
cd reviewops

make doctor
make test
make test-integration
make build
make run
```

## Pull Request Checklist

- [ ] `make test` passes (100% unit tests green).
- [ ] `make test-integration` passes (worktree isolation, IPC auth, secret sweep, crash recovery).
- [ ] `make release && make verify` passes on macOS (`arm64`-only, `SwiftUI` linked, valid plists, zero forbidden entitlements).
- [ ] No personal repositories, credentials, or `.build/` / `build/` files included in the diff.
- [ ] New UI flows work cleanly in both Light and Dark macOS appearance modes.
