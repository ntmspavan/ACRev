# Reviewer skills

ACRev reads the reviewer instructions from this directory when packaging the application. The installed app copies starter packs into your approved local skills folder on first launch, without replacing your edits.

## Add a reviewer

Open **Agent Studio → Skills Folder**. Create a new directory using a lowercase slug, for example `kubernetes-policy`, and put a UTF-8 `SKILL.md` inside it.

```text
skills/
  security/
    SKILL.md
  kubernetes-policy/
    SKILL.md
```

```markdown
---
name: Kubernetes Policy
description: Review workload configuration for unsafe defaults.
globs: **/*.yaml, **/*.yml
severity: high
enabled: true
---

# Kubernetes Policy

- Check for excessive permissions, missing resource limits and unsafe exposure.
- Cite the changed line and a concrete failure scenario.
- Recommend a minimal fix. Avoid speculative findings.
```

Return to Agent Studio and click **Reload**. The new reviewer appears alongside the built-in specialists. Edit the Markdown in your editor or in Agent Studio, then save. A disabled skill is excluded from selection. A malformed skill is reported separately and does not hide valid skills.

The CLI accepts any enabled reviewer by folder ID. Full mode selects all enabled reviewers, and Auto mode adds matching custom reviewers to risk-based built-in selection when a live diff is available. Each skill uses the execution runtime chosen for that review. Review instructions are data-only Markdown, and adding a skill does not install a new executable or grant additional permissions.

Sixteen starter skills are enabled, including Kubernetes, Intent & Requirements, Blast Radius, and Logic & Contract Verifier alongside the original twelve. Three optional packs (Swift concurrency, SQL injection and credential/telemetry leakage) are included but initially disabled. Custom directories can be added without rebuilding ACRev.

## CLI and MCP

With the local engine running:

```sh
acrev skills list
acrev --json review https://github.com/owner/repo/pull/42 --skill security --skill kubernetes-policy --agent codex --wait
```

The `acrev_trigger_review` MCP tool accepts a `skills` array of folder IDs. See the [platform guide](../docs/EXTERNAL_TRIGGERS_AND_TELEMETRY.md#mcp).

To use a reviewer without macOS, copy its Markdown to your own agent's approved instructions or skill directory and request a code review using those instructions. Review the copied text first and adapt frontmatter to your agent's format if needed.

## Safety and compatibility

The local skills folder is normally `~/Library/Application Support/ACRev/skills`. Upgraded installations may keep the previous ReviewOps application-support location to preserve their data. Agent Studio's Skills Folder button always opens the active location.

ACRev reads only direct child folders with a valid ID and a regular `SKILL.md` file of at most 64 KiB. Symlinks and oversized files are rejected. The app does not automatically load prompts from an untrusted PR checkout. Only install skills whose instructions you trust. The folder ID is used for persisted review history and CLI selection, so prefer stable IDs.

Existing data-only skills saved in older versions are copied into the folder on upgrade when their original Markdown is available. Built-in reviewers can be disabled instead of deleted. Custom files can be removed from the folder or in the library.
