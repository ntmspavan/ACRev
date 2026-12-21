# ReviewOPS Open-Source Launch Playbook

Everything you need to ship **ReviewOPS** cleanly under `ntmspavan/ReviewOPS` and launch on Reddit (`r/macapps`, `r/LocalLLaMA`, `r/ExperiencedDevs`, `r/swift`) and Hacker News (`Show HN`).

---

## 1. One-Time Seamless OAuth Setup (So End Users Get 1-Click GitHub Sign-In)

1. Go to `https://github.com/settings/applications/new`
2. Fill in:
   - **Application name**: `ReviewOPS`
   - **Homepage URL**: `https://ntmspavan.github.io/ReviewOPS/`
   - **Authorization callback URL**: `http://127.0.0.1/callback`
   - Check **Enable Device Flow** (required — lets desktop users sign in with zero client secret or backend server!)
3. Copy the public **Client ID** (`Ov23li...`) and build your public DMG:
   ```bash
   REVIEWOPS_GITHUB_CLIENT_ID="Ov23liYOURCLIENTID" make dmg
   ```
4. Upload `build/dist/ReviewOps-1.0.1-arm64.dmg` + its SHA-256 checksum to a GitHub Release (`v1.0.1`).
5. Enable **GitHub Pages** (`Settings → Pages → Source: GitHub Actions`) — `.github/workflows/pages.yml` automatically publishes `website/` to `https://ntmspavan.github.io/ReviewOPS/`.

---

## 2. Ready-to-Use Community Launch Posts

### Reddit (`r/macapps` & `r/LocalLLaMA`)
**Title**: *I built ReviewOPS — a native SwiftUI macOS command center for multi-agent PR code review (Zero Electron, 5.8 MB engine, runs locally with Ollama or any CLI/API)*

**Body**:
> I got tired of noisy cloud PR review bots and running coding CLIs manually one PR at a time, so I built **ReviewOPS** — a local-first, 100% native Swift 6 / SwiftUI + AppKit desktop app for macOS.
>
> **What it does:**
> - **1-Click GitHub Connect** (RFC 8628 Browser OAuth Device Flow or `gh` CLI reuse — tokens stay in macOS Keychain, never SQLite).
> - **Isolated Git Worktrees per PR**: Clones bare mirrors and checks out detached worktrees automatically with hardened Git flags (hooks disabled, APFS case-collision checks, symlink safety).
> - **Bring Your Own Agent & Model**: Works 100% locally with **Ollama** (`qwen2.5-coder`, `qwen3.5`, etc. — zero code leaves your Mac), **Antigravity CLI (`agy`)**, **Claude Code**, **Codex**, **Gemini CLI**, **OpenCode**, or **OpenAI / Anthropic / LiteLLM**.
> - **12 Configurable Specialist Reviewers + Risk-Adaptive Routing**: Automatically picks relevant specialists based on changed files (auth, SQL migrations, Kubernetes, concurrency, APIs) with editable data-only `SKILL.md` files and dynamic per-repo `AGENTS.md` generation.
> - **Human Approval Gate**: Native 4-column AppKit diff viewer + verified evidence cards — nothing is ever posted to GitHub/GitLab until you approve it.
> - **Mac Mini Always-On**: Background engine (`~5.8 MB` idle RAM) continues running even after you close the window.
>
> **GitHub (MIT)**: https://github.com/ntmspavan/ReviewOPS
> **Interactive Demo Site**: https://ntmspavan.github.io/ReviewOPS/
>
> Would love feedback on the native macOS UX, specialist skills, and what Git/agent integrations you'd want next!

### Hacker News (`Show HN`)
**Title**: *Show HN: ReviewOPS – Native SwiftUI macOS command center for local-first multi-agent PR review*
- Link to `https://github.com/ntmspavan/ReviewOPS` (HN prefers direct repo links or fast static demo sites) and post a short technical first comment covering the All-Swift 6 architecture, `5.8 MB` engine footprint, hardened Git worktrees, and human-approved publication sanitizer.
