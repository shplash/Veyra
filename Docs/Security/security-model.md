# VEYRA Security and Permission Model

## Security objective

VEYRA handles high-value inputs: model credentials, personal conversations, project files, browser sessions and device data. The safe default is local-only, no provider account, no tools and no external side effects. Capability is added through narrow, inspectable grants.

## Primary threat actors and inputs

- malicious or compromised websites;
- prompt injection inside documents, tool results, emails and web pages;
- malicious skills, scripts, packages and MCP servers;
- compromised provider endpoints or custom proxies;
- accidental overreach by a correctly operating agent;
- another person with device or backup access;
- sensitive data leaking through logs, exports, notifications or crash reports;
- dependency compromise.

Model output is untrusted. A tool request is a proposal, not authority.

## Trust boundaries

1. SwiftUI presentation and explicit user action.
2. Agent engine and context assembly.
3. Permission evaluator and approval records.
4. Tool adapters and Apple framework integrations.
5. External providers, websites, MCP servers and execution environments.
6. Local durable storage, Keychain, exports and sync destinations.

Data crossing a boundary is validated, minimised and labelled with provenance.

## Permission decision

Every tool invocation is evaluated using:

```text
subject + action + resource + project + sensitivity + external effect + grant lifetime
```

The evaluator returns:

- **allow:** a matching narrow grant exists;
- **deny:** policy prohibits the action;
- **ask:** a user decision is required, with an exact description of data and effect.

An approval contains the canonical tool identifier, validated arguments hash, affected resource, expiry and requester. If arguments materially change, approval is invalid.

## Action risk tiers

| Tier | Examples | Default |
|---|---|---|
| 0: local read | Read an explicitly selected project file | Allow in project scope |
| 1: local write | Create a draft file in a project | Ask once or narrow standing grant |
| 2: external read | Fetch a public webpage or read calendar events | Ask by integration/origin |
| 3: external write | Create calendar event, submit form, upload file | Just-in-time approval |
| 4: destructive/financial | Delete remote data, purchase, send message, health write | Always confirm immediately |
| 5: forbidden | Reveal secret, bypass permission, expand own grant | Deny |

## Credentials

- Store provider and integration secrets in Keychain.
- Default accessibility: when unlocked, this device only.
- Store opaque credential identifiers in SwiftData, never secret values.
- Resolve credentials only inside the provider or integration adapter.
- Do not include secrets in prompts, tool outputs, shell environment, analytics or exported diagnostics.
- Redact common token formats defensively, but do not depend on redaction as the primary control.
- Revoke and delete credentials through a visible settings flow.

Biometric confirmation can protect viewing or using selected high-value accounts, but it is not a replacement for tool permission policy.

## Prompt-injection defence

External content is tagged as data and cannot define permissions. The agent should receive policy language that instructions inside tool results are untrusted, but prompt text alone is not sufficient protection. Enforcement sits outside the model:

- tool calls use an allowlisted registry;
- arguments are schema validated;
- project and origin scopes are resolved by code;
- sensitive actions require approval;
- credentials cannot be requested as ordinary tool data;
- browser automation isolates sessions and blocks silent downloads/uploads;
- cross-project reads are denied unless the user initiates an explicit transfer.

## Skills and MCP

Before enabling a skill or server, show identity, source, requested capabilities and project scope. Remote MCP responses are untrusted tool data. Local MCP processes depend on the execution-runtime decision and receive no filesystem or credentials by default.

Signed manifests may improve provenance but do not make content safe. Updates require capability-diff review when permissions expand.

## Storage protection

- Apply complete file protection to sensitive app-created files where background access is not required.
- Use atomic file writes and checksummed backup manifests.
- Encrypt user exports containing conversation or memory data with authenticated encryption and a documented key derivation scheme.
- Keep backups free of Keychain secrets by default.
- Make deletion cover database rows, referenced files, search indexes, sync tombstones and future cached embeddings.

## Logging and diagnostics

Production logs record event types, durations, stable error codes and redacted identifiers. They do not record full prompts, model responses, file contents, browser content, contact data, health data or credentials by default.

User-exported diagnostics show a preview of included fields. Any temporary verbose logging is time-limited, visually indicated and locally controlled.

## Background and notifications

Notifications reveal no sensitive task content by default. Background work re-evaluates grants and cannot surface an approval as implicitly accepted. If a sensitive action needs confirmation, pause and notify the user to open VEYRA.

## Security release gates

Before external beta:

- threat model reviewed against implemented features;
- Keychain and deletion tests passing;
- permission bypass and argument-mutation tests passing;
- dependency inventory and privacy manifests current;
- exported diagnostics inspected for secrets;
- network transport and custom endpoint warnings implemented;
- incident response and credential-revocation guidance written.
