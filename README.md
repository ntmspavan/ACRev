<div align="center">
  <img src="docs/media/acrev-icon.png" width="72" alt="" />
  <h1>ACRev</h1>
  <p><strong>A</strong>gentic <strong>C</strong>ode <strong>Rev</strong>iew for macOS</p>
  <h2>A second opinion before you merge.</h2>
  <p>Paste a GitHub PR link. ACRev runs your coding agent through several focused reviews in parallel.<br />Check each finding beside the changed code and decide what to share.</p>
  <p><a href="docs/media/acrev-walkthrough.mp4"><strong>▶ Watch the 45-second illustrated demo</strong></a> · <a href="#install-with-homebrew">Install with Homebrew</a> · <a href="https://github.com/ntmspavan/ACRev/releases/tag/acrev-v1.0.0">Download DMG</a> · <a href="#review-workflow">How it works</a> · <a href="skills/README.md">Reviewer skills</a></p>
</div>

## Why ACRev?

**Already using CodeRabbit or GitHub Actions?** Keep your checks. When a PR touches payments, ask your own coding agent to review it from several angles before you approve. ACRev runs the reviews in parallel and puts the results next to the diff on your Mac.

### One $80 refund. Two payouts. Both tests green.

A PR adds one retry when the payment gateway times out. The tests cover a normal refund and a timeout **before** the gateway pays. What happens if the gateway pays **and then** its reply gets lost?

<p align="center">
  <a href="docs/REFUND_REVIEW.md"><img src="docs/media/refund-review.svg" width="760" alt="Example PR. The first $80 payout succeeds, but the response is lost. A retry uses a new key and pays another $80. The ledger records $80 while the gateway paid $160." /></a>
</p>

In a controlled review, **Reliability** flagged the new key on each attempt. **Testing** also raised the risk of a duplicate refund on the first run. A separate test confirmed the gateway paid $160 while the ledger showed $80.

**The comment worth leaving on [worker.py, line 14](Tests/Fixtures/refund-retry/worker.py#L14)**

> Can we reuse `refund.id` across retries? If the first response gets lost after payout, a new key refunds the customer twice. Please add a test that drops the first response and checks the gateway paid exactly $80.

Why use the refund ID? The same order can have two legitimate partial refunds. Using the order ID would block the second one.

[Run the example and inspect the reviewer results](docs/REFUND_REVIEW.md) · [See a second example](docs/REVIEW_EXAMPLE.md)

> **ACRev 1.0.0** brings the renamed app and new review workflow to macOS. Live reviews support GitHub PRs. GitLab, local Git reviews and posting comments to GitHub are planned.

## Review workflow

| Step | What happens |
| --- | --- |
| **1. Queue PRs** | Paste a GitHub link or add several PRs from different repositories. |
| **2. Choose an agent** | Use Claude Code, Codex CLI, Gemini CLI, OpenCode, Ollama or a configured model gateway. |
| **3. Choose the checks** | Pick from [12 default specialists](#12-specialist-reviewers), add a Markdown skill or let ACRev select reviewers based on changed files. |
| **4. Run in parallel** | Each specialist gets its own Git worktree at the PR revision. Your working directory stays untouched. |
| **5. Check the evidence** | Open the diff and inspect the cited line. A line match tells you where to look. Verify the behavior with a test. |
| **6. Decide what to share** | Approve or dismiss findings locally. Preview your comments and share them yourself on GitHub. |

## Quick Start

**Requirements** — macOS 15 or later on an M-series Mac (arm64).

### Install with Homebrew

With Homebrew and the Xcode Command Line Tools (Swift 6) available, run:

```sh
brew install ntmspavan/tap/acrev
acrev-app
```

The [ACRev tap](https://github.com/ntmspavan/homebrew-tap) builds the app from checksum-verified release source and installs the CLI on your PATH. It uses a local ad-hoc signature and requires no paid Apple Developer account. Use `acrev-app --demo` to explore offline, or `brew upgrade ntmspavan/tap/acrev` after stopping the app and its background engine.

### Download the DMG

1. Download [ACRev 1.0.0 for macOS](https://github.com/ntmspavan/ACRev/releases/download/acrev-v1.0.0/ACRev-1.0.0-arm64.dmg) and its [SHA-256 checksum](https://github.com/ntmspavan/ACRev/releases/download/acrev-v1.0.0/ACRev-1.0.0-arm64.dmg.sha256) into the same folder.
2. In Terminal, switch to that folder and run `shasum -a 256 -c ACRev-1.0.0-arm64.dmg.sha256`. Continue only if the result is **OK**.
3. Open the DMG, drag **ACRev.app** to **Applications**, then eject the disk image.
4. Launch **ACRev** from Applications. This community build is ad-hoc signed and has **no Apple notarization**. macOS may block it. If that happens, use [Homebrew](#install-with-homebrew) or the [source build instructions](#build-from-source).

If you have ReviewOps installed, follow the [upgrade guide](docs/INSTALL_AND_UPGRADE.md#upgrading-from-reviewops) before opening ACRev.

### Your first review

- **Explore offline** — choose **Explore Offline Demo + Tour** for sample changes. Use only fixture data in demo and development modes. These modes store test credentials in a local file.
- **Start with a public PR** — ACRev can fetch public PRs without GitHub sign-in, subject to rate limits. For a private repository in standard mode, open **Integrations**. If you use GitHub CLI, check `gh auth status`, then choose **Reuse gh CLI Auth**. This copies the active GitHub token into the app’s macOS Keychain entry. Alternatively, configure a personal access token with only the access you need. Browser sign-in requires your own public OAuth client ID with Device Flow enabled. None is bundled.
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
make lint             # Run Swift formatting checks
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

### Configure browser sign-in for your build
Register a free GitHub OAuth App with **Enable Device Flow** checked, then pass its public `Client ID` (never a secret) when packaging your DMG:

```bash
ACREV_GITHUB_CLIENT_ID="Ov23liYOURCLIENTID" make dmg
```

---

## Screenshots

> The illustrated interface previews and walkthrough use synthetic demo fixtures (`acme/*`, `platform/*`). They are product illustrations, not a recording of live agent results.

<table>
  <tr>
    <td width="50%">
      <strong>Merge Radar &amp; Live Review Activity</strong><br/>
      <img src="docs/media/screen-merge-radar.png" alt="ACRev Merge Radar" />
    </td>
    <td width="50%">
      <strong>Diff and finding locations</strong><br/>
      <img src="docs/media/screen-diff-evidence.png" alt="ACRev diff and finding locations" />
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

For a pull request that changes login behavior, the security agent checks access controls, the correctness agent checks the login flow, and the testing agent looks for missing regression tests. You decide which findings to share.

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
| **Requirements** | Acceptance criteria and issue alignment | Docs and supplied acceptance criteria |
| **Code Quality** | Readability, repository conventions, guardrails | General code changes |
| **Documentation** | README, runbooks, API docs accuracy | `*.md`, `/docs/`, API modifications |

---

## Add your own specialist

Create a folder such as `skills/kubernetes-policy/SKILL.md` inside the directory opened by **Agent Studio → Skills Folder**. Click **Reload**, enable the reviewer, and select it in a manual review or configure globs for Auto mode. The engine assigns the folder ID to the run and loads the Markdown instructions for that role. No source change or custom executable is required.

[Browse all 15 skill packs, including the 12 enabled defaults](skills/README.md).

## Product vision

The long-term goal is to make focused, evidence-driven review available wherever code changes originate. The following diagrams describe that direction.

### How ACRev fits your workflow

A coding assistant can request a review, a different agent can inspect the change, and your monitoring service can track the outcome. ACRev coordinates the work on your Mac.

<p align="center">
  <img src="docs/media/platform-overview.svg" width="620" alt="Platform vision. The Mac app, CLI, MCP and deep links feed a local engine for context, worktrees, specialist reviews and approval. Users choose agents, models and gateways and can export traces and logs to their own receiver." />
</p>

| You choose | How it connects |
| --- | --- |
| **Where to start** | Use the Mac app, [CLI and JSON](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#cli), [MCP over stdio](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#mcp) or [macOS deep links](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#deep-links). Tools such as Rex, T3 or Orca could call these interfaces if supported. |
| **Who reviews the code** | Choose a supported agent CLI, Ollama or a configured model gateway. A single runtime can perform several specialist roles. |
| **Where results go** | Inspect the diff on your Mac or return [structured findings](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#results) to the caller. Preview comments and record approval locally. |
| **What to monitor** | [Optional OpenTelemetry export](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#monitoring) sends traces and structured logs to your OTLP receiver. Derive metrics such as failure rate and review latency in your monitoring stack. |

Export is **off by default**. An OpenTelemetry Collector can route signals to compatible destinations such as Grafana, Datadog or Honeycomb. Check which signals your receiver accepts.

**Before reviewing private code**, check your integrations. Review prompts can include repository names, authors, branch names, skill instructions and excerpts from the diff. A configured cloud gateway can take priority over Ollama when the selected CLI is unavailable.

### Example review — password reset links

A pull request changes password reset links to expire after **15 minutes**. Which reviewers should check it?

<p align="center">
  <img src="docs/media/review-flow.svg" width="620" alt="Review vision for password reset links. A planner uses project context to select security, correctness and testing agents. They check reuse, expiry and test coverage. You inspect the evidence and approve comments before publication." />
</p>

The longer-term goal is to reproduce findings, combine duplicate reports and let the reviewer approve a comment before posting it to GitHub. Today, ACRev checks whether the cited file and line match the diff. A review with no findings can still miss a bug.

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
