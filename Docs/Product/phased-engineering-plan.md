# VEYRA Phased Engineering Plan

**Repository:** `shplash/Veyra`  
**Planning baseline:** `main` at commit `3c86e469e1519e85221866800f581e67897c6f80`  
**Plan date:** 7 December 2026  
**Platform:** Native iPhone application using Swift 6, SwiftUI, SwiftData and native Apple frameworks

## Executive summary

VEYRA should be delivered through tested vertical slices rather than by building every subsystem simultaneously. The first meaningful release target is a **Foundational Agent Alpha** that proves the complete path from GitHub Actions through secure provider authentication, streamed chat, tool execution, permission checks and persistent task history.

The immediate priority is to verify and stabilise the existing uncompiled foundation, then add the GitHub Actions pipeline. Provider and agent work should begin only after `main` builds and tests reliably. Embedded Linux execution, broad native integrations, CloudKit and advanced sub-agents remain later tracks because they carry separate security, licensing and platform risks.

Estimated effort for the Foundational Agent Alpha:

- **Solo senior iOS engineer:** 14–20 person-weeks.
- **Two experienced engineers plus part-time QA/design:** approximately 9–13 calendar weeks.
- **Full product scope excluding an embedded Linux runtime:** approximately 45–70 person-weeks.
- **Embedded runtime, if approved:** an additional 8–16+ person-weeks after a 3–4 week feasibility spike.

These are planning estimates, not release commitments. They assume access to a Mac, a compatible Xcode installation, test provider credentials and prompt product decisions.

## 1. Current baseline

The repository currently contains a native SwiftUI application foundation with five-tab navigation, SwiftData models, basic local project and conversation operations, appearance settings and an XCTest target.

The following limitations are recorded in `handover.md` and `Docs/Product/feature-matrix.md`:

- Hosted CI run `48296593887` at `1bf4b78` (macOS 15, Xcode 16) built and tested the project: 145 tests executed, 0 failed, 0 skipped; Foundation-only typecheck and unsigned Release build passed. No physical-device or locked-device Keychain run has been performed.
- Provider authentication, model discovery and streaming are not implemented.
- The chat interface does not send real model requests.
- The agent engine, tool registry and permission evaluator are not implemented.
- Activity displays stored task records but is not connected to execution.
- No app icon suitable for release has been confirmed.
- The product licence, bundle identifier, Apple Developer team and final public name remain undecided.

This makes local build verification the first blocking task.

## 2. Delivery principles

1. **Build vertical slices.** Every phase must leave a user-visible path connected to real underlying behaviour.
2. **Keep `main` buildable.** Work through focused feature branches and pull requests.
3. **Secure credentials before networking.** No real provider key should enter the app before Keychain storage and log redaction exist.
4. **Stabilise one provider before adding many.** Prove streaming, cancellation, errors and tool calls before broadening the catalogue.
5. **Treat model output as untrusted.** Tool calls must pass schema validation, project scoping and permission evaluation.
6. **Do not depend on Linux execution.** The core agent must work with native tools and future local or remote execution adapters.
7. **Do not fabricate support.** Unknown context limits, modalities, reasoning controls and OAuth capabilities remain unknown.
8. **Use native Apple technology by default.** Third-party packages require a written dependency and licence review.
9. **Persist resumable state.** Conversations, tasks and agent checkpoints must survive normal termination where practical.
10. **Update truth-bearing documentation.** Every merged phase updates the feature matrix, architecture, roadmap, security documentation and `handover.md`.

## 3. Release structure

| Release | Included phases | Primary outcome |
|---|---:|---|
| Engineering baseline | 0–1 | Reproducible build, CI and secure application foundations |
| Foundational Agent Alpha | 2–3 | Real streamed chat plus bounded multi-step tool execution |
| Private Product Alpha | 4–5 | Multiple providers, project workspaces and inspectable memory |
| Extensibility Beta | 6–7 | Browser, skills, MCP and controlled advanced orchestration |
| Execution Preview | 8 | Approved local or remote command environment |
| Native Capability Beta | 9 | Selected Apple integrations, voice and automation |
| Release candidate | 10 | Backup, migration, accessibility, security and release quality |

The private alpha should not wait for an embedded Linux runtime, HealthKit, Bluetooth or full cloud synchronisation.

## 4. Dependency order

The critical path is:

**Build verification → CI/CD → versioned persistence → Keychain → provider contracts → first provider → streaming chat → agent state machine → tools → permission evaluation → persistent task activity**

Parallel work can begin only after the relevant contracts are stable:

- Provider expansion can run alongside later agent work after Phase 2.
- Runtime research can begin after Phase 1 but must not enter production before agent and project boundaries exist.
- Native integration prototypes can begin after the permission contract is stable.
- Browser, skills and MCP require the permission and audit systems from Phase 3.
- Cloud synchronisation should follow versioned export/import, not precede it.

## 5. Priority stack

The score is a relative planning aid: impact × confidence × ease ÷ 10.

| Workstream | Impact | Confidence | Ease | Score | Priority |
|---|---:|---:|---:|---:|---|
| Build verification and CI | 9 | 10 | 8 | 72.0 | P0 |
| Persistence and credential security | 10 | 9 | 6 | 54.0 | P0 |
| First provider and streamed chat | 10 | 8 | 5 | 40.0 | P0 |
| Agent loop, tools and permissions | 10 | 8 | 4 | 32.0 | P0 |
| Project files and memory | 8 | 7 | 5 | 28.0 | P1 |
| Provider breadth | 7 | 7 | 5 | 24.5 | P1 |
| Browser, skills and MCP | 7 | 5 | 3 | 10.5 | P1 |
| Backup and synchronisation | 8 | 5 | 3 | 12.0 | P1 |
| Embedded Linux runtime | 8 | 3 | 2 | 4.8 | Separate gated track |
| Broad native integrations | 6 | 5 | 3 | 9.0 | P2 |

## 6. Phase 0: Verify the foundation and establish CI/CD

**Estimate:** 1–2 person-weeks  
**Outcome:** VEYRA builds reproducibly and GitHub Actions produces a structurally valid unsigned IPA.

### Scope

1. Clone the repository on a Mac and open `Veyra.xcodeproj`.
2. Build the `Veyra` scheme against an installed iOS 18 simulator.
3. Run `VeyraTests`.
4. Fix Swift 6, SwiftData predicate, Info.plist, test-host or asset-catalogue issues.
5. Confirm the actual app target, product name, shared scheme, Release configuration, asset catalogue, app icon source, version settings and test target.
6. Add `.github/workflows/build.yml`, adapted from `shplash/IPAID`:
   - `macos-15` runner.
   - Manual `workflow_dispatch`.
   - `contents: write` permission.
   - Native Release device build using `Veyra.xcodeproj`.
   - No XcodeGen installation unless the repository is deliberately migrated to it.
   - `CURRENT_PROJECT_VERSION` set from `github.run_number`.
   - Xcode test execution using the shared scheme.
   - Unsigned `Release-iphoneos/Veyra.app` packaging under `Payload/`.
   - ZIP output named as an IPA.
   - Verification of `CFBundleShortVersionString` and `CFBundleVersion`.
   - Private draft release with the current IPA replacing obsolete assets.
   - `GITHUB_TOKEN` only, with no hardcoded credentials.
7. Add `.github/workflows/prune-runs.yml` based on the iPaid implementation:
   - Manual trigger.
   - `actions: write` and `contents: read`.
   - Concurrency protection.
   - Retain the two newest runs.
   - Delete only older completed runs.
   - Log retained, skipped and deleted runs.
   - Continue safely when an individual deletion fails.
8. Validate YAML and shell syntax.
9. Trigger the build workflow and record the real result.
10. Trigger the prune workflow only after enough disposable runs exist to verify its safeguards.

### Important packaging truth

The workflow should produce a valid IPA directory structure containing `Payload/Veyra.app`. Because the build is unsigned, it still requires an appropriate signing or installation process before it can run on a normal iPhone. The workflow must not describe an unsigned artifact as successfully installed unless installation is separately verified.

### Exit gate

- Debug simulator build succeeds.
- XCTest suite passes.
- GitHub Actions build succeeds on `macos-15`.
- IPA asset is present on a private draft GitHub release.
- Build number matches the Actions run number.
- Prune workflow retains the newest two runs and skips incomplete runs.
- Manual trigger instructions are recorded in `README.md` and `handover.md`.

## 7. Phase 1: Persistence, security and provider contracts

**Estimate:** 2–3 person-weeks  
**Outcome:** VEYRA has migration-safe storage, secure credential handling and provider-neutral domain contracts.

### Persistence work

- Introduce a versioned SwiftData schema.
- Add repository protocols so domain and agent code do not depend directly on SwiftUI or `ModelContext`.
- Define deletion rules for conversations, messages, attachments, tasks and future project files.
- Add an ephemeral in-memory store for tests.
- Add the minimum new records:
  - `Message`
  - `ProviderAccount`
  - `ModelSelection`
  - `AgentRun`
  - `AgentEvent`
  - `ToolInvocation`
  - `ApprovalRecord`
- Store large attachments in Application Support using stable identifiers rather than user-provided path names.

### Credential work

- Implement a `KeychainCredentialStore` actor.
- Default to `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`.
- Support create, read, update and delete.
- Store only opaque credential references in SwiftData.
- Prevent secret values from appearing in descriptions, errors, diagnostics or exported records.
- Add visible credential deletion and replacement behaviour.

### Provider contracts

Define VEYRA-owned types for:

- Provider identity and account configuration.
- Custom API base URLs.
- Model catalogue entries and provenance.
- Unknown versus verified capabilities.
- Text, image, file and tool content.
- Streaming text deltas.
- Tool-call deltas and completed calls.
- Token usage.
- Finish reasons.
- Retryability and provider errors.
- Timeouts and cancellation.
- Connection-test results.

### Exit gate

- Migration and repository tests pass.
- Keychain CRUD and deletion tests pass on simulator or device where supported.
- No production model contains an API key.
- Secret scanning finds no credentials in source or fixtures.
- Provider contracts compile without importing SwiftUI.
- Error and diagnostic descriptions are verified not to reveal test secrets.

## 8. Phase 2: First provider and secure streaming chat

**Estimate:** 4–6 person-weeks  
**Outcome:** A user can configure one real provider, discover models and hold a persistent streamed conversation.

### Initial provider

Implement one configurable OpenAI-compatible adapter first. This proves the common transport and can later support verified compatible services without pretending every endpoint behaves identically.

Required behaviour:

- API-key authentication.
- Configurable HTTPS base URL.
- Connection test.
- Model-list retrieval where the endpoint supports it.
- Non-streaming requests for tests and compatibility.
- SSE streaming with partial UTF-8 handling.
- Cancellation through structured concurrency.
- Request timeout.
- Retry metadata for transient failures.
- Correct handling of 400, 401, 403, 404, 408, 429 and 5xx responses.
- Provider-specific response decoding at the adapter boundary.
- Token usage capture where returned.
- Tool-call parsing, even though execution begins in Phase 3.

### Provider settings

Users must be able to:

1. Add a provider account.
2. Enter or replace its API key.
3. Configure a base URL when applicable.
4. Test the connection.
5. Refresh models.
6. Mark favourite models.
7. Select a default model.
8. Remove the account and its Keychain credential.

### Chat vertical slice

- Replace hardcoded or empty demonstration behaviour with real message state.
- Add a native message composer.
- Persist user and assistant messages.
- Show streamed output incrementally.
- Provide Stop, Retry and Regenerate controls.
- Display actionable authentication, network and model errors.
- Restore conversation history after relaunch.
- Allow model selection per conversation.
- Show context and usage only from verified provider data or clearly labelled estimates.

### Testing

- `URLProtocol` request-construction tests.
- Recorded JSON and SSE fixtures.
- Split UTF-8 and split JSON event tests.
- Malformed event handling.
- Cancellation and timeout tests.
- 401, 403 and 429 tests.
- Stream completion without a terminal event.
- App relaunch and conversation restoration.
- Manually gated live test using a developer-owned key.

### Exit gate

A user can add a real provider, test it, select a discovered model, send a message, watch a real stream, cancel it and resume the conversation after relaunch. The API key never appears in SwiftData, logs, messages or diagnostics.

## 9. Phase 3: Foundational agent engine, tools and permissions

**Estimate:** 5–7 person-weeks  
**Outcome:** VEYRA can complete a bounded multi-step task with real tools and transparent approvals.

### Agent state machine

Implement the durable state sequence described in `Docs/Architecture/architecture.md`:

- Created.
- Preparing.
- Requesting model.
- Evaluating response.
- Awaiting approval.
- Executing tools.
- Compacting.
- Completed.
- Failed.
- Cancelled.
- Suspended.

Every state transition writes a redacted event and checkpoint. Cancellation must propagate through model and tool tasks.

### Tool registry

Each tool exposes:

- Stable identifier.
- Human-readable name and description.
- Input schema.
- Risk tier.
- Permission requirements.
- Timeout.
- Concurrency characteristics.
- Execution method.
- Structured result or error.

### Initial tool set

| Tool | Risk | Behaviour |
|---|---:|---|
| Current date and time | 0 | Return verified device date, time zone and locale |
| Calculator | 0 | Parse bounded mathematical expressions without arbitrary code execution |
| Project file listing | 0 | List only the current authorised project root |
| Project file reading | 0 | Read bounded text content from authorised paths |
| Project search | 0 | Search authorised project content with output limits |
| Project file creation | 1 | Create a new file after policy evaluation |
| Project file modification | 1 | Apply a validated write with conflict protection |
| Basic web search | 2 | Use an explicitly configured search service and label external content as untrusted |

File paths must be resolved by the application against a project root. Model-generated `../`, symbolic-link and encoded traversal attempts must be rejected.

### Permission system

Implement Restricted, Standard and Trusted presets as collections of explicit rules rather than bypass switches.

The evaluator returns:

- Allow.
- Deny.
- Ask for approval.

An approval binds to the canonical tool identifier, validated argument hash, resource, requester and expiration. Material argument changes invalidate approval.

### Task and Activity integration

- Bind execution to the existing `AgentTask` concept or migrate it into the versioned run model.
- Display queued, running, waiting, completed, failed and cancelled states.
- Show current tool, concise inputs, result summaries and errors.
- Add cancellation and approval controls.
- Never display hidden chain-of-thought.
- Recover safe interrupted work from checkpoints.
- Do not silently repeat write operations.

### Exit gate

- A model can issue multiple tool calls and receive their results.
- At least one three-step agent task completes end to end.
- Project traversal attacks are denied.
- Write operations require the configured approval.
- Changed arguments invalidate an existing approval.
- Cancellation works during model requests and tool execution.
- Interrupted read-only work can resume.
- Side effects are not silently duplicated.
- Activity reflects real execution events.

Completion of this phase produces the **Foundational Agent Alpha**.

## 10. Phase 4: Provider breadth and model catalogue

**Estimate:** 4–6 person-weeks  
**Outcome:** Several model families work through the same chat and agent contracts.

### Provider sequence

1. OpenAI native or verified OpenAI-compatible configuration.
2. Anthropic native Messages adapter.
3. Google Gemini native adapter.
4. OpenRouter.
5. Verified profiles for DeepSeek, Moonshot/Kimi, Qwen, xAI, Mistral and Groq.
6. User-defined OpenAI-compatible endpoints.

A profile is enabled only after its authentication, model-list, streaming, tool-call and error behaviour has been verified. Similar JSON formats do not automatically prove compatibility.

### Capabilities

- Multiple accounts per provider.
- Model favourites.
- Conversation and project defaults.
- Catalogue refresh and cache timestamps.
- Provider and model provenance.
- Known context limits only.
- Verified modalities only.
- Provider-specific reasoning controls.
- Usage and cost records based on returned values or clearly labelled estimates.
- Official OAuth or device flows only where third-party application support is documented and appropriate.

### Exit gate

Every enabled adapter passes a shared contract suite for authentication, streaming, cancellation, malformed responses, usage parsing and tool calls. A provider-specific failure cannot corrupt the common conversation or agent state.

## 11. Phase 5: Project workspaces, files, context and memory

**Estimate:** 5–7 person-weeks  
**Outcome:** Projects become genuine isolation and knowledge boundaries.

### Scope

- Stable project directories under Application Support.
- Atomic file writes.
- Document picker import with security-scoped URL handling.
- Conversation-to-project assignment.
- Project instructions.
- Project-specific provider and model defaults.
- Scoped context assembly.
- Context-window budgeting.
- Initial compaction with source references.
- Global, project and conversation memory records.
- User-visible provenance, confidence, retention and scope.
- Memory proposal, review, edit and deletion.
- Search across conversations, memory and supported project files.
- Complete project export and deletion.

### Exit gate

- Two projects remain isolated under traversal, malformed-path and cross-project tool tests.
- Every memory item is visible, editable and deletable.
- Automatic memory capture obeys user settings.
- Deleting a project removes its database rows, files, indexes and memory references.
- Compacted context preserves provenance and does not present a summary as a verbatim source.

Completion of this phase, combined with Phase 4, produces the **Private Product Alpha**.

## 12. Phase 6: Browser automation, skills and MCP

**Estimate:** 6–8 person-weeks  
**Outcome:** VEYRA supports controlled external content and extensibility.

### Browser automation

- Isolated `WKWebsiteDataStore` profiles.
- Typed navigate, inspect, click, enter-text, scroll, download and screenshot actions.
- Evidence from resulting URLs, DOM state or download records.
- Origin restrictions and cookie controls.
- Prompt-injection labelling.
- Approval before form submission, uploads, authentication changes or transactions.

### Skills

- Folder-based skills with `SKILL.md`.
- Metadata, version, source and requested capabilities.
- Install, import, enable, disable and remove.
- Global and project scope.
- Capability-difference review during updates.
- Scripts remain disabled unless an approved execution environment exists.

### MCP

- Start with remote MCP connections.
- Authentication and secure credential references.
- Tool and resource discovery.
- Per-project enablement.
- Permission evaluation for every discovered tool.
- Connection status and diagnostics.
- Local MCP support waits for an approved execution runtime.

### Exit gate

Hostile webpage, skill or MCP content cannot grant itself permissions. External writes require approval and return observable evidence.

## 13. Phase 7: Advanced orchestration

**Estimate:** 4–6 person-weeks  
**Outcome:** Longer tasks and specialised agents remain understandable and bounded.

### Scope

- Sub-agent delegation.
- Explicit child permission scopes.
- Configurable concurrency and token budgets.
- Parent aggregation of child results.
- Retry and recovery policy.
- Scheduled-task records.
- Foreground and suspended-state handling.
- `BGTaskScheduler` only for eligible maintenance.
- Notifications prompting users to resume foreground-required work.
- Tool output limits and context compaction improvements.

### Exit gate

Sub-agents cannot acquire permissions broader than their parent. The interface distinguishes running, suspended, cancelled and remotely running work. No exact-time or indefinite background execution is promised on iOS.

## 14. Phase 8: Execution environment decision and implementation

**Estimate:** 3–4 person-weeks for the decision spike; 8–16+ additional weeks if approved  
**Outcome:** Real command execution through a legally and technically approved architecture.

### Decision spike

Compare:

- Native typed tools only.
- Restricted JavaScriptCore scripting.
- User-hosted remote runner.
- Managed remote runner.
- Embedded user-mode Linux.
- Hybrid execution.

Evaluate licensing, App Store distribution, filesystem isolation, networking, cancellation, resource limits, suspension, package support and maintenance burden.

### Production requirements

- `ExecutionEnvironment` protocol independent of the agent loop.
- Project-scoped filesystem.
- Real streamed process output.
- Real exit status.
- Output, storage and time limits.
- Command cancellation.
- Environment-variable secret broker.
- Network policy.
- Resource status.
- Native terminal with PTY behaviour where supported.
- No fabricated terminal output.

### Exit gate

The selected environment passes isolation, cancellation, memory-pressure, suspend/resume, licence and distribution reviews. If no option passes, VEYRA continues with native tools and does not ship a fake terminal.

## 15. Phase 9: Native integrations and voice

**Estimate:** 6–10 person-weeks, depending on selected integrations  
**Outcome:** VEYRA performs narrow, permission-aware iPhone actions.

Implement in increasing risk order:

1. Clipboard and document picker.
2. Notifications.
3. Calendar and Reminders.
4. Photos and Vision/OCR.
5. Location and Maps.
6. Contacts.
7. Speech recognition and text-to-speech.
8. App Intents, Shortcuts and Share extension.
9. HealthKit only after dedicated privacy review.
10. Bluetooth only for a defined supported use case.

Each integration should expose separate read and write actions. Writes require the appropriate approval and audit entry.

## 16. Phase 10: Backup, synchronisation and release hardening

**Estimate:** 6–8 person-weeks  
**Outcome:** A dependable release candidate with migration and recovery paths.

### Scope

- Versioned encrypted export/import.
- Authenticated encryption and integrity checks.
- Backup manifest and checksums.
- Restore drill.
- Keychain secrets excluded by default.
- Optional CloudKit synchronisation after export/import is reliable.
- Explicit conflict resolution and tombstones.
- Accessibility audit.
- Dynamic Type and VoiceOver verification.
- Performance and memory testing.
- Privacy manifest review.
- Diagnostics export with content preview and redaction.
- Critical XCUITest flows.
- Crash-safe schema migration.
- App Store assets and metadata.
- Final product name, licence, privacy policy and terms.

### Exit gate

The release candidate passes the feature matrix, security gates, migration tests and a documented backup-and-restore exercise.

## 17. Test strategy and merge gates

| Layer | Required coverage |
|---|---|
| Build | Simulator Debug, device Release without signing, warnings reviewed |
| Persistence | Migrations, deletion, relationships, ephemeral store |
| Keychain | CRUD, replacement, deletion, inaccessible-state errors |
| Providers | Request JSON, SSE, malformed data, errors, timeout, cancellation |
| Agent | State transitions, multiple calls, retries, cancellation, recovery |
| Tools | Schema validation, output limits, path traversal, file conflicts |
| Permissions | Allow, deny, ask, expiry, argument mutation, scope escalation |
| UI | Provider setup, first chat, stop, retry, approval, task cancellation |
| Security | Secret scanning, redacted diagnostics, malicious inputs |
| Live verification | Manually gated provider tests with developer credentials |
| CI workflows | Permissions, packaging, release replacement and prune safety |

A pull request cannot merge when:

- The project does not build.
- Tests fail.
- A new capability lacks error and cancellation handling.
- Credentials can appear in logs or persistence.
- Documentation claims behaviour not demonstrated by code and tests.
- A user-visible control is presented as functional while still being a placeholder.

## 18. Engineering workflow

### Branches

Use one branch per coherent slice, for example:

- `fix/foundation-build`
- `ci/ipa-workflows`
- `feat/versioned-persistence`
- `feat/keychain-credentials`
- `feat/openai-compatible-provider`
- `feat/streaming-chat`
- `feat/agent-state-machine`
- `feat/tool-registry`
- `feat/permission-approvals`

### Commits

Prefer focused messages:

- `fix: make foundation compile under Swift 6`
- `ci: add unsigned IPA build workflow`
- `test: cover workflow packaging assumptions`
- `feat: store provider credentials in Keychain`
- `feat: stream provider responses with cancellation`
- `feat: execute scoped project tools`
- `docs: update provider and agent handover`

### Pull-request evidence

Every pull request should state:

- User-visible change.
- Architecture change.
- Files and schemas changed.
- Tests run and results.
- Manual verification performed.
- Security and privacy effects.
- Known limitations.
- Documentation updated.

## 19. Decisions required from the owner

| Decision | Needed by | Default if undecided |
|---|---|---|
| Product and repository licence | Before outside contributions or runtime integration | Keep repository private with no licence |
| Bundle identifier and Apple Developer team | Before signed device/TestFlight builds | Continue unsigned CI |
| Minimum iOS version | Before private alpha | Retain iOS 18 |
| First live provider credentials | Phase 2 verification | Use mocked tests only; do not claim live success |
| Basic web search service | Before web-search tool | Omit the tool rather than hardcode an unapproved service |
| Managed remote execution acceptance | Phase 8 | Native tools only |
| Embedded Linux requirement | Phase 8 | Treat as optional research |
| VEYRA trademark and App Store clearance | Before public beta | Continue using VEYRA as a working name |
| CloudKit requirement | Before Phase 10 | Ship local-only plus encrypted export/import |
| Analytics and crash reporting | Before external beta | No third-party collection |

## 20. Principal risks

| Risk | Consequence | Control |
|---|---|---|
| Existing project has never compiled | All estimates become unreliable | Complete Phase 0 before feature work |
| Provider API variation | Broken streaming or tool calls | Native adapters and shared contract tests |
| Credential leakage | Account compromise | Keychain references, redaction and secret scanning |
| Prompt injection | Unintended external actions | Code-enforced permissions outside the model |
| SwiftData schema growth | Data loss during updates | Versioned schemas and migration tests |
| iOS background limits | Interrupted long tasks | Durable checkpoints and honest suspended states |
| Runtime licensing/App Review | Feature cannot ship | Separate ADR and legal/distribution gate |
| Feature breadth | Long period without a usable release | Alpha after Phase 3; defer non-critical breadth |
| Cloud conflict complexity | Corrupted or duplicated records | Export/import first, explicit conflict model later |
| Provider and search costs | Unexpected user expense | Per-account usage display and user-owned credentials |
| Over-abstraction | Slow delivery | One app target initially; extract packages only when justified |

## 21. First ten working days

Assuming one experienced iOS engineer:

| Day | Target |
|---:|---|
| 1 | Clone, inspect schemes and run the first Xcode build |
| 2 | Fix compiler, target, test-host and asset issues |
| 3 | Run tests and create a clean verification commit |
| 4 | Implement VEYRA build workflow without XcodeGen |
| 5 | Implement unsigned IPA packaging and draft-release handling |
| 6 | Add prune workflow and workflow validation tests |
| 7 | Trigger and diagnose the first real GitHub Actions build |
| 8 | Verify IPA structure, version and build number |
| 9 | Introduce versioned SwiftData schema and ephemeral tests |
| 10 | Merge Phase 0, update documentation and begin Keychain work |

## 22. Next steps

1. Create `fix/foundation-build` from `main`.
2. Build and test the current Xcode project on a Mac before modifying architecture.
3. Record the Xcode version, simulator and results in `handover.md`.
4. Fix foundation defects through a focused pull request.
5. Implement and trigger both GitHub Actions workflows.
6. Confirm the actual IPA artifact before reporting CI success.
7. Begin Phase 1 with versioned persistence and Keychain storage.
8. Do not start provider breadth, browser automation or runtime integration until the first secure streamed-chat path works.
9. Update `Docs/Product/feature-matrix.md` at every phase exit.
10. Treat completion of Phase 3 as the first meaningful VEYRA product milestone.
