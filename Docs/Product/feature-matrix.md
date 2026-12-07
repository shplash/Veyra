# VEYRA Feature Implementation Matrix

Status meanings:

- **Implemented:** real behaviour is connected and covered at the stated level.
- **Partial:** useful real behaviour exists, but the product requirement is incomplete.
- **Planned:** no production implementation.
- **Blocked:** requires an external product, legal or platform decision.
- **Unverified:** code exists but has not yet passed the required build or test environment.

| Feature | Status | Technical dependency | Test status | Known limitation |
|---|---|---|---|---|
| Native iPhone app shell | Partial | SwiftUI, iOS 18 | Compiled and linked in hosted CI run 47807414778 | Foundation only; no provider or agent engine |
| Home dashboard | Partial | SwiftUI, SwiftData queries | Compiled in hosted CI | Shows only real local counts; no provider status yet |
| Five-area navigation | Partial | SwiftUI `TabView` | Compiled in hosted CI | Information architecture needs user testing |
| Light/dark/system appearance | Partial | `AppStorage`, SwiftUI | Compiled in hosted CI | No snapshot/contrast suite yet |
| Project records | Partial | SwiftData | Project timestamp XCTest passed in hosted CI | Files, memory and environment absent |
| Conversation records | Partial | SwiftData | Conversation rename/timestamp XCTest passed in hosted CI | No messages or provider calls |
| Agent task records | Partial | SwiftData | Task-status round-trip XCTest passed in hosted CI | No agent creates tasks yet |
| Local project creation/deletion | Partial | SwiftUI, SwiftData | Compiled in hosted CI; no UI test | No deletion confirmation or linked-resource policy yet |
| Local conversation creation/deletion | Partial | SwiftUI, SwiftData | Compiled in hosted CI; no UI test | No message composer |
| GitHub Actions build/test workflow | Implemented | GitHub Actions macOS 15, Xcode 16 | Run 47807414778 passed on 7 December 2026 | Privilege split revalidated by the latest pull-request run; release path is separate |
| CI privilege separation | Implemented | GitHub Actions job-level permissions | Verified by workflow definition and pull-request run behaviour | `build` holds `contents: read` only; `release` is `workflow_dispatch` on `main` only and does not check out source |
| Unsigned IPA packaging | Partial | Release device build, `ditto`, workflow artifact | Release build, metadata and `Payload/Veyra.app` archive checks passed in run 47807414778 | IPA requires signing before normal-device installation |
| Private draft-release publication | Partial, unverified | Workflow artifact transfer, `gh release`, draft check | Implemented with draft verification, upload size verification and IPA-only cleanup; no manual dispatch on `main` has exercised it yet | Must not be described as verified until a real `workflow_dispatch` run on `main` completes it |
| Draft-release asset cleanup safety | Partial, unverified | `gh release delete-asset`, name filtering | Logic restricted to `Veyra-*.ipa`; unrelated assets are explicitly preserved | Needs one manual dispatch on `main` with a deliberately unrelated test asset attached |
| Workflow-run pruning | Partial, unverified | GitHub Actions API, repository token | Safeguards, dry-run preview, retention input and current-run protection implemented; manual run pending | Destructive behaviour must be observed on disposable completed runs, dry run first |
| App icon | Planned | Approved VEYRA brand asset | None | Asset catalogue currently has no `AppIcon.appiconset` |
| Provider abstraction | Planned | Provider-neutral contracts | None | Contracts should follow first vertical slice |
| Secure API-key storage | Planned | Keychain Security framework | None | Must precede real provider setup |
| Model discovery and picker | Planned | Provider APIs, catalogue provenance | None | Unknown capabilities must remain unknown |
| Streaming chat | Planned | URLSession/SSE | None | First adapter not selected in code |
| Agent execution loop | Planned | Durable run state machine | None | Must remain independent of UI/runtime |
| Parallel tool execution | Planned | Structured task groups, policy | None | Read-only independent tools only by default |
| Cancellation and recovery | Planned | Durable checkpoints | None | Needs app-termination tests |
| Context compaction | Planned | Context manager, summariser | None | Summary provenance needed |
| Sub-agents | Planned | Scoped run delegation | None | Parent permissions cap child permissions |
| Activity centre | Partial | AgentTask query | Compiled in hosted CI | Read-only list; no real engine events |
| Project file workspace | Planned | Application Support, file coordination | None | Security-scoped imports needed |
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
| Granular permission engine | Planned | Policy store and evaluator | None | Architecture only |
| Audit log | Planned | Append-oriented event records | None | Redaction and retention required |
| Encrypted export/import | Planned | CryptoKit, archive format | None | Format and recovery-key UX unresolved |
| CloudKit sync | Planned | CloudKit, conflict resolution | None | Local-only must remain available |
| Diagnostics export | Planned | Redacted event store | None | Must exclude secrets and private content |
| Unit test target | Implemented | XCTest, hosted iPhone simulator | All three current tests passed in run 47807414778 | Coverage is limited to foundation model behaviour |
| Integration tests | Planned | Ephemeral stores, URLProtocol | None | No provider or repository layer yet |
| UI tests | Planned | XCUITest | None | Add with first critical workflow |
| Open-source licence | Blocked | Product and legal decision | Not applicable | No `LICENSE` file intentionally |
| VEYRA trademark/App Store clearance | Blocked | Legal and marketplace searches | Not started | Working name only |
