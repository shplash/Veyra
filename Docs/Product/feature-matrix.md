# VEYRA Feature Implementation Matrix

Status meanings:

- **Implemented:** real behaviour is connected and covered at the stated level.
- **Partial:** useful real behaviour exists, but the product requirement is incomplete.
- **Planned:** no production implementation.
- **Blocked:** requires an external product, legal or platform decision.
- **Unverified:** code exists but has not yet passed the required build or test environment.

| Feature | Status | Technical dependency | Test status | Known limitation |
|---|---|---|---|---|
| Native iPhone app shell | Partial, unverified | SwiftUI, iOS 18 | CI run pending | Needs successful Xcode build verification |
| Home dashboard | Partial, unverified | SwiftUI, SwiftData queries | CI compile pending | Shows only real local counts; no provider status yet |
| Five-area navigation | Partial, unverified | SwiftUI `TabView` | CI compile pending | Information architecture needs user testing |
| Light/dark/system appearance | Partial, unverified | `AppStorage`, SwiftUI | CI compile pending | No snapshot/contrast suite yet |
| Project records | Partial, unverified | SwiftData | Three model tests included; CI run pending | Files, memory and environment absent |
| Conversation records | Partial, unverified | SwiftData | Three model tests included; CI run pending | No messages or provider calls |
| Agent task records | Partial, unverified | SwiftData | Three model tests included; CI run pending | No agent creates tasks yet |
| Local project creation/deletion | Partial, unverified | SwiftUI, SwiftData | CI compile pending | No deletion confirmation or linked-resource policy yet |
| Local conversation creation/deletion | Partial, unverified | SwiftUI, SwiftData | CI compile pending | No message composer |
| GitHub Actions build/test workflow | Partial, unverified | GitHub Actions macOS 15, Xcode 16 | Workflow authored; first PR run pending | Status remains unverified until a real hosted run succeeds |
| Unsigned IPA packaging | Partial, unverified | Release device build, `ditto`, draft GitHub release | Archive verification scripted; run pending | Unsigned IPA requires signing before normal-device installation |
| Workflow-run pruning | Partial, unverified | GitHub Actions API, repository token | Safeguards implemented; manual run pending | Destructive behaviour must be observed on disposable completed runs |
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
| Activity centre | Partial, unverified | AgentTask query | CI compile pending | Read-only list; no real engine events |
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
| Unit test target | Partial, unverified | XCTest, hosted iPhone simulator | Three model tests authored; CI run pending | Requires successful Xcode 16 hosted run |
| Integration tests | Planned | Ephemeral stores, URLProtocol | None | No provider or repository layer yet |
| UI tests | Planned | XCUITest | None | Add with first critical workflow |
| Open-source licence | Blocked | Product and legal decision | Not applicable | No `LICENSE` file intentionally |
| VEYRA trademark/App Store clearance | Blocked | Legal and marketplace searches | Not started | Working name only |
