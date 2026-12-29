# Security Policy

## Supported Versions

Security fixes apply to the latest release and `main`.

| Version | Supported |
| --- | --- |
| Latest release & `main` | Yes |
| Older releases | No |

## Reporting a Vulnerability

**Do not report security vulnerabilities in public GitHub issues or discussions.**

Please report vulnerabilities privately via GitHub Security Advisories:

- [Open a private security advisory](https://github.com/henriquemeireles7/spine/security/advisories/new)

Include:

- Affected version or commit SHA and OS/architecture
- Steps to reproduce or a minimal proof of concept
- Potential impact (for example: auth/permission bypass, path traversal, command/SQL injection, secret leak, or sandbox escape)
- Suggested fix or mitigation, if available

### Response Targets

- **Acknowledgement:** within 48 hours
- **Triage & remediation plan:** within 7 days for high or critical severity issues
- **Coordinated disclosure:** once a fix ships, reporters who wish to be credited will be acknowledged

## Security Principles

- **Fail-closed defaults:** Invalid paths, malformed inputs, and missing permissions fail closed rather than falling back silently.
- **Zero secret leaks:** Credentials, tokens, and private keys must never be logged, echoed in CLI errors, or committed to the repository.
- **No automated CI on untrusted forks:** External Pull Requests are reviewed by a maintainer before execution on maintainer infrastructure.
