# VEYRA Product and Engineering Roadmap

## Goal

Build VEYRA through testable vertical slices. Each milestone must leave the main branch buildable. A capability is complete only when its real implementation, permission behaviour, error paths, tests and user-facing status are complete.

Dates are intentionally absent until team capacity and product licensing are confirmed.

## Detailed engineering plan

The canonical delivery sequence, estimates, dependencies, phase gates, test requirements, risks and first ten working days are documented in [`Docs/Product/phased-engineering-plan.md`](phased-engineering-plan.md).

The detailed plan establishes these release checkpoints:

| Release checkpoint | Detailed phases | Outcome |
|---|---:|---|
| Engineering baseline | 0–1 | Reproducible build, CI, versioned persistence and secure credentials |
| Foundational Agent Alpha | 2–3 | Real streamed chat and bounded tool-using agent execution |
| Private Product Alpha | 4–5 | Provider breadth, project workspaces and inspectable memory |
| Extensibility Beta | 6–7 | Browser, skills, MCP and controlled advanced orchestration |
| Execution Preview | 8 | Approved local or remote command environment |
| Native Capability Beta | 9 | Selected Apple integrations, voice and automation |
| Release candidate | 10 | Backup, migration, accessibility, security and release quality |

The milestone list below remains the concise product view. If sequence or scope differs, the detailed phased plan is authoritative for engineering delivery.

## Milestone 0: Foundation

**Outcome:** an independent, native iPhone repository with durable local records and clear architecture boundaries.

- SwiftUI application shell with Home, Chat, Projects, Activity and Settings.
- System/light/dark appearance.
- SwiftData project, conversation and task records.
- Local project and conversation CRUD foundation.
- Unit-test target.
- Architecture, sandbox feasibility, security, licensing and design documentation.
- No fake provider, terminal, browser or agent behaviour.

**Exit:** repository opens as an iOS project, source can be reviewed, and local Xcode build verification is performed on a Mac.

## Milestone 1: Secure streaming chat

**Outcome:** one real provider can stream a cancellable conversation.

- Versioned SwiftData schema and repositories.
- Keychain credential service with tests.
- Provider-neutral message, content, usage and error types.
- OpenAI-compatible API-key adapter using URLSession.
- Model endpoint validation and connection test.
- SSE streaming, cancellation, timeout and malformed-event handling.
- Persistent messages and failed-send recovery.
- Model picker showing only verified metadata.
- Mocked contract tests plus manually gated live verification.

**Exit:** a user adds a key, selects a discovered model, sends a message, sees real streamed output, cancels it and resumes after an app restart without exposing the key.

## Milestone 2: Agent loop and permissions

**Outcome:** VEYRA can complete a bounded multi-step task with transparent approvals.

- Durable agent-run state machine.
- Tool registry and schema validation.
- Restricted, Standard and Trusted rule collections.
- Read-only local project tools.
- One controlled local write tool.
- Approval UI bound to canonical arguments.
- Activity ledger, cancellation, retries and timeouts.
- Context-budget reporting and initial compaction.
- Recovery and idempotency tests.

**Exit:** a run survives interruption, cannot exceed project scope and never repeats an external side effect silently.

## Milestone 3: Projects, files and memory

**Outcome:** projects become real resource and knowledge boundaries.

- Project directories with stable identifiers and atomic file operations.
- Document picker imports and security-scoped URL handling.
- Conversation-to-project assignment.
- Project instructions and provider defaults.
- User-visible memory records with provenance and retention.
- Search across project conversations and files.
- Export/delete workflows and deletion tests.

**Exit:** two projects remain isolated under adversarial tests; users can inspect and delete every memory record.

## Milestone 4: Provider breadth and usage

**Outcome:** multiple model families work without changing the agent engine.

- Anthropic and Gemini native adapters.
- OpenRouter and verified OpenAI-compatible endpoints.
- Multiple accounts and keys.
- Capability and model-catalogue provenance.
- Provider-specific reasoning controls.
- Token and cost records using provider-returned values or labelled estimates.
- Quota display only where supported by a documented endpoint.

**Exit:** shared provider contract tests prove consistent streaming, tools, errors and cancellation.

## Milestone 5: Browser, skills and MCP

**Outcome:** controlled extensibility with visible trust boundaries.

- Isolated WKWebView browser profiles.
- Typed navigation, inspection and interaction actions with evidence.
- Prompt-injection and origin policy.
- Folder-based skills with metadata, import and capability review.
- Remote MCP transport, authentication and diagnostics.
- Per-project enablement and revocation.

**Exit:** hostile content cannot grant itself access; form submissions and uploads require the correct approval.

## Milestone 6: Execution environments

**Outcome:** offer useful code/shell work through an approved architecture.

- Select native scripting, user-hosted runner, managed runner, embedded runtime or hybrid after ADR approval.
- Project-scoped filesystems and environment metadata.
- Native terminal rendering real process output.
- Bounded concurrency, quotas, cancellation and resource status.
- Git and language-tooling support appropriate to the selected runtime.
- Licence, App Store and security gates satisfied.

**Exit:** real commands, real exit statuses, isolation tests, recovery tests and a distribution plan.

## Milestone 7: Native integrations and voice

**Outcome:** useful Apple-platform actions through narrow tools.

- EventKit, Contacts, Photos, Location, Maps and notifications in risk order.
- Speech recognition, text-to-speech and audio-session policy.
- Vision/OCR.
- App Intents, Shortcuts and Share extension.
- HealthKit only after dedicated privacy and clinical-risk review.
- Bluetooth only for precise supported use cases.

**Exit:** every entitlement and permission has a plain-language purpose; writes are auditable and revocable.

## Milestone 8: Backup, sync and release quality

**Outcome:** dependable migration and a polished beta.

- Versioned encrypted export/import with integrity checks.
- Optional CloudKit synchronisation with conflict handling.
- Backup history and restore verification.
- Accessibility and performance passes.
- UI tests for critical paths.
- Crash-safe migrations, diagnostics and support bundle.
- Trademark, App Store name, privacy, terms and licence decisions complete.

**Exit:** release candidate passes the feature matrix, security gates and documented restore drill.
