<div align="center">
  <img src="docs/media/acrev-icon.png" width="72" alt="" />
  <h1>ACRev</h1>
  <p><strong>A</strong>gentic <strong>C</strong>ode <strong>Rev</strong>iew for macOS</p>
  <h2>Multi-agent PR review for macOS. Bring your own agents, own your code.</h2>
  <p>Paste a GitHub PR link. ACRev runs your coding agent through several focused reviews in parallel.<br />Check each finding beside the changed code and decide what to share.</p>
  <p><a href="docs/media/acrev-walkthrough.mp4"><strong>▶ Watch the live walkthrough</strong></a> · <a href="#quick-start">Quick start</a> · <a href="https://ntmspavan.github.io/ACRev/">Interactive website</a> · <a href="https://github.com/ntmspavan/ACRev/releases/tag/v1.1.0">Download DMG</a> · <a href="skills/README.md">Reviewer skills</a></p>
</div>

```sh
brew install ntmspavan/tap/acrev
acrev-app
```

macOS 15+ · arm64 · MIT · [Homebrew tap](https://github.com/ntmspavan/homebrew-tap)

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

> **ACRev 1.1.0** adds runtime health checks, adaptive review profiles, sixteen starter specialists (plus unlimited custom agents), operating modes & auto-detectors, and human-approved inline comment posting to GitHub PRs. Live PR diff fetching currently supports GitHub PRs.

## Review workflow

| Step | What happens |
| --- | --- |
| **1. Queue PRs** | Paste a GitHub link or add several PRs from different repositories. |
| **2. Choose an agent** | Use Claude Code, Codex CLI, Gemini CLI, OpenCode, Antigravity CLI, Ollama or a configured model gateway. Check the actual runtime with a synthetic review. |
| **3. Choose the checks** | Pick from [16 starter specialists](#starter-specialist-reviewers), add a Markdown skill or let ACRev select reviewers based on changed files. |
| **4. Run in parallel** | Each specialist gets its own Git worktree at the PR revision. Your working directory stays untouched. |
| **5. Check the evidence** | Open the diff and inspect the cited line. A line match tells you where to look. Verify the behavior with a test. |
| **6. Decide what to share** | Approve or dismiss findings locally. Preview your comments and share them yourself on GitHub. |

## Quick Start

### 1. Install ACRev

**Requirements** — macOS 15 or later on an arm64 Mac. Live reviews also need Git and an agent or model. You can explore the offline demo without a GitHub account or model.

#### Install with Homebrew

Install the Xcode Command Line Tools if they are missing.

```sh
xcode-select --install
```

Install [Homebrew](https://brew.sh/) if you do not already have it. Run the following command once the tools are ready.

```sh
brew install ntmspavan/tap/acrev
acrev-app
```

The formula compiles the checksum-verified ACRev 1.1.0 source, installs the native app and adds the `acrev` CLI to your PATH. Compilation takes a few minutes. It uses a local ad-hoc signature and requires no paid Apple Developer membership. The previous Homebrew installation was verified on macOS.

#### Download the DMG

If you prefer the prebuilt app, download [ACRev-1.1.0-arm64.dmg](https://github.com/ntmspavan/ACRev/releases/download/v1.1.0/ACRev-1.1.0-arm64.dmg) and its [SHA-256 checksum](https://github.com/ntmspavan/ACRev/releases/download/v1.1.0/ACRev-1.1.0-arm64.dmg.sha256) into the same directory. Open Terminal in that directory and verify the checksum.

```sh
shasum -a 256 -c ACRev-1.1.0-arm64.dmg.sha256
```

When the checksum reports **OK**, open the DMG, drag **ACRev.app** to **Applications**, eject the disk image and launch the app. The community DMG is ad-hoc signed and has no Apple notarization. If macOS blocks it, use [Homebrew](#install-with-homebrew) or the [source build](#build-from-source).

Existing ReviewOPS users should stop the old background engine and quit the old app before opening ACRev. See the [upgrade guide](docs/INSTALL_AND_UPGRADE.md#upgrading-from-reviewops).

### 2. Explore a review offline

This optional step lets you try the app without connecting any external tools. Open the isolated demo using the Homebrew launcher.

```sh
acrev-app --demo
```

With the DMG installation, use `open -n /Applications/ACRev.app --args --demo`. Finish or cancel active reviews and quit ACRev before switching modes. You can also use **ACRev → Launch Offline Demo + Tour** in the macOS menu.

Open a sample review from the queue. Explore **Findings & Evidence**, **Full Diff (4-Col)**, and **Reviewer Results**. The demo contains simulated jobs and sample findings. To try a live review, quit the demo and open the app in standard mode without the `--demo` flag.

### 3. Choose your agent or model

Choose one execution option in **Integrations**. ACRev reuses supported tools that are already installed and configured on your Mac.

| Review runtime | Setup |
| --- | --- |
| **Local Ollama** | Install [Ollama](https://ollama.com/download/mac), start it, and pull a code-capable model. The built-in reviewer automatically selects an available local model. |
| **Claude Code, Codex CLI, Gemini CLI or OpenCode** | Install and authenticate your chosen CLI using its own setup process. In ACRev, open **Integrations → Discover Tools** to detect it. |
| **Cloud model or gateway** | Open **Integrations → Add Cloud Model / Gateway** or **Add Integration**. Configure your own endpoint and credential. |

With Ollama installed and running, you can download the model used in the refund review.

```sh
ollama pull qwen2.5-coder:14b
ollama list
```

A smaller compatible model can be used if hardware resources are limited. In the app, confirm that **Active AI Execution Runtime** detects your model. For a local-only review, use the loopback Ollama endpoint and avoid configuring cloud gateways. In Settings → Integrations choose the default runtime and a specific gateway or local Ollama. Automatic gateway selection uses an enabled, consented gateway when configured. Explicit CLI selections require an available authenticated runtime.

### 4. Connect GitHub (optional for public PRs)

You can review a public GitHub PR without connecting an account, subject to GitHub's unauthenticated API limits.

For private PRs, make sure your account has repository read access. If you already use GitHub CLI, run `gh auth status`, then open **Integrations → Reuse gh CLI Auth**. ACRev stores the token in the standard-mode macOS Keychain. You can also configure a repository-read token in Integrations. Browser OAuth requires a separately configured public OAuth client ID with Device Flow enabled.

### 5. Configure workspace mode, auto-detectors & live integrations

Open **Settings (`⌘,`) → Auto-Detectors** and **Settings → Integrations**:

- **Operating Modes**: Switch between **Individual Developer**, **Open Source Contributor**, and **Enterprise Engineering** (also highlighted in Step 2 of First-Run Onboarding and in Integrations).
- **Smart Agent & Model Auto-Routing**: Toggle detectors for **Kubernetes/Helm/IaC**, **Auth/Security/Okta/Payments**, **SQL Migrations**, **API/Protobuf Contracts**, **Concurrency**, **Intent & Requirements Drift**, **Open-Source Forks**, and **Custom `SKILL.md` Globs**. High-risk specialists automatically route to your deeper model tier (`DEEP` vs `STD`), and every specialist receives repository-wide context (`CODEOWNERS`, languages, churn hotspots, and `AGENTS.md` excerpts) to validate PR title and description against the actual diff.
- **Integrations Live Health Hub**: View status badges (`ACTIVE`, `AUTH DETECTED`), click **Test All Active** or per-runtime **Test Review**, update executable paths/models/credentials inline, or switch between **Antigravity CLI (`agy`)**, **Claude Code CLI**, **Codex CLI**, **Gemini CLI**, **OpenCode**, **Custom CLI Adapters**, **Local Ollama**, **Public GitHub**, **Okta / Enterprise OIDC SSO**, and **LiteLLM / Custom Gateways**.
- **Zero-Friction First Launch**: If Ollama isn't running on a fresh install, ACRev automatically selects the first compatible installed CLI (preferring authenticated runtimes) so new users with `agy`, `claude`, `codex`, `gemini`, or `opencode` can review right away.

<p align="center"><img src="docs/media/screen-auto-detectors.png" alt="ACRev Auto-Detectors & Smart Agent Routing settings" width="800" /></p>
<p align="center"><img src="docs/media/screen-runtime-settings.png" alt="ACRev Integrations Live Hub with CLI runtimes, Okta SSO, Ollama, and gateways" width="800" /></p>

### 6. Run your first live review

1. Open ACRev in standard mode. In first-run setup, select your tools or click **Skip & Enter Merge Radar** if your runtime is ready.
2. Press **⌘N** to start a review. Select **PR / MR URLs** and paste a GitHub pull request URL. To batch reviews, put one PR URL on each line.
3. Under **Agent**, choose **Built-In Native / Local Ollama** or your installed coding CLI.
4. Choose **Auto (Risk-Adaptive)** to select reviewers based on changed paths, or **Manual (Pick Agents)** to select Security, Correctness, Reliability and Testing yourself.
5. Select **Start review**. Watch the review queue as ACRev fetches the change, creates independent worktrees and runs the selected specialists.

For a public example, try [yt-dlp PR #9613](https://github.com/yt-dlp/yt-dlp/pull/9613). This historical PR was used in our public-PR integration check. The runtime determines which findings you receive.

### 7. Inspect the output and decide

1. Open the completed review from **Reviews** and check **Reviewer Results** for each specialist's status.
2. Open **Findings & Evidence** and jump to the affected file in **Full Diff (4-Col)**.
3. Check whether the quoted code and explanation support the finding. Reproduce important bugs with a test when possible.
4. Click **Approve** on useful findings or **Dismiss** on unsupported ones.
5. Choose **Preview Comments** and **Save Approved Locally** to prepare feedback. Copy and share the comments yourself on GitHub.

ACRev 1.1.0 saves your decisions locally. A review with zero findings can still miss defects. Keep your existing tests and merge approval rules.

### Run reviews from the terminal

Homebrew installs the CLI automatically. If you installed the DMG, choose **Install CLI** in the onboarding screen to create the `~/.local/bin/acrev` link. If needed, run `export PATH="$HOME/.local/bin:$PATH"` in your terminal. Alternatively, call the bundled executable at `/Applications/ACRev.app/Contents/Resources/bin/acrev`.

Run these commands with the standard app and engine running.

```sh
acrev doctor
acrev skills list
acrev review https://github.com/yt-dlp/yt-dlp/pull/9613 \
  --agent native --skill correctness --skill reliability --wait --json
acrev jobs list --json
```

The example uses the built-in runtime (local Ollama or a configured gateway). Replace `native` with `codex`, `claude`, `gemini` or `opencode` to use an installed CLI. You can submit several URLs without `--wait` and inspect each result using `acrev jobs get JOB_ID --json`.

**Review validation.** Open Reviewer Results to inspect each specialist's concrete behavior checks, expected and observed behavior, and any execution or evidence errors. ACRev matches findings to added diff lines and records inconclusive or malformed results as incomplete. These checks analyze source code. Run the repository's trusted test suite separately. With `--wait`, exit code `0` means every live review completed validation with no reported findings, `1` means incomplete review, `2` means findings require attention, and `3` means the wait deadline expired.

To submit a simulated review, open the offline demo and run the following command.

```sh
acrev --demo review https://github.com/acme/payments-service/pull/412 --wait --json
```

Use [MCP, deep links and external telemetry](docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md) for integration with other developer tools.

### Upgrade or uninstall

Stop the background service from the ACRev menu and quit the app first.

```sh
brew update
brew upgrade ntmspavan/tap/acrev
```

To remove a Homebrew installation, run `brew uninstall ntmspavan/tap/acrev`. Local review data is kept separately. See the [installation and data guide](docs/INSTALL_AND_UPGRADE.md) for recovery and optional data removal.

### Troubleshooting

| If you see… | Check |
| --- | --- |
| Homebrew cannot build the app | Confirm `xcode-select --install` has completed, Swift 6 is available, and your Mac is running macOS 15 or later on arm64. |
| CLI cannot connect | Open the app and check `acrev service status`. Use `--demo` only when the demo engine is running. |
| No model detected | Start Ollama, run `ollama list`, and check Integrations. For an external CLI, verify it is installed and authenticated. |
| GitHub fetch fails | Verify the PR URL and repository-read access. GitHub API limits may also apply. |
| Review is incomplete | Check Reviewer Results for an error, correct the runtime or repository access, and submit a new review. |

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
<summary>Makefile targets (testing, packaging, DMG, verification)</summary>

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

### Configure browser sign-in for a custom build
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
      <strong>GitHub integrations &amp; local Ollama</strong><br/>
      <img src="docs/media/screen-github-oauth.png" alt="ACRev Integrations" />
    </td>
  </tr>
</table>

---

## Starter specialist reviewers

The original twelve reviewers are the starting point. Sixteen starter skills are enabled, with three optional packs included. Create your own reviewer folders and select any enabled skill.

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
| **Kubernetes** | Workloads, cluster policies, probes, RBAC and rollout safety | Kubernetes, Helm, Kustomize manifests |
| **Intent & Requirements** | Compare stated PR intent with the implementation and acceptance criteria | Developer, open-source and enterprise review profiles |
| **Blast Radius** | Trace affected consumers, failure domains, rollout and rollback risks | Infrastructure, API, persistence, security and concurrency |
| **Logic & Contract Verifier** | State transitions, boundary conditions, invariants and error contracts | Logic, data, API and concurrency changes |

---

## Add your own specialist

Create a folder such as `skills/kubernetes-policy/SKILL.md` inside the directory opened by **Agent Studio → Skills Folder**. Click **Reload** and enable the reviewer. Configure globs for Auto mode, choose Full mode to use all enabled skills, or select the custom skill directly with the CLI flag `--skill kubernetes-policy`. The engine assigns the folder ID to the run and loads the Markdown instructions for that role. No source change or custom executable is required.

[Browse all 19 skill packs, including the 16 enabled starters](skills/README.md).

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

**Before reviewing private code**, check your integrations. Review prompts can include repository names, authors, branch names, skill instructions and excerpts from the diff. Choose the execution runtime and gateway in Settings. Explicit runtime selections fail clearly if the executable, credentials or model are unavailable.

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
