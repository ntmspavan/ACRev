<div align="center">
  <img src="docs/media/acrev-icon.png" width="72" alt="ACRev icon" />
  <h1>ACRev</h1>
  <p><strong>The agentic PR reviewer that runs on your agents, from your Mac.</strong></p>
</div>

<p align="center">
  <img src="docs/media/acrev-demo.gif" width="840" alt="ACRev live GitHub PR review walkthrough" />
</p>

<p align="center">
  Paste a GitHub PR link, specialists review it in parallel, you choose what gets posted.
</p>

<p align="center">
  <a href="https://twitter.com/intent/tweet?text=ACRev%20%E2%80%94%20The%20agentic%20PR%20reviewer%20that%20runs%20on%20your%20agents%2C%20from%20your%20Mac.&url=https%3A%2F%2Fgithub.com%2Fntmspavan%2FACRev"><img src="https://img.shields.io/badge/Share%20on-X-000000?style=flat&logo=x&logoColor=white" alt="Share on X" /></a>
  <a href="https://www.linkedin.com/sharing/share-offsite/?url=https%3A%2F%2Fgithub.com%2Fntmspavan%2FACRev"><img src="https://img.shields.io/badge/Share%20on-LinkedIn-0A66C2?style=flat&logo=linkedin&logoColor=white" alt="Share on LinkedIn" /></a>
  <a href="https://www.reddit.com/submit?url=https%3A%2F%2Fgithub.com%2Fntmspavan%2FACRev&title=ACRev%20%E2%80%94%20The%20agentic%20PR%20reviewer%20that%20runs%20on%20your%20agents%2C%20from%20your%20Mac."><img src="https://img.shields.io/badge/Share%20on-Reddit-FF4500?style=flat&logo=reddit&logoColor=white" alt="Share on Reddit" /></a>
  <a href="https://news.ycombinator.com/submitlink?u=https%3A%2F%2Fgithub.com%2Fntmspavan%2FACRev&t=ACRev%20%E2%80%94%20The%20agentic%20PR%20reviewer%20that%20runs%20on%20your%20agents%2C%20from%20your%20Mac."><img src="https://img.shields.io/badge/Share%20on-Hacker%20News-FF6600?style=flat&logo=ycombinator&logoColor=white" alt="Share on Hacker News" /></a>
</p>

---

## Try it

Requires **Apple Silicon** (`arm64`) and **macOS 15+**.

```sh
brew install ntmspavan/tap/acrev
acrev-app --demo
acrev-app
```

Prefer a prebuilt installer? Download [ACRev-1.1.0-arm64.dmg](https://github.com/ntmspavan/ACRev/releases/download/v1.1.0/ACRev-1.1.0-arm64.dmg) ([SHA-256](https://github.com/ntmspavan/ACRev/releases/download/v1.1.0/ACRev-1.1.0-arm64.dmg.sha256)) or see [docs/USER_GUIDE.md](docs/USER_GUIDE.md).

---

## Real example: $160 paid, $80 recorded

In [Tests/Fixtures/refund-retry](Tests/Fixtures/refund-retry) ([full write-up](docs/REFUND_REVIEW.md)), a PR moves a refund call inside a retry loop while generating a fresh `uuid4()` idempotency key on every attempt. If the first `$80` payout succeeds and its response is lost, the retry pays another `$80` — **$160 is paid while $80 is recorded** in the ledger.

```diff
- idempotency_key=str(uuid4()),
+ idempotency_key=refund.id,
```

- **Fix:** reuse `refund.id` across retries so duplicate attempts return the original receipt instead of paying twice.
- **Honest note on citation accuracy:** the first model run caught the bug, but **cited the wrong line** (lines 11 and 12 instead of [line 14](Tests/Fixtures/refund-retry/worker.py#L14)). Adding a numbered index of changed lines to the prompt fixed the line match on the next run.

<p align="center">
  <img src="docs/media/screen-diff-evidence.png" width="840" alt="ACRev showing a real public GitHub PR finding beside its highlighted diff line" />
</p>

---

## Why ACRev

- **Bring your own agent:** Full public GitHub PR reviews have been live-tested with **Antigravity CLI (`agy`)**, **Codex CLI**, **OpenCode + Ollama**, and **native Ollama**. Built-in adapters are also included for Claude Code, Gemini CLI, and custom OpenAI/Anthropic/LiteLLM gateways.
- **16 starter reviewers + `SKILL.md`:** Ships with 16 enabled specialists (*Security, Correctness, Concurrency, Reliability, Blast Radius, Logic & Contract Verifier, Kubernetes, Intent & Requirements*, and more) — drop a Markdown `SKILL.md` into a folder to add your own ([skills/README.md](skills/README.md)).
- **Human-approved posting:** Every finding is checked against the changed diff lines. Nothing is auto-posted — you inspect the diff, select which comments to keep, and post them to GitHub yourself (or copy them to your coding agent).
- **No ACRev backend:** Native Swift 6 + SwiftUI app with local SQLite state and macOS Keychain credentials. Diff excerpts go only to the CLI or model provider you configure.

---

## How it works

```mermaid
flowchart LR
  A["Fetch GitHub PR"] --> B["Pick Reviewers"]
  B --> C["Parallel Worktrees"]
  C --> D["Match Diff Lines"]
  D --> E["Approve Findings"]
  E --> F["Post Inline Comments"]
```

- **Fetch GitHub PR:** [ProviderClients.swift](Sources/ACRevCore/ProviderClients.swift)
- **Pick reviewers:** [ReviewOrchestrator.swift](Sources/ACRevCore/ReviewOrchestrator.swift) & [SkillPackLoader.swift](Sources/ACRevCore/SkillPackLoader.swift)
- **Parallel worktrees:** [GitWorktreeManager.swift](Sources/ACRevCore/GitWorktreeManager.swift)
- **Match diff lines:** [LiveAgentRunner.swift](Sources/ACRevCore/LiveAgentRunner.swift) & [DiffEngine.swift](Sources/ACRevCore/DiffEngine.swift)
- **Approve findings:** [ReviewsWorkspaceView.swift](Sources/ACRevApp/ReviewsWorkspaceView.swift)
- **Post inline comments:** [OutboundSanitizer.swift](Sources/ACRevCore/OutboundSanitizer.swift) & [ProviderClients.swift](Sources/ACRevCore/ProviderClients.swift)

---

## Contribute & docs

- Full setup, CLI/MCP usage, troubleshooting, and architecture: [docs/USER_GUIDE.md](docs/USER_GUIDE.md)
- Contributing guidelines: [CONTRIBUTING.md](CONTRIBUTING.md) · Security: [SECURITY.md](SECURITY.md) · Website: [ntmspavan.github.io/ACRev](https://ntmspavan.github.io/ACRev/)
- Licensed under the [MIT License](LICENSE).
