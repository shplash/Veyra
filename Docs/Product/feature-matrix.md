# VEYRA Feature Implementation Matrix

Status meanings:

- **Implemented:** real behaviour is connected and covered at the stated level.
- **Partial:** useful real behaviour exists, but the product requirement is incomplete.
- **Planned:** no production implementation.
- **Blocked:** requires an external product, legal or platform decision.
- **Unverified:** code exists but has not been built or tested in a suitable local environment.

| Feature | Status | Technical dependency | Test status | Known limitation |
|---|---|---|---|---|
| Native iPhone app shell | Partial, unverified | SwiftUI, iOS 18 | Not run in this environment | Needs local Xcode build verification |
| Home dashboard | Partial, unverified | SwiftUI, SwiftData queries | Not run | Shows only real local counts; no provider status yet |
| Five-area navigation | Partial, unverified | SwiftUI `TabView` | Not run | Information architecture needs user testing |
| Light/dark/system appearance | Partial, unverified | `AppStorage`, SwiftUI | Not run | No snapshot/contrast suite yet |
| Project records | Partial, unverified | SwiftData | Model unit tests authored, not run | Files, memory and environment absent |
| Conversation records | Partial, unverified | SwiftData | Model unit tests authored, not run | No messages or provider calls |
| Agent task records | Partial, unverified | SwiftData | Model unit tests authored, not run | No agent creates tasks yet |
| Local project creation/deletion | Partial, unverified | SwiftUI, SwiftData | Not run | No deletion confirmation or linked-resource policy yet |
| Local conversation creation/deletion | Partial, unverified | SwiftUI, SwiftData | Not run | No message composer |
| Provider abstraction | Planned | Provider-neutral contracts | None | Contracts should follow first vertical slice |
| Secure API-key storage | Planned | Keychain Security framework | None | Must precede real provider setup |
| Model discovery and picker | Planned | Provider APIs, catalogue provenance | None | Unknown capabilities must remain unknown |
| Streaming chat | Planned | URLSession/SSE | None | First adapter not selected in code |
| Agent execution loop | Planned | Durable run state machine | None | Must remain independent of UI/runtime |
| Parallel tool execution | Planned | Structured task groups, policy | None | Read-only independent tools only by default |
| Cancellation and recovery | Planned | Durable checkpoints | None | Needs app-termination tests |
| Context compaction | Planned | Context manager, summariser | None | Summary provenance needed |
| Sub-agents | Planned | Scoped run delegation | None | Parent permissions cap child permissions |
| Activity centre | Partial, unverified | AgentTask query | Not run | Read-only list; no real engine events |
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
| Unit test target | Partial, unverified | XCTest | Three model tests authored, not run | Requires Xcode environment |
| Integration tests | Planned | Ephemeral stores, URLProtocol | None | No provider or repository layer yet |
| UI tests | Planned | XCUITest | None | Add with first critical workflow |
| Open-source licence | Blocked | Product and legal decision | Not applicable | No `LICENSE` file intentionally |
| VEYRA trademark/App Store clearance | Blocked | Legal and marketplace searches | Not started | Working name only |
