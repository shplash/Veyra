# VEYRA Architecture

## Executive summary

VEYRA is a native, local-first iPhone application with a SwiftUI shell and Phase 1 storage, credential and provider-contract foundations. The application uses SwiftData through `VeyraPersistence.makeContainer()`. Repository APIs, a Keychain actor and an attachment-file actor exist, but the existing views still query and mutate SwiftData directly. These foundations are not a working chat or agent product.

On `feat/phase-2-provider-streaming` there is one OpenAI-compatible streaming adapter and an SSE parser, exercised only against a mocked `URLProtocol` network. There is no model discovery, connection test, chat integration, live provider call, tool execution, MCP client or runtime permission evaluator. The next product milestone remains one secure, cancellable chat vertical slice before broad provider coverage. The boundaries below distinguish current code from the target architecture; declarations and stored records do not establish operational support.

The on-device Linux environment is not part of the foundation. It is a separate product and legal decision because executable runtimes on iOS face App Store, background-execution, resource and copyleft constraints. VEYRA's agent and tool protocols must not depend on a Linux runtime, allowing native, remote and later on-device tools to coexist.

## Platform baseline

- **Platform:** iPhone only for the first public release.
- **Language:** Swift 6 with complete concurrency checking.
- **Interface:** SwiftUI, with UIKit bridging only where a native SwiftUI API is insufficient.
- **Persistence:** versioned SwiftData for records; UUID-addressed attachment files under Application Support; Keychain for credentials. Export/archive versioning and a project workspace are not implemented.
- **Networking:** planned native URLSession, URLSessionWebSocketTask where needed and native authentication sessions; no transport is implemented.
- **Minimum OS:** iOS 18 in the foundation. Reassess against target market and required APIs before beta.
- **Dependencies:** none at foundation; every proposed package needs written review.

## Current foundation boundaries

| Source | Implemented responsibility | Integration boundary |
|---|---|---|
| `Veyra/App/VeyraApp.swift` | Constructs the current schema container and injects it into SwiftUI | Store initialisation failure is fatal; no recovery UI |
| `Veyra/Persistence/VeyraSchema.swift` | Versioned models, migration plan, persistent/in-memory/explicit-URL containers | Stored run/tool/approval records do not execute or authorise anything |
| `Veyra/Persistence/Phase1Foundation.swift` | Repository protocols and implementation, attachment actor, Keychain actor | Separate APIs; no combined database/file/credential transaction |
| `Veyra/Providers/ProviderContracts.swift` | Foundation-only, provider-neutral Codable/Sendable value types | Contracts only |
| `Veyra/Providers/ServerSentEvents.swift` | Byte-level SSE parser (CR, LF, CRLF, BOM, per-line UTF-8 decoding, size limits) | Parser only; no transport |
| `Veyra/Providers/OpenAICompatibleAdapter.swift` | `chat/completions` streaming adapter: Bearer key read through `ProviderCredentialReading`, HTTPS-only base URL, redirects refused, typed `ProviderError` mapping, cancellation through `AsyncThrowingStream` termination | Mocked-network tests only; not wired to chat or Settings; non-streaming requests, connection test and model listing not implemented |
| `Veyra/Features/` | Local record screens, counts, navigation and appearance | Still uses `@Query` and `ModelContext`, not repository injection |

Current data flow is `SwiftUI -> SwiftData container`. Separately, `SwiftDataRepository -> private ModelContext`, `AttachmentFileStore -> filesystem` and `KeychainCredentialStore -> Security` provide foundations for future use cases. The UI does not connect those services into a provider setup or messaging workflow. Settings account count and Restricted/external-action labels are static placeholders, not account discovery or policy enforcement. Conversation detail still contains placeholder copy mentioning credential storage as future work; the Keychain foundation now exists, but its settings integration does not.

## Proposed module boundaries

These are target responsibilities, not a list of implemented modules.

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

Phase 1 declares `AgentRunState` and stores runs, events, invocations and approvals. `transitionAgentRun` persists a requested state and timestamps; it does not enforce the transition graph, run a model or tool, evaluate approvals, checkpoint executing work or implement recovery. The state machine and core service protocols below remain design requirements.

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

### Implemented contracts

`ProviderContracts.swift` imports Foundation only. It defines provider/account configuration, catalogue provenance, capability evidence, content values, stream-event/tool-call values, usage, finish reasons, structured errors, timeout/cancellation values and connection-test results. Provider identifiers and modality enum cases are vocabulary, not supported integrations. Optional context limits and modality sets preserve unknown metadata; `nil` modalities are distinct from known-empty sets. Capability evidence distinguishes unknown, verified and unsupported and retains its source.

Account initialisation and decoding validate a nonempty trimmed display name and any custom base URL. URLs require HTTPS and a host, with no userinfo, query or fragment. Timeout initialisation and decoding enforce 1–600 seconds. Provider errors derive fixed messages from `ProviderErrorKind`; connection-test failures carry an error kind rather than arbitrary diagnostic text. These contracts neither perform a connection test nor enforce transport timeout/cancellation at runtime. Other content/metadata fields are not a general-purpose sanitisation boundary.

### Planned adapters

Implement providers in this order:

1. One OpenAI-compatible API-key adapter to prove streaming, cancellation and tool calls.
2. Anthropic's native message format.
3. Gemini's native format.
4. OpenRouter and other verified compatible endpoints.
5. OAuth or device flows only where the provider publishes an official supported flow for third-party clients.

A provider catalogue record must carry provenance and freshness. Unknown context windows or capabilities remain unknown, never inferred. Model discovery responses are cached with a timestamp; built-in fallback metadata must be visibly versioned.

Credentials use Keychain with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` by default. SwiftData stores only a credential reference and non-sensitive account metadata.

## Persistence strategy

SwiftData is the current record store. `VeyraSchemaV1` preserves the three original project, conversation and task model shapes. `VeyraSchemaV2` declares twelve models: `VeyraProject`, `Conversation`, `AgentTask`, `Message`, `Attachment`, `ProviderAccount`, `ModelSelection`, `AgentRun`, `AgentEvent`, `ToolInvocation`, `ApprovalRecord` and `CredentialCleanup`. Public model aliases point to V2. `CredentialCleanup` is a durable outbox record for Keychain references that must be removed after a cross-store operation.

`VeyraMigrationPlan` uses a custom V1-to-V2 stage. After migration it resolves legacy conversation/task `projectID` values against existing projects and fills the new relationships and inverses. Unmatched IDs remain stored without inventing a project. On-disk tests seed both an independently defined released unversioned Phase 0 schema and explicit V1, release seed containers, reopen through the migration plan, verify original data and relationships, perform new CRUD, reopen again and verify cascades. This is evidence for those fixtures, not every future or corrupted store.

### Repository boundary

`@MainActor` protocols cover projects, conversations, messages, provider accounts and agent runs. `SwiftDataRepository` owns a private context with autosave disabled, returns immutable Sendable records, validates related IDs and UUID-form credential references, and saves mutations explicitly. Failed saves roll back, discard the failed private context and replace it with a fresh autosave-disabled context before throwing fixed `RepositoryError` values. Read-only failure tests verify same-repository, fresh-context and reopened-store reads. Complete project enumeration has no silent 500-record cap; provider-reference replacement validates stored metadata before mutation. It is not a repository for every V2 record and has not replaced direct SwiftData access in the views. A run-state update is persistence, not orchestration.

### Relationship and deletion ownership

| Deleted owner | Cascaded database records |
|---|---|
| Project | Its conversations, tasks, attachments and model selections, plus descendants of owned conversations |
| Conversation | Its messages, attachments, agent runs and model selections |
| Provider account | Its model selections, not project/conversation scope owners |
| Agent run | Its events, tool invocations and approvals |
| Tool invocation | Its approvals, not the parent run |

Leaf deletion preserves parent records and nullifies inverse references. Cascades follow relationships, not arbitrary matching UUID fields. Records can be standalone; migration retains orphan IDs. Attachment rows may belong to both a project and a conversation, so deleting either owner cascades those rows. This graph is not a complete future workspace-retention policy.

### Attachment and credential lifecycles

`AttachmentFileStore` is an actor with a default root at `Application Support/VEYRA/Attachments`. Filenames are lowercase UUIDs with an `.attachment` extension, never user names. Writes use atomic replacement with complete-file-protection options and return byte counts and SHA-256 digests. Reads do not automatically verify the stored digest. Root checks, regular-file type checks and single-hard-link checks reject observed symlinks, hardlinks, directories and unsafe root substitutions. I/O is still path based: checks and subsequent reads/writes/deletes are not one race-free operation, leaving a time-of-check/time-of-use risk.

Orphan cleanup accepts an explicit retained-ID set and only considers canonical attachment filenames. It preserves unrelated/malformed names; it is not scheduled or connected to database deletion. Database cascades do not delete bytes, and file writes do not create attachment rows. Callers must coordinate metadata, file deletion, failed-write cleanup and retention. This is an attachment primitive, not a project file browser, importer or permission-scoped workspace.

`KeychainCredentialStore` is a separate actor using real Security CRUD, non-secret status checks, update/replace and explicit deletion APIs. Provider accounts store only opaque credential references, never credential values. `ProviderCredentialCoordinator` owns the user-facing account lifecycle: it persists an orphan-cleanup journal before writing a new Keychain item, commits account-reference changes and cleanup intent in one SwiftData save, then retries old or orphaned-item deletion. It treats only missing Keychain items as idempotent absence; locked, unavailable and other failures leave durable cleanup work. Settings exposes account metadata, credential state, add, replace, remove-credential and delete-account actions without exposing references or secret values. The coordinator does not coordinate attachment bytes, and the existing attachment TOCTOU and stale-retention limitations remain.

Future persistence concepts include memory provenance, permission grants, sync metadata and tombstones. CloudKit and encrypted export/import are not implemented and require separate schema and migration validation.

## Permission system

This section and the memory, browser, background and backup sections below describe target behaviour. Persisted approval/event records and static Settings labels do not implement these services.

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

### Recorded Phase 1 evidence

Hosted run `48019206298` at `37d132f4911d7699d03d70b6779d1ab3c7de9b4d` executed 89 tests: 88 passed and one attachment-protection test failed with two simulator file-protection metadata assertions. That historical run failed; it is superseded by the passing recovery below, not reclassified as a success. Migration fixtures, repository/relationship tests, provider-contract tests and real Security Keychain CRUD did execute and pass in that run. The Keychain evidence is not merely status mapping, but it remains ad-hoc-signed simulator evidence, not physical-device locked-state or protection proof.

Current source at `b8ecad03cd4d0eebff122d52ae6679bdc753dc53` retains that storage-policy distinction, removes the repository's silent 500-project cap, validates existing provider metadata before credential-reference mutation, and replaces the repository context after a failed save. Hosted run `48051336972` passed at that exact revision: 95 tests executed, zero failures and zero skipped, plus Foundation-only typecheck, unsigned device Release build and IPA artifact verification. Run `48049660621` previously executed 93 tests with one failed rollback regression; the latest run proves the targeted recovery. Historical fixtures use unique temporary directories retained for test-host/OS cleanup; no unlink warnings were found. The editable-model checksum diagnostic remains. See `handover.md` for suite counts, artifact hash and device/security limits. PR #3 remains unmerged; Phase 2 is on `feat/phase-2-provider-streaming` (see handover.md). Hosted run 48334090751 at 05f31ab: 261 tests, 0 failed.

### Credential lifecycle closure

V1/V2 are frozen; V3 adds a durable credential-cleanup outbox and permits accounts without credentials. The app constructs one Keychain actor, one coordinator and one presentation model. Settings exposes add, replace/restore, remove-credential and delete-account actions without networking. Cleanup intent precedes new secret writes; metadata-reference changes and old-reference cleanup are saved together. An operation gate prevents recovery racing suspended mutations. Startup/list/pre-post mutation/explicit recovery is idempotent and never deletes a live reference.

Migration, lifecycle and presentation tests passed in hosted run [48296593887](https://github.com/shplash/Veyra/actions/runs/48296593887) at `1bf4b78` (145 tests, 0 failed, 0 skipped). Attachment deletion, path TOCTOU, stale pruning snapshots, legacy ownership and release replacement remain separate findings tracked in the security model. No Phase 2 adapter, provider request, workflow change or ownership reassignment is included.

### Continuing coverage requirements

- **Unit:** reducers/state machines, capability mapping, context budgeting, permission evaluation and migrations.
- **Contract:** provider fixtures and malformed-stream cases without live secrets.
- **Integration:** ephemeral SwiftData store, Keychain wrapper, file storage and mocked URLProtocol.
- **Recovery:** cancellation, app termination checkpoints, duplicate tool responses and side-effect idempotency.
- **UI:** onboarding, provider setup, first chat, approval, cancellation, project creation and data deletion.
- **Live verification:** manually gated tests using developer credentials, never part of default CI.

## Near-term implementation sequence

The sequence is unchanged. Steps 1–3 now have Phase 1 foundation implementations; the current foundation recovery gates passed as recorded above; review and merge remain separate decisions. Steps 4 onward remain future work, not enabled capabilities.

1. Formalise versioned schemas and repositories around the foundation models.
2. Add Keychain credential storage and its tests.
3. Implement provider-neutral message and streaming event types.
4. Add one OpenAI-compatible adapter with mocked contract tests.
5. Implement a cancellable single-turn chat vertical slice.
6. Add tool registry, permission evaluator and a harmless read-only local tool.
7. Persist agent runs and expose verified activity events.
8. Expand providers only after the contracts are stable.
