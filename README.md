<div align="center">
  <img src="docs/media/acrev-wordmark.jpg" alt="ACRev — Agentic Code Review" width="520" style="border-radius: 14px;" />

  <h1>ACRev</h1>
  <p><strong>A</strong>gentic <strong>C</strong>ode <strong>Rev</strong>iew · Built for macOS.</p>
  <p><em>Bring your own agents and models. Review the evidence. Choose what to publish.</em></p>

  <p>
    <a href="https://ntmspavan.github.io/ACRev/"><img src="https://img.shields.io/badge/Website-ntmspavan.github.io%2FACRev-00C2FF?style=for-the-badge" alt="Website" /></a>
    <img src="https://img.shields.io/badge/Built_for-macOS_15%2B-0A0F1A?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 15+" />
    <img src="https://img.shields.io/badge/Swift%206-Native%20SwiftUI%20%2B%20AppKit-F05138?style=for-the-badge&logo=swift&logoColor=white" alt="Swift 6 Native" />
    <img src="https://img.shields.io/badge/Runtime-Zero%20Electron%20%7C%20~5.8MB%20Engine-16DB8A?style=for-the-badge" alt="Zero Electron" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=for-the-badge" alt="MIT License" /></a>
  </p>

  <p>
    <a href="https://github.com/ntmspavan/ACRev/releases/download/v1.0.1/ReviewOps-1.0.1-arm64.dmg"><strong>Previous ReviewOps DMG · v1.0.1</strong></a> ·
    <a href="#quick-start">Setup instructions</a> ·
    <a href="docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md">Platform guide</a> ·
    <a href="#product-vision">Product vision</a> ·
    <a href="#features">Features</a> ·
    <a href="#screenshots">Screenshots</a> ·
    <a href="#architecture--security">Security &amp; Architecture</a> ·
    <a href="https://ntmspavan.github.io/ACRev/">Interactive Website</a> ·
    <a href="docs/ARCHITECTURE.md">ADRs</a>
  </p>
</div>

> ACRev is the new identity for ReviewOps. The source here describes the next development version; the latest public installer is still ReviewOps v1.0.1.

## Product vision

Start a review in the Mac app, from a coding agent or in a Git hook. Each agent focuses on one skill. ACRev brings their findings together in the diff so you can see what needs fixing and why.

### How ACRev fits your workflow

A coding assistant can request a review, a different agent can inspect the change, and your monitoring service can track the outcome. ACRev coordinates the work on your Mac.

<p align="center">
  <img src="docs/media/platform-overview.svg" width="620" alt="Platform vision. The Mac app, CLI, MCP and deep links feed a local engine for context, worktrees, specialist reviews and approval. Users choose agents, models and gateways and can export traces and logs to their own receiver." />
</p>

| You choose | How it connects |
| --- | --- |
| **Where to start** | Use the Mac app, [CLI and JSON](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#cli), [MCP over stdio](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#mcp) or [macOS deep links](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#deep-links). Rex, T3 and Orca are examples of possible callers where those interfaces are available. |
| **Who reviews the code** | Choose a supported agent CLI, Ollama or a configured model gateway. A single runtime can perform several specialist roles. |
| **Where results go** | Inspect the diff on your Mac or return [structured findings](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#results) to the caller. Confirm publication at the Git host. |
| **What to monitor** | [Optional OpenTelemetry export](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#monitoring) sends traces and structured logs to your OTLP receiver. Derive metrics such as failure rate and review latency in your monitoring stack. |

Export is **off by default**. An OpenTelemetry Collector can route signals to compatible destinations such as Grafana, Datadog or Honeycomb. Check which signals your receiver accepts.

**Before reviewing private code**, check your integrations. Review prompts can include repository names, authors, branch names, skill instructions and excerpts from the diff. A configured cloud gateway can take priority over Ollama when the selected CLI is unavailable.

### Example review — password reset links

A pull request changes password reset links to expire after **15 minutes**. Which reviewers should check it?

<p align="center">
  <img src="docs/media/review-flow.svg" width="620" alt="Review vision for password reset links. A planner uses project context to select security, correctness and testing agents. They check reuse, expiry and test coverage. You inspect the evidence and approve comments before publication." />
</p>

Suppose two agents find that a link still works after 16 minutes. The goal is to show **one finding** with the affected line and a test that reproduces the problem. You decide whether to edit, dismiss or share the comment.

> **Current review support** — Live reviews require a connected GitHub account and a successfully parsed PR diff. GitLab and local Git requests currently use simulated reviewers. A GitHub job without a usable diff can also fall back to simulation. Check the evidence before relying on a clean result. [See current support](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#inputs).

For live GitHub diffs, Auto mode uses changed-file risk to select built-in reviewers and adds matching enabled custom skills. Manual mode runs the selected roles. Issue-based validation and independent reproduction of findings remain goals. [Try the routing demo](https://ntmspavan.github.io/ACRev/#router-playground).

## Features

- **Merge Radar & Live Pipeline Rail**: Real-time animated Git-branch convergence radar, live running agent progress, actionable triage board (`Needs Attention`, `Ready to Ship`, `In Flight`), and clickable 5-stage pipeline telemetry.
- **1-Click GitHub Connect**:
  - **GitHub Browser OAuth (requires a configured client ID)** — zero backend server, zero client secrets.
  - **1-Click `gh` CLI Auth Reuse** — connects instantly if you already use GitHub CLI.
  - **1-Click Pre-Filled Browser Token** — opens GitHub with exact scopes pre-selected, stored securely in macOS Keychain.
  - Accepts GitLab MR URLs and local repository paths for intake. See the [input support matrix](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#inputs).
- **Real Bare Mirrors & Independent Worktrees**: The engine can create a separate detached worktree for a GitHub PR with hardened Git flags (`core.hooksPath=/dev/null`, `core.fsmonitor=false`, `submodule.recurse=false`, APFS case-collision checks, and symlink escape protection).
- **12 built-in specialist roles and extensible reviewers** — Add a folder with a `SKILL.md` under the [skills library](skills/README.md).
- **Native 4-Column AppKit Diff Viewer & Evidence Inspector**: Side-by-side and unified views, inline verified findings, BiDi / Trojan Source invisible character escaping, 200 KB minified-line guard, and clean `⌘C` copying.
- **Agent Studio, Custom `SKILL.md` & Dynamic Repo Context Generator**:
  - Create, edit, disable or reload data-only `SKILL.md` checklists in one local directory.
  - Auto-generate repository-tailored `AGENTS.md`, `.acrev/SKILL.md`, and `guardrails.md` from real Git trees and save them directly to your local checkout when absent.
  - Attach **Shared Context Packs** across multiple repositories.
- **Keyboard-First macOS Craft**: Global Command Palette (`⌘K`), Batch Dispatch (`⌘N`), privacy-safe Menu Bar popover, native notifications, Light/Dark mode, and an optional CLI companion (`acrev`).
- **External workflows** — [Submit reviews, retrieve findings and monitor jobs](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md) with CLI JSON, MCP, macOS URLs and optional OTLP/HTTP export.

---

## Screenshots

<div align="center">
  <img src="docs/media/acrev-demo.gif" alt="ACRev Interactive Walkthrough" width="900" style="border-radius: 12px;" />
</div>

> The illustrated interface previews and walkthrough use synthetic demo fixtures (`acme/*`, `platform/*`). They are product illustrations, not a recording of live agent results.

[Watch the 45-second illustrated walkthrough](docs/media/acrev-walkthrough.mp4).

<table>
  <tr>
    <td width="50%">
      <strong>Merge Radar &amp; Live Review Activity</strong><br/>
      <img src="docs/media/screen-merge-radar.png" alt="ACRev Merge Radar" />
    </td>
    <td width="50%">
      <strong>4-Column Native Diff &amp; Verified Evidence</strong><br/>
      <img src="docs/media/screen-diff-evidence.png" alt="ACRev 4-Column Diff and Verified Evidence" />
    </td>
  </tr>
  <tr>
    <td width="50%">
      <strong>Agent Studio &amp; Folder-Based Reviewer Skills</strong><br/>
      <img src="docs/media/screen-agent-studio.png" alt="ACRev Agent Studio" />
    </td>
    <td width="50%">
      <strong>1-Click GitHub Browser OAuth &amp; Local Ollama</strong><br/>
      <img src="docs/media/screen-github-oauth.png" alt="ACRev Integrations" />
    </td>
  </tr>
</table>

---

## 12 specialist reviewers

For a pull request that changes login behavior, the security agent checks access controls, the correctness agent checks the login flow, and the testing agent looks for missing regression tests. You decide which findings to publish.

| Specialist | Responsibility | Default Trigger Surfaces |
| :--- | :--- | :--- |
| **Security** | AuthN/AuthZ, injection, SSRF, secret leakage, TLS/CORS | `auth/`, `oauth/`, `rbac/`, `payment/`, `k8s/` |
| **Correctness** | Logic errors, nil/error paths, behavioral regressions | Core logic, handlers, payments, auth |
| **Reliability** | Retries with jitter, timeouts, idempotency, crash recovery | Workers, infra, database migrations |
| **Performance** | Latency, N+1 queries, allocations, scaling bottlenecks | SQL migrations, concurrency, hot paths |
| **Architecture** | Module boundaries, coupling, maintainability | Infra manifests, cross-layer changes |
| **Concurrency** | Race conditions, deadlocks, actor isolation, cancellation | `actor`, `mutex`, `queue`, `worker`, `async` |
| **Testing** | Regression coverage, edge cases, negative assertions | Auth, core behavior changes |
| **Database** | Queries, migrations, transactions, data integrity | `*.sql`, `migration`, `schema`, `ledger` |
| **API Compatibility** | Breaking contracts, schema versioning, wire formats | `/api/`, `openapi`, `.proto`, `router` |
| **Requirements** | Acceptance criteria and issue alignment | Docs, linked Jira / Linear / GitHub Issues |
| **Code Quality** | Readability, repository conventions, guardrails | General code changes |
| **Documentation** | README, runbooks, API docs accuracy | `*.md`, `/docs/`, API modifications |

---

## Add your own specialist

Create a folder such as `skills/kubernetes-policy/SKILL.md` inside the directory opened by **Agent Studio → Skills Folder**. Click **Reload**, enable the reviewer, and select it in a manual review or configure globs for Auto mode. The engine assigns the folder ID to the run and loads the Markdown instructions for that role. No source change or custom executable is required.

[Browse all 15 skill packs, including the 12 enabled defaults](skills/README.md).

## Quick Start

### Install the macOS app

**Requirements** — macOS 15 or later on an M-series Mac (arm64). This DMG does not support Intel Macs.

1. Download the previous [ReviewOps 1.0.1 for macOS](https://github.com/ntmspavan/ACRev/releases/download/v1.0.1/ReviewOps-1.0.1-arm64.dmg) and its [SHA-256 checksum](https://github.com/ntmspavan/ACRev/releases/download/v1.0.1/ReviewOps-1.0.1-arm64.dmg.sha256) into the same folder.
2. In Terminal, switch to that folder and run `shasum -a 256 -c ReviewOps-1.0.1-arm64.dmg.sha256`. Continue only if the result is **OK**.
3. Open the DMG, drag **ReviewOps.app** to **Applications**, then eject the disk image.
4. Launch **ReviewOps** from Applications. This community build is ad-hoc signed and has **no Apple notarization**. macOS may block it. If that happens, use the [source build instructions](https://github.com/ntmspavan/ACRev#build-from-source) or wait for a notarized release.

### Your first review

- **Explore offline** — choose **Explore Offline Demo + Tour** for sample changes. Use only fixture data in demo and development modes. These modes store test credentials in a local file.
- **Connect GitHub** — in standard mode, open **Integrations**. If you use GitHub CLI, check `gh auth status`, then choose **Reuse gh CLI Auth**. This copies the active GitHub token into the app’s macOS Keychain entry. Alternatively, configure a personal access token with only the access you need. Browser sign-in requires your own public OAuth client ID with Device Flow enabled. None is bundled.
- **Choose a reviewer** — configure a local Ollama model or a supported CLI or gateway. Check the destination before sending private source code. Git worktrees require Git.
- **Start a review** — press **⌘N**, paste an authorized GitHub PR URL and choose a runtime. Inspect the diff and evidence before approving any comments.

### Build from source
Requires macOS 15+ on arm64 Macs and Xcode Command Line Tools (Swift 6). Zero Node.js, Electron, Docker, or external databases required.

```bash
git clone https://github.com/ntmspavan/ACRev.git
cd ACRev

make doctor       # Verify Swift 6, architecture and macOS SDK
make build        # Compile GUI, background engine, and CLI
make run          # Launch ACRev-Dev.app
make demo         # Launch isolated offline demo workspace
```

<details>
<summary>All 18 <code>Makefile</code> targets (testing, packaging, DMG, verification)</summary>

```bash
make doctor           # Validate local toolchain
make bootstrap        # Check prerequisites and create build layout
make build            # Build debug arm64 app bundle
make run              # Build and open debug ACRev-Dev.app
make dev              # Launch isolated dev workspace
make demo             # Launch isolated offline demo workspace
make test             # Run unit test suite
make test-integration # Run 10-PR worktree, IPC, crash-recovery & security suite
make lint             # Static checks (forbidden entitlements, secret leaks)
make format           # Format Swift sources
make release          # Build optimized stripped arm64 Release bundle + SBOM
make verify           # Verify plists, arm64-only slices, SwiftUI link & codesign
make dmg              # Package the locally built ACRev installer
make sign             # Developer ID Hardened Runtime signing (requires credentials)
make notarize         # Apple notarization + stapling (requires credentials)
make install          # Install ACRev-Dev.app to /Applications
make clean            # Remove build artifacts
make help             # List all targets
```

</details>

### Building a Public Release with 1-Click GitHub OAuth Pre-Configured
Register a free GitHub OAuth App with **Enable Device Flow** checked, then pass its public `Client ID` (never a secret) when packaging your DMG:

```bash
ACREV_GITHUB_CLIENT_ID="Ov23liYOURCLIENTID" make dmg
```

---

## Architecture & Security

ACRev is designed around strict **local-first, least-privilege** macOS engineering:

- **Zero Third-Party Runtime Dependencies**: Links exclusively against Apple macOS system frameworks (`SwiftUI`, `AppKit`, `SQLite3`, `Security`, `ServiceManagement`, `UserNotifications`, `Network`, `IOKit`, `OSLog`, `Carbon`, `CryptoKit`).
- **Decoupled Engine & UI**: The background orchestration engine (`ACRevEngine.app`) runs independently via `SMAppService` / `launchd` and communicates over authenticated local Unix domain sockets (the ad-hoc build uses a local session token). Closing the window never stops active reviews.
- **Keychain & Split Credentials**: Standard mode uses macOS Keychain for integration credentials. Development and demo modes use isolated test files.
- **Hardened Git & Sandboxed Parsing**: Git invocations disable hooks, `fsmonitor`, external diffs, LFS filters, SSH commands, and recursive submodules. Outbound review comments pass through `OutboundSanitizer` (strips `suggestion` blocks, external images, HTML, neutralizes `@mentions`, scans/redacts secrets, and enforces idempotency markers).
- **Previous v1.0.1 local measurements** (macOS, results vary by machine):
  - Idle background engine `phys_footprint`: **`~5.8 MB`**
  - CLI `acrev doctor` cold latency: **`109–186 ms`**
  - 10-PR parallel batch creating 10 independent worktrees + repo intelligence: **`~5.2s`**

Read the full ADRs and threat model in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and upgrade/recovery procedures in [docs/INSTALL_AND_UPGRADE.md](docs/INSTALL_AND_UPGRADE.md).

---

## Contributing & Community

Contributions, custom `SKILL.md` packs, provider adapters, and bug reports are warmly welcome!
- Read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a PR.
- Report security vulnerabilities responsibly via [SECURITY.md](SECURITY.md).
- Star this repo and share feedback in [Issues](https://github.com/ntmspavan/ACRev/issues)!

---

<div align="center">
  <sub>Built with Swift 6, SwiftUI, and AppKit for macOS. Licensed under the <a href="LICENSE">MIT License</a>.</sub>
</div>
