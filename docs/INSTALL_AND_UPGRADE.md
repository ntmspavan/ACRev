# ACRev — Installation, Upgrade & Uninstall Guide

## Setup

**Requirements** — macOS 15 or later on an M-series Mac (arm64).

### Install with Homebrew

Install Homebrew and the Xcode Command Line Tools (Swift 6) if needed. The tap compiles the pinned release source locally.

```sh
brew install ntmspavan/tap/acrev
acrev-app
```

The formula installs both the desktop app and the `acrev` CLI. Run `acrev-app --demo` for the offline workspace. To open the bundle from Finder, run `open "$(brew --prefix ntmspavan/tap/acrev)/libexec/ACRev.app"`. No Apple Developer Program membership is required.

### Download the DMG

1. Download [ACRev 1.0.0 for macOS](https://github.com/ntmspavan/ACRev/releases/download/acrev-v1.0.0/ACRev-1.0.0-arm64.dmg) and its [SHA-256 checksum](https://github.com/ntmspavan/ACRev/releases/download/acrev-v1.0.0/ACRev-1.0.0-arm64.dmg.sha256) into the same folder.
2. In Terminal, switch to that folder and run `shasum -a 256 -c ACRev-1.0.0-arm64.dmg.sha256`. Continue only if the result is **OK**.
3. Open the DMG, drag **ACRev.app** to **Applications**, then eject the disk image.
4. Launch **ACRev** from Applications. This community build is ad-hoc signed and has **no Apple notarization**. macOS may block it. If that happens, use [Homebrew](#install-with-homebrew) or the [source build instructions](https://github.com/ntmspavan/ACRev#build-from-source).

### Your first review

- **Explore offline** — choose **Explore Offline Demo + Tour** for sample changes. Use only fixture data in demo and development modes. These modes store test credentials in a local file.
- **Connect GitHub** — in standard mode, open **Integrations**. If you use GitHub CLI, check `gh auth status`, then choose **Reuse gh CLI Auth**. This copies the active GitHub token into the app’s macOS Keychain entry. Alternatively, configure a personal access token with only the access you need. Browser sign-in requires your own public OAuth client ID with Device Flow enabled. None is bundled.
- **Choose a reviewer** — configure a local Ollama model or a supported CLI or gateway. Check the destination before sending private source code. Git worktrees require Git.
- **Start a review** — press **⌘N** and paste a GitHub pull request URL. Inspect the diff and evidence before approving any comments.

## Upgrading from ReviewOps

ACRev reuses the legacy application-support directory and database if present. Its underlying bundle and Keychain identifiers, existing idempotency markers, JSON role IDs, and telemetry attribute keys remain compatible. New installations use the ACRev storage directory. Stop the previous engine and quit ReviewOps before opening ACRev. The new CLI is `acrev`; the legacy deep-link scheme is accepted. Existing user-created Markdown skills are imported into the active skills folder when available.

Use **Agent Studio → Skills Folder** to see the actual installed location. Reload the library to discover added folders.

## Upgrading

Quit the app and stop the background service before replacing the application bundle. Keep a backup of local review data. For Homebrew installations, run `brew update` followed by `brew upgrade ntmspavan/tap/acrev`. For DMG installations, download updates from [GitHub Releases](https://github.com/ntmspavan/ACRev/releases).

## Mac Mini Always-On Notes
- Closing the ACRev window keeps the background engine running.
- `SMAppService` LaunchAgents run inside a logged-in GUI user session. Unattended reboot recovery on a headless Mac Mini requires **Automatic Login** (which macOS disables when **FileVault** is enabled).
- Opt-in sleep prevention (`IOPMAssertion`) is acquired **only** while review jobs are actively running and only when enabled in **Settings → Mac Mini**.

## Database Migration & Recovery
- Schema upgrades run automatically with a free-disk check and `VACUUM INTO` backup stored in `~/Library/Application Support/ACRev/backups/`.
- An older ACRev binary will cleanly refuse to open a newer schema version rather than corrupting data.

## Uninstall & Optional Local Data Cleanup
1. Stop the background service from the Menu Bar popover or **Command Center → Stop Service**.
2. Disable Launch at Login in **Settings → General**.
3. Remove `/Applications/ACRev.app`.
4. *(Optional — deletes local history, mirrors, and backups)*:
   - `rm -rf "$HOME/Library/Application Support/ACRev"`
   - `rm -rf "$HOME/Library/Logs/ACRev"`
   - Remove saved credentials from macOS Keychain (`com.reviewops.engine`).
