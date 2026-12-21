# Security Policy

## Supported Versions

ReviewOPS supports the latest release on **macOS 15+ (`arm64`)**.

## Security Architecture Highlights

- **Local-only IPC**: Authenticated Unix domain sockets (`0700` directory, `0600` socket) with a local session token in this ad-hoc build.
- **Credential Isolation**: Standard mode stores integration credentials in macOS Keychain with read-only vs. publish token separation. Demo and development modes use an isolated file for test credentials. Do not enter real secrets in those modes.
- **Untrusted Code Defenses**: Hardened `git` flags (`core.hooksPath=/dev/null`, `core.fsmonitor=false`, `submodule.recurse=false`, `protocol.allow=never` with explicit HTTPS allowlist), APFS case-collision detection, symlink escape checks (`O_NOFOLLOW`), and scrubbed child environments (`POSIX_SPAWN_CLOEXEC_DEFAULT`).
- **Outbound Sanitization**: Strips executable `suggestion` blocks, external images, raw HTML, neutralizes `@mentions`, and scans for secret patterns prior to publication.

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.

Instead, report vulnerabilities privately via GitHub Security Advisories on [`ntmspavan/reviewops`](https://github.com/ntmspavan/reviewops/security/advisories/new). Include:
- Affected component (`ReviewOpsIPC`, `ReviewOpsCore`, `ReviewOpsApp`, `ReviewOpsEngine`, or `ReviewOpsCLI`)
- Reproduction steps or proof-of-concept
- Potential impact and suggested remediation (if known)

We will acknowledge reports within 72 hours and coordinate disclosure once a fix is verified.
