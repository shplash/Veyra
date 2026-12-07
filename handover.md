# VEYRA Handover

## Handover summary

- **Repository:** `https://github.com/shplash/Veyra`
- **Default branch:** `main`
- **Visibility at creation:** private
- **Foundation date:** 7 December 2026
- **Current milestone:** Milestone 0, native foundation
- **Latest handover scope:** independent repository, native SwiftUI shell, SwiftData models, unit-test target, architecture/licensing/security research and roadmap

VEYRA is not a finished AI agent. It currently provides real local project and conversation record creation/deletion, local task display infrastructure and appearance switching. It does not send model requests, run tools, execute shell commands or automate a browser. The UI says so explicitly.

## Work completed

### Repository setup

- Created a separate `Veyra` repository under the connected `shplash` GitHub account.
- Created and used `main` as the default branch.
- Added a native iOS `.gitignore`, README, contribution rules and security policy.
- Deliberately omitted a `LICENSE` file pending a product-level licensing decision.
- Used focused commit messages for repository setup, application foundation, Xcode configuration and documentation.

### Native application foundation

- Swift 6 and SwiftUI application entry point.
- iPhone-only Xcode target with iOS 18 deployment target.
- Shared `Veyra` scheme and `VeyraTests` target.
- SwiftData container with:
  - `VeyraProject`
  - `Conversation`
  - `AgentTask`
- Main navigation:
  - Home
  - Chat
  - Projects
  - Activity
  - Settings
- Functional local creation/deletion flows for projects and conversation records.
- System, light and dark appearance selection.
- Native empty states and controls with minimum-size-aware primary actions.
- Privacy manifest declaring no current data collection or tracking. This must be updated when APIs or collection change.
- Three authored XCTest cases for basic model behaviour.

### Research and decisions

- Inspected the public OpenMinis root, iOS source organisation, provider and chat/agent directories, build guide, third-party licence inventory and iOS sandbox summary.
- Recorded clean independent implementation as ADR 0001.
- Documented architecture, design rules, security model, sandbox options, roadmap and feature status.
- Confirmed from OpenMinis' own documentation that its combined distribution is GPL-3.0 and its iOS sandbox uses a GPL iSH fork. No OpenMinis code or assets were imported.

## Important technical decisions

1. **Independent implementation:** VEYRA must not copy or adapt OpenMinis source, assets, prompts, branding or build scripts.
2. **No licence yet:** do not add MIT, Apache, GPL or a proprietary notice until ownership and distribution strategy are approved.
3. **No runtime coupling:** the agent core should support native tools and future local/remote execution through a protocol boundary.
4. **Project-first security:** projects own file, memory, provider and tool scopes.
5. **Native tools first:** Apple-framework tools should register directly; they should not require a Linux command bridge.
6. **Secrets in Keychain:** SwiftData stores credential references only.
7. **No hidden reasoning:** Activity will show concise execution events and evidence, not chain-of-thought.
8. **Truthful status:** no provider, terminal or browser output may be simulated.

## Verification status

The repository and commits have been pushed successfully through the connected GitHub account. File presence and commit history can be verified remotely.

A real Xcode build and XCTest run have **not** been executed in this environment because the GitHub connection can edit repository content but does not provide a macOS/Xcode build runner. The app and tests are therefore marked **unverified**, not build-confirmed. The first developer action must be local build verification.

## First local verification

On a Mac with an Xcode release supporting Swift 6:

```sh
git clone https://github.com/shplash/Veyra.git
cd Veyra
open Veyra.xcodeproj
```

Then:

1. Select the `Veyra` scheme.
2. Select an installed iPhone simulator running iOS 18 or newer.
3. Build with Product > Build.
4. Run the app and create one project and one conversation.
5. Delete both records and relaunch to confirm persistence behaviour.
6. Change appearance among System, Light and Dark.
7. Run the `VeyraTests` target.
8. Record compiler/Xcode version and results in this file.

Suggested command line:

```sh
xcodebuild \
  -project Veyra.xcodeproj \
  -scheme Veyra \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

For tests, replace the example simulator with one installed locally:

```sh
xcodebuild \
  -project Veyra.xcodeproj \
  -scheme Veyra \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  test
```

## Likely first-build checks

Because the project file was authored without running Xcode, inspect these first if the build fails:

- Swift 6 compatibility of SwiftData `#Predicate` capture in `ConversationDetailView`.
- Xcode's treatment of the generated Info.plist keys for the installed SDK.
- The hand-authored test host path in the test target.
- Availability of the chosen simulator runtime.
- Asset-catalog compilation without a final app icon. The foundation intentionally has no launch-ready icon.

Fix build issues in a focused `fix:` commit and update the feature matrix from “unverified” only after a successful run.

## Next recommended implementation slice

Build secure, cancellable streaming chat before adding more dashboards.

### Step 1: Persistence hardening

- Introduce a versioned SwiftData schema.
- Add repository protocols and an ephemeral test container.
- Define deletion rules for messages and linked attachment files.

### Step 2: Credential storage

- Implement a small Keychain actor.
- Use `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` by default.
- Add create/read/update/delete and migration tests.
- Never expose values through `description`, logs or diagnostics.

### Step 3: Provider-neutral contracts

Create VEYRA-owned types for:

- messages and multimodal content;
- model capabilities with unknown values represented explicitly;
- streamed text, tool-call, usage and completion events;
- provider errors and retryability;
- connection tests and model catalogues.

### Step 4: First provider

Implement one configurable OpenAI-compatible endpoint using URLSession and an SSE parser. Start with mocked fixtures. Verify:

- malformed data;
- partial UTF-8 boundaries;
- cancellation;
- 401/403 handling;
- 429 retry metadata;
- timeout;
- stream completion without a fabricated success.

### Step 5: Chat UI

Only then add the message composer, real streaming rows, stop control, retry and connection state. The existing conversation detail empty state must remain until this path works end to end.

## Decisions required from the owner

- Final repository/product licence and whether outside contributions are intended.
- Whether the product is proprietary, permissively open source, GPL or split client/service.
- Provider to implement first and whether custom OpenAI-compatible endpoints are required in the first beta.
- Minimum iOS version after market review.
- Bundle identifier and Apple Developer team.
- Whether a managed remote execution service is acceptable.
- Whether an embedded Linux runtime is essential enough to justify a formal legal and App Store feasibility track.
- Trademark and App Store availability result for VEYRA.

## Repository map

```text
Veyra/App/                         App entry and app-level navigation types
Veyra/DesignSystem/                Foundation visual tokens and appearance
Veyra/Features/                    Home, Chat, Projects, Activity, Settings
Veyra/Persistence/Models/          Current SwiftData models
Veyra/Resources/                   Asset catalogue and privacy manifest
VeyraTests/                        XCTest foundation tests
Docs/Architecture/                 System and feasibility research
Docs/Decisions/                    Accepted architecture decisions
Docs/Design/                       Native interface rules
Docs/Licensing/                    Licensing strategy
Docs/Product/                      Roadmap and implementation matrix
Docs/Security/                     Threat and permissions model
```

## Ongoing maintenance rules

- Keep `main` buildable.
- Push focused commits at meaningful checkpoints.
- Update `Docs/Product/feature-matrix.md` whenever capability status changes.
- Update this handover after each milestone or material architecture decision.
- Add an ADR before adding a runtime, major dependency, cloud sync or new entitlement.
- Never commit API keys, OAuth client secrets, signing certificates, provisioning profiles or private user fixtures.
- Do not mark a feature complete until real behaviour and tests support that claim.
