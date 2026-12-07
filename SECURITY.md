# Security Policy

VEYRA is pre-release software and is not ready to protect production credentials or sensitive personal data.

## Reporting a vulnerability

Do not open a public issue containing exploit details, credentials or user data. Contact the repository owner privately through GitHub. Include the affected commit, reproducible steps, impact and any suggested mitigation.

## Current security posture

- No provider credentials are accepted by the foundation build.
- No browser automation, executable sandbox, MCP server or device integration is enabled.
- Persistent foundation data is stored in the app container through SwiftData.
- The architecture requires Keychain storage, data-protection classes, redacted diagnostics, scoped permissions and audit records before sensitive tools ship.

See `Docs/Security/security-model.md` for the working threat model.
