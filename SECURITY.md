# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| `1.0.x` | Yes |

## Reporting a Vulnerability

Please **do not** report security vulnerabilities through public GitHub issues.

Instead, report them privately using [GitHub Security Advisories](https://github.com/AmrZakiii/dhikr-mac/security/advisories/new). Please include:

- A clear description of the issue and potential impact
- Steps to reproduce or a proof of concept
- Affected Dhikr version, macOS version, and architecture (Apple silicon or Intel)
- Any suggested fix or mitigation (optional)

We will acknowledge your report as promptly as possible on a best-effort maintainer basis, investigate, and coordinate a fix and disclosure once resolved.

## Security & Privacy Scope

**ذِكْر (Dhikr)** is a **100% offline, local-only** native macOS application:
- No accounts, servers, network requests, telemetry, analytics, or cloud sync.
- No third-party runtime dependencies.
- Minimal permissions: macOS User Notifications and optional Launch at Login (`SMAppService.mainApp`).

### In Scope
- Local storage integrity and file-handling safety (`~/Library/Application Support/Dhikr/store.json`, atomic writes, corruption quarantine)
- Build script or release artifact tampering / supply-chain issues
- Notification handling or privilege boundaries (`UNUserNotificationCenter`, `SMAppService`)
- Unexpected network access or unintended logging of user-entered phrases

### Out of Scope
- macOS Gatekeeper warnings on ad-hoc signed, non-notarized v1.0 builds (documented in [README.md](README.md#download--install))
- Attacks requiring physical or root access to an already unlocked macOS user account (local data relies on standard macOS filesystem and backup protections)
