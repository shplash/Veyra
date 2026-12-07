# VEYRA Architecture

## Executive summary

VEYRA should be a native, local-first iPhone application with explicit boundaries between presentation, durable data, model providers, agent orchestration, tools and side effects. The foundation uses SwiftUI, SwiftData and Swift Concurrency without third-party packages. The next implementation milestone should build one vertical chat path with secure API-key storage, model selection, streaming and cancellation before broad provider coverage.

The on-device Linux environment is not part of the foundation. It is a separate product and legal decision because executable runtimes on iOS face App Store, background-execution, resource and copyleft constraints. VEYRA's agent and tool protocols must not depend on a Linux runtime, allowing native, remote and later on-device tools to coexist.

## Platform baseline

- **Platform:** iPhone only for the first public release.
- **Language:** Swift 6 with complete concurrency checking.
- **Interface:** SwiftUI, with UIKit bridging only where a native SwiftUI API is insufficient.
- **Persistence:** SwiftData for product records; versioned file storage for large project assets; Keychain for secrets.
- **Networking:** URLSession, URLSessionWebSocketTask where needed and native authentication sessions.
- **Minimum OS:** iOS 18 in the foundation. Reassess against target market and required APIs before beta.
- **Dependencies:** none at foundation; every proposed package needs written review.

## Proposed module boundaries

| Module | Responsibility | Must not own |
|---|---|---|
| AppCore | Composition root, lifecycle, app routes | Provider request details |
| DesignSystem | Tokens and reusable native components | Product state |
| Features | Home, Chat, Projects, Activity, Settings | Credentials or direct provider HTTP |
| Persistence | Schemas, migrations and repositories | UI types |
| Providers | Authentication, catalogues and provider adapters | Tool execution policy |
| AgentEngine | Turn state machine, context budget and recovery | UIKit/SwiftUI views |
| ToolSystem | Tool definitions, validation and dispatch | Provider-specific message types |
| Permissions | Policy evaluation, approvals and audit records | Tool implementations |
| Memory | Extraction proposals, provenance, search and retention | Hidden indiscriminate capture |
| Projects | Workspace boundaries, files and project configuration | Global unrestricted file access |
| DeviceIntegrations | Narrow wrappers over Apple frameworks | Unchecked agent access |
| BrowserAutomation | Isolated WebKit sessions and verified actions | Primary app interface |
| SandboxRuntime | Optional local/remote execution abstraction | Required dependency of core agent loop |
| Synchronisation | Versioned records, conflicts, export/import | Keychain secrets |
| Diagnostics | Redacted events and user-exportable reports | Prompt contents or credentials by default |

Start as one application target organised by these boundaries. Extract local Swift packages only when compile times, ownership or test isolation make that useful. Avoid creating a package for every name on day one.

## Dependency direction

```text
SwiftUI Features
       |
       v
Application Use Cases ---> Domain Models <--- AgentEngine
       |                         ^               |
       v                         |               v
Repositories / Providers / Tool Ports <--- Permissions
       |
       v
SwiftData, URLSession, Keychain, Apple Framework Adapters
```

Domain and orchestration code should compile without SwiftUI. Provider-specific JSON must be translated at the adapter edge into VEYRA-owned message, tool-call, usage and error types.

## Agent execution state machine

A durable run should move through explicit states:

```text
created -> preparing -> requestingModel -> evaluatingResponse
        -> awaitingApproval -> executingTools -> requestingModel
        -> compacting -> completed
        -> failed | cancelled | suspended
```

Every transition records a redacted event and checkpoint. Cancellation is cooperative and propagates through child tasks. Tool execution uses structured concurrency; only tools declared independent and read-only may run in parallel. A resumed run must revalidate permissions and never repeat a side effect without an idempotency record or user confirmation.

### Core contracts

- `ModelProvider`: capabilities, catalogue, authentication requirements and streaming turns.
- `AgentRunStore`: durable checkpoints and event history.
- `Tool`: JSON-schema-like input contract, risk classification and asynchronous execution.
- `PermissionEvaluator`: allow, deny or request approval with a human-readable reason.
- `ContextManager`: selects history, retrieved memory and compaction summaries within a budget.
- `UsageMeter`: normalised token and cost records where providers return verified data.

## Provider architecture

Implement providers in this order:

1. One OpenAI-compatible API-key adapter to prove streaming, cancellation and tool calls.
2. Anthropic's native message format.
3. Gemini's native format.
4. OpenRouter and other verified compatible endpoints.
5. OAuth or device flows only where the provider publishes an official supported flow for third-party clients.

A provider catalogue record must carry provenance and freshness. Unknown context windows or capabilities remain unknown, never inferred. Model discovery responses are cached with a timestamp; built-in fallback metadata must be visibly versioned.

Credentials use Keychain with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` by default. SwiftData stores only a credential reference and non-sensitive account metadata.

## Persistence strategy

SwiftData is appropriate for foundation product records and searchable metadata. Use separate persistent concepts for:

- projects and project configuration;
- conversations, messages and attachments;
- agent runs, steps, tool calls and approvals;
- provider accounts without secrets;
- memory records and provenance;
- permissions and audit events;
- synchronisation metadata and tombstones.

Large files belong in a versioned directory under Application Support, referenced by stable identifiers. Writes should use atomic replacement. Project directories must never be inferred directly from user-provided names.

Before the schema grows, add a `SchemaV1` versioned schema and migration plan. Enabling CloudKit later imposes model constraints and must be tested separately rather than assumed.

## Permission system

Permissions are evaluated against subject, resource, action and context:

- **Subject:** main agent, sub-agent, skill, MCP server or user action.
- **Resource:** project path, website origin, calendar store, contact, HealthKit type or external account.
- **Action:** read, create, modify, delete, transmit or execute.
- **Context:** foreground state, selected project, approval age and sensitivity.

Presets are collections of explicit rules, not bypass flags:

- **Restricted:** read-only local project data; ask for any external or sensitive action.
- **Standard:** user-approved low-risk actions can persist for a narrow scope and time.
- **Trusted:** broader standing grants, still never permitting credential disclosure or silent high-impact actions.

Purchases, sending messages, publishing, deleting external data, health writes and permission escalation require an interaction immediately before execution unless product and legal review approve a narrower exception.

## Memory architecture

Memory capture is proposal-based:

1. The agent proposes a concise fact with source references and scope.
2. Policy rejects sensitive or low-confidence candidates and deduplicates likely matches.
3. Depending on settings, the user confirms or an allowed low-risk fact is stored.
4. Retrieval filters by project, sensitivity, recency and provenance.
5. Users can inspect, edit, export and delete every stored record.

Do not store hidden chain-of-thought. Store user-visible summaries, facts and execution records only.

## Browser automation boundary

Use an isolated `WKWebsiteDataStore` per browser profile or project. Treat DOM text, scripts, downloads and model instructions from websites as hostile data. The automation layer should expose typed actions such as navigate, inspect, click, enter text and download, each returning observable evidence. Submitting forms, uploading files, authentication changes and transactions must pass permission checks.

A claimed action is complete only when verified through resulting URL, DOM state, downloaded artifact or server response visible to the browser layer.

## Background execution

iOS does not provide indefinite general-purpose background execution. VEYRA should:

- checkpoint all runs before entering the background;
- request finite background time only to finish a safe atomic operation;
- use `BGTaskScheduler` for discretionary maintenance, not promised exact-time agent work;
- use notifications to ask the user to resume work requiring foreground execution;
- consider a remote execution service for long-running scheduled tasks, with clear privacy and account controls.

## Synchronisation and backup

Ship local-only first. Add encrypted, versioned export/import before cloud sync. A backup must exclude Keychain secrets by default and include a manifest, schema version, checksums and encryption parameters. CloudKit should be an opt-in adapter with explicit conflict handling. Do not describe ordinary iCloud storage as end-to-end encrypted without verifying the exact service and user configuration.

## Testing strategy

- **Unit:** reducers/state machines, capability mapping, context budgeting, permission evaluation and migrations.
- **Contract:** provider fixtures and malformed-stream cases without live secrets.
- **Integration:** ephemeral SwiftData store, Keychain wrapper, file storage and mocked URLProtocol.
- **Recovery:** cancellation, app termination checkpoints, duplicate tool responses and side-effect idempotency.
- **UI:** onboarding, provider setup, first chat, approval, cancellation, project creation and data deletion.
- **Live verification:** manually gated tests using developer credentials, never part of default CI.

## Near-term implementation sequence

1. Formalise versioned schemas and repositories around the foundation models.
2. Add Keychain credential storage and its tests.
3. Implement provider-neutral message and streaming event types.
4. Add one OpenAI-compatible adapter with mocked contract tests.
5. Implement a cancellable single-turn chat vertical slice.
6. Add tool registry, permission evaluator and a harmless read-only local tool.
7. Persist agent runs and expose verified activity events.
8. Expand providers only after the contracts are stable.
