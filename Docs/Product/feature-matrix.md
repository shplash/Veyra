# VEYRA Feature Implementation Matrix

Status meanings:

- **Implemented:** real behaviour is connected and covered at the stated level.
- **Partial:** useful real behaviour exists, but the product requirement is incomplete.
- **Planned:** no production implementation.
- **Blocked:** requires an external product, legal or platform decision.
- **Unverified:** code exists but has not yet passed the required build or test environment.

## Evidence checkpoint

Phase 1 foundations exist on `feat/phase-1-foundation`; PR #3 remains unmerged. Run `48019206298` at `37d132f4911d7699d03d70b6779d1ab3c7de9b4d` executed 89 tests: 88 passed and one attachment-protection test failed with two simulator metadata assertions. The run failed; this matrix does not declare Phase 1 acceptance green. Passing suites from that run are evidence for that commit and scope, not proof of later source or device behaviour.

Recovery commit `b8ecad03cd4d0eebff122d52ae6679bdc753dc53` retains the requested-protection distinction, removes a silent 500-project enumeration cap, validates existing provider metadata before credential-reference replacement and recreates the repository context after failed saves. Run `48051336972` passed at that revision: 95 tests executed, zero failures, zero skipped; Foundation-only typecheck, unsigned Release build, IPA validation and artifact upload also passed. Real Security Keychain CRUD passed on the ad-hoc-signed simulator; no physical-device locked-state or hardware file-protection proof is claimed. See the [architecture](../Architecture/architecture.md) and [security model](../Security/security-model.md) for lifecycle and test boundaries.

Current credential-lifecycle closure adds Settings account management, a shared coordinator and a durable V3 cleanup outbox. Hosted run [48296593887](https://github.com/shplash/Veyra/actions/runs/48296593887) at `1bf4b78` executed them: 145 tests, 0 failed, 0 skipped, plus unsigned Release build. Not verified: rendered UI, physical device, locked-device Keychain. The unchanged canonical Phase 1 requirement for visible replacement/deletion is being implemented, not removed or deferred. The six outstanding audit findings are tracked individually in the security model.

## Implementation matrix

| Feature | Status | Technical dependency | Test status | Known limitation |
|---|---|---|---|---|
| Native iPhone app shell | Partial | SwiftUI, iOS 18 | Compiled and linked in hosted CI run 47807414778 | Foundation only; no provider or agent engine |
| Home dashboard | Partial | SwiftUI, SwiftData queries | Compiled in hosted CI | Shows only real local counts; no provider status yet |
| Five-area navigation | Partial | SwiftUI `TabView` | Compiled in hosted CI | Information architecture needs user testing |
| Light/dark/system appearance | Partial | `AppStorage`, SwiftUI | Compiled in hosted CI | No snapshot/contrast suite yet |
| Project records | Partial | V2 SwiftData schema; project repository | Model, repository and relationship tests passed at `37d132f` in run `48019206298` | Views still use direct SwiftData; no workspace or repository-driven UI |
| Conversation records | Partial | V2 schema, conversation/message repositories | CRUD, ordering and cascade tests passed at `37d132f` | Message storage is a foundation API; UI has no message composer or provider calls |
| Agent task records | Partial | V2 schema | Status round-trip and relationship tests passed at `37d132f` | No engine creates or executes tasks |
| Local project creation/deletion | Partial | SwiftUI, direct SwiftData | Compiled in hosted CI; no UI test | Database cascades do not delete attachment bytes or credentials; no deletion confirmation |
| Local conversation creation/deletion | Partial | SwiftUI, direct SwiftData | Compiled in hosted CI; no UI test | No message composer; no coordinated file cleanup |
| Versioned schema and migration | Partial | Frozen V1/V2; V3 with nullable reference and cleanup outbox | Historical V1 migration passed; V2-to-V3 disk migration/reopen and journal tests passed in run `48296593887` | Twelve V3 records; no arbitrary/corrupt-store guarantee or ownership-reassignment fix |
| Repository foundation | Partial | Main-actor protocols, private `ModelContext`, Sendable records | Repository, relationship, rollback, 501-record and malformed-metadata suites passed at `b8ecad0` / run `48051336972` | Explicit saves/rollback and fixed errors; not every record has a repository; views not migrated |
| GitHub Actions build/test workflow | Implemented | GitHub Actions macOS 15, Xcode 16 | Historical Phase 0 run `47825554865` and Phase 1 run `48051336972` passed; `.xcresult` gate reported 95/0/0 | Privileged draft-release job is skipped on PRs; historical cleanup/prune execution remains unverified |
| CI privilege separation | Implemented | GitHub Actions job-level permissions | Workflow/source review and historical pull-request behaviour | `build` holds `contents: read` only; privileged release is `workflow_dispatch` on `main` only, without source checkout |
| Unsigned IPA packaging | Partial | Release device build, `ditto`, workflow artifact | Historical run `47825554865`: Release build and artifact/release IPA byte equality verified | Historical Phase 0 proof, not current Phase 1 artifact acceptance; normal-device installation requires signing |
| Private draft-release publication | Partial | Workflow artifact transfer, `gh release`, draft check | Run `47825554865` on `main` created a private draft and verified the 176488-byte IPA upload | First creation/upload verified; does not prove replacement cleanup |
| Draft-release asset cleanup safety | Deferred, unsafe replacement boundary | `--clobber` and broad `Veyra-*.ipa` filtering | No failure-atomic replacement or unrelated-asset preservation proof | Old asset can disappear before replacement succeeds; broad predicate can match unrelated assets; workflow unchanged |
| Workflow-run pruning | Partial, unverified | GitHub Actions API, repository token | Safeguards and dry-run logic statically reviewed; observed workflow-specific history contained no runs | No preview/deletion proof; needs disposable completed runs and dry run first |
| App icon | Implemented (user-confirmed visible in LiveContainer) | `AppIcon.appiconset` (single 1024 px universal icon, RGB, no alpha), `ASSETCATALOG_COMPILER_APPICON_NAME` | Asset checked locally (size, no alpha); catalogue compilation not yet run in CI | Not yet seen on a device or home screen; source image was supplied as a JPEG renamed `.png` and was re-encoded as a true PNG |
| Provider abstraction | Partial | Foundation-only provider-neutral value contracts | Nineteen contract tests passed at `37d132f`; isolated typecheck passed in the observed steps of `48049660621` and `48051336972` | Identifiers, content/events and metadata are not adapters, connection tests or provider/modality support |
| Secure API-key storage | Partial | Security-backed shared Keychain actor | Historical real CRUD/policy tests passed; no-secret status query passed in run `48296593887` | SwiftData holds only references; no physical-device lock/protection proof |
| Provider credential lifecycle | Partial (CI-verified, simulator only) | Settings, shared coordinator/model, V3 cleanup outbox | Add/replace/remove/delete, failure ordering, restart recovery, overlap and presentation tests passed in run `48296593887` | No provider authentication/network/model discovery; cleanup remains visibly pending on secure-storage failure |
| Model discovery and picker | Implemented, CI pending | `OpenAICompatibleAdapter.listModels`, chat composer menu | Mocked-network tests written for `/models`, limits, redirects, errors, cancellation and stale results; NOT yet run in a passing hosted run (see `handover.md`) | No live call; no capability or context metadata (all unknown); no favourites or default model; model field remains free text |
| Streaming chat | Partial (CI-verified, simulator only) | `ChatSessionModel`, `ChatServices`, OpenAI-compatible adapter | Streaming, stop, retry, regenerate, stall timeout, persistence, session reattachment and per-conversation model choice covered by mocked-stream tests; run 48334090751 (261 tests) | No live provider call; model is a free-text identifier; no model discovery, usage display, system prompt or tool calls; stall limit is a fixed 120 s |
| Provider account details editing | Partial (CI-verified, simulator only) | Settings editor, coordinator `updateAccountDetails`, SwiftData update | Rename, same-origin change, refused host change while a credential exists, disk reopen and busy-gate tests passed in run `48309439475` | Editing is limited to name and base URL; no connection test, model discovery or favourite/default model selection |
| Agent execution loop | Planned | Durable run state machine | Stored run-state round-trips passed at `37d132f`, not execution tests | Run/event/tool/approval records exist; transition policy and orchestration absent |
| Parallel tool execution | Planned | Structured task groups, policy | None | Read-only independent tools only by default |
| Cancellation and recovery | Planned | Durable checkpoints | None | Needs app-termination tests |
| Context compaction | Planned | Context manager, summariser | None | Summary provenance needed |
| Sub-agents | Planned | Scoped run delegation | None | Parent permissions cap child permissions |
| Activity centre | Partial | Direct `AgentTask` query | Compiled in hosted CI; no execution UI tests | Read-only records; no engine, audit or verified execution-event pipeline |
| Attachment file storage | Partial | `AttachmentFileStore`, Application Support, CryptoKit | All 25 attachment tests passed at `b8ecad0` / run `48051336972`; deterministic policy and platform-aware metadata checks passed | Atomic writes request complete protection; path-based TOCTOU risk; no DB/file coordination or locked-device proof |
| Project file workspace | Planned | File coordination, scoped import and permissions | Attachment primitive tests only | No file browser/importer, project-root permission model or security-scoped imports |
| On-device Linux runtime | Blocked | Runtime, licence and App Store ADR | None | Not approved; no simulated terminal |
| Remote execution runner | Planned | Service protocol and trust model | None | Product hosting decision unresolved |
| Native terminal | Blocked | Approved execution runtime, PTY renderer | None | Must display real output only |
| Browser automation | Planned | WebKit, isolated data stores | None | Prompt injection and action evidence required |
| Skills | Planned | Manifest parser and capability review | None | Compatibility scope not yet specified |
| MCP | Planned | Transport, auth and tool discovery | None | Local server support depends on runtime |
| Global/project/conversation memory | Planned | Memory store, provenance, search | None | No automatic capture in foundation |
| Calendar and Reminders | Planned | EventKit, permissions | None | Writes require approval |
| Contacts | Planned | Contacts framework | None | Data minimisation required |
| HealthKit | Planned | Entitlements and dedicated review | None | High sensitivity; no implementation commitment yet |
| Photos and OCR | Planned | PhotoKit, Vision | None | Selected-item scope preferred |
| Voice input/output | Planned | Speech, AVFoundation | None | Audio/privacy lifecycle not designed |
| Notifications | Planned | UserNotifications | None | Content redaction policy needed |
| App Intents/Shortcuts | Planned | App Intents | None | Cannot promise long background runs |
| Granular permission engine | Planned | Policy store and evaluator | Approval-record persistence/cascades only; no policy tests | Stored approvals and static Restricted label do not evaluate or enforce grants |
| Audit log | Planned | Append-oriented event recorder | Event-record relationship tests only | `AgentEvent` schema exists; no recorder, automatic redaction or retention service |
| Encrypted export/import | Planned | CryptoKit, archive format | None | Format and recovery-key UX unresolved |
| CloudKit sync | Planned | CloudKit, conflict resolution | None | Local-only must remain available |
| Diagnostics export | Planned | Redacted event store | None | Must exclude secrets and private content |
| Unit test target | Implemented | XCTest, hosted iPhone simulator | Run `48296593887` at `1bf4b78`: 145 tests executed, 0 failed, 0 skipped (95 was the historical count at `b8ecad0` / run `48051336972`) | Simulator evidence is not physical-device lock/protection proof |
| Integration tests | Partial | In-memory/on-disk SwiftData, real Security, attachment filesystem | Migration, repository, Keychain, attachment and provider suites passed at `b8ecad0` / run `48051336972` | No provider URLProtocol tests or physical-device locked/protection test; DB/file/Keychain cleanup is not one transaction |
| UI tests | Planned | XCUITest | None | Add with first critical workflow |
| Open-source licence | Blocked | Product and legal decision | Not applicable | No `LICENSE` file intentionally |
| VEYRA trademark/App Store clearance | Blocked | Legal and marketplace searches | Not started | Working name only |
