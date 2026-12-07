# VEYRA

VEYRA is an independently engineered, premium native iPhone AI agent. It is intended to combine a clear consumer experience with provider-neutral AI infrastructure, auditable tool execution, project workspaces, controlled device integrations and user-managed memory.

> **Status:** Foundation milestone. The repository contains the native SwiftUI application shell, SwiftData persistence models, architecture research and an implementation roadmap. It is not yet a production agent and does not claim unfinished capabilities.

## Principles

- Native Swift and SwiftUI, designed specifically for iPhone.
- Swift Concurrency and actor-isolated mutable services.
- Native Apple frameworks before third-party dependencies.
- Explicit approvals for sensitive or externally visible actions.
- Local-first storage with inspectable memory and provenance.
- Provider adapters that do not leak vendor types into the agent core.
- Independent implementation. No OpenMinis source has been copied.
- Honest feature status: UI presence alone never means a feature is complete.

## Current foundation

- Five-area iPhone navigation: Home, Chat, Projects, Activity and Settings.
- Light, dark and system appearance modes.
- SwiftData-backed project, conversation and agent-task records.
- Functional local project and conversation creation/deletion.
- Native empty states and accessibility-aware controls.
- Unit-test target for core persistence models.
- Architecture, licensing, sandbox feasibility, security and design documentation.

## Requirements

- macOS with an Xcode release supporting Swift 6.
- iOS 18 SDK or newer.
- No runtime third-party packages are required by the foundation.

## Build

1. Clone the repository.
2. Open `Veyra.xcodeproj`.
3. Select the `Veyra` scheme and an iPhone simulator.
4. Build and run.

Command-line build:

```sh
xcodebuild \
  -project Veyra.xcodeproj \
  -scheme Veyra \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Run unit tests with a simulator available on the development Mac:

```sh
xcodebuild \
  -project Veyra.xcodeproj \
  -scheme Veyra \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  test
```

Change the simulator name to one installed locally.

## Repository layout

```text
Veyra/                    Native iPhone application source and assets
VeyraTests/               Unit tests
Veyra.xcodeproj/          Xcode project
Docs/Architecture/        Architecture and feasibility assessments
Docs/Decisions/           Architecture decision records
Docs/Design/              Design-system guidance
Docs/Licensing/           Licensing strategy and dependency rules
Docs/Product/             Roadmap and feature implementation matrix
Docs/Security/            Threat model and permission design
handover.md               Current state, verification and continuation guide
```

## Product and engineering documentation

- [Architecture](Docs/Architecture/architecture.md)
- [OpenMinis assessment](Docs/Architecture/openminis-assessment.md)
- [iOS execution sandbox feasibility](Docs/Architecture/sandbox-feasibility.md)
- [Independent implementation decision](Docs/Decisions/0001-independent-implementation.md)
- [Licensing strategy](Docs/Licensing/licensing-strategy.md)
- [Product roadmap](Docs/Product/roadmap.md)
- [Feature implementation matrix](Docs/Product/feature-matrix.md)
- [Security model](Docs/Security/security-model.md)
- [Handover](handover.md)

## Licensing

No open-source licence has been selected yet. The repository intentionally has no `LICENSE` file while the distribution model and execution-runtime strategy are unresolved. See [the licensing strategy](Docs/Licensing/licensing-strategy.md). OpenMinis is GPL-3.0; VEYRA is a clean, independent implementation and must not copy or link OpenMinis code without an explicit licensing decision and legal review.

## Product name

VEYRA is a working name. Complete trademark, domain and App Store availability checks before public launch.
