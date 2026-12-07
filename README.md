# VEYRA

VEYRA is an independently engineered, premium native iPhone AI agent. It is intended to combine a clear consumer experience with provider-neutral AI infrastructure, auditable tool execution, project workspaces, controlled device integrations and user-managed memory.

> **Status:** The Phase 0 hosted Xcode build, three XCTest cases, unsigned Release build and IPA packaging passed on 7 December 2026. The private draft-release upload and workflow-run pruning are implemented but have **not** yet been exercised by a real manual dispatch on `main`. VEYRA is not yet a production agent and does not claim unfinished capabilities.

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
- GitHub Actions workflows for Xcode tests, unsigned IPA packaging and safe workflow-run pruning.

## Verified project configuration

The checked-in Xcode project defines:

- Project: `Veyra.xcodeproj`
- Application target and product: `Veyra` / `Veyra.app`
- Shared scheme: `Veyra`
- Test target: `VeyraTests`
- Configurations: `Debug` and `Release`
- Swift language version: Swift 6.0 with complete concurrency checking
- Deployment target: iOS 18.0, iPhone only
- Bundle identifier: `com.shplash.veyra`
- Marketing version: `0.1.0`
- Generated Info.plist
- Asset catalogue: `Veyra/Resources/Assets.xcassets`

The asset catalogue currently contains the accent colour but no release app icon. This does not justify generating unrelated placeholder branding during CI.

## Requirements

- Xcode 16 with the iOS 18 SDK for local development.
- No runtime third-party packages are required by the foundation.
- A Mac is optional for repository progress because GitHub Actions uses a hosted macOS 15 runner for primary build verification.

## Local build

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

Run unit tests with an installed simulator:

```sh
xcodebuild \
  -project Veyra.xcodeproj \
  -scheme Veyra \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  CODE_SIGNING_ALLOWED=NO \
  test
```

Change the simulator name to one installed locally.

## GitHub Actions

### Build IPA

Workflow file: `.github/workflows/build.yml`

The workflow is split into two jobs with different privileges.

| Job | Runner | Trigger | Permissions | Responsibility |
|---|---|---|---|---|
| `build` | `macos-15` | pull request and manual dispatch | `contents: read` | Inspect, test, build, package and verify the unsigned IPA, then upload it as a workflow artifact |
| `release` | `ubuntu-latest` | manual dispatch on `main` only | `contents: write` | Download the verified artifact and update the private draft release |

The split exists for a specific reason: the `build` job compiles and executes pull-request controlled source, so it must never hold a write-capable `GITHUB_TOKEN`. The `release` job holds the only write permission, runs only for `workflow_dispatch` on `refs/heads/main`, and deliberately does **not** check out or execute repository source. The IPA crosses the boundary as a workflow artifact.

The workflow runs automatically on pull requests to `main` when app, test, project or workflow files change. On those runs the `release` job is skipped entirely, so a pull request can never reach the privileged path. A manual dispatch on a feature branch will also skip the `release` job; it can verify the build artifact but cannot mutate the private draft release.

To run it manually after it is available on the default branch and publish to the draft release:

1. Open the repository's **Actions** tab.
2. Select **Build IPA**.
3. Select **Run workflow**.
4. Choose `main`.
5. Open the run to inspect Xcode and XCTest logs, the artifact and the release job.

The `build` job:

- Runs on `macos-15` and selects the newest installed Xcode 16 release.
- Checks out without persisting credentials.
- Inspects `Veyra.xcodeproj` and the shared `Veyra` scheme.
- Runs `VeyraTests` on an available iPhone simulator.
- Builds `Veyra.app` in Release for `iphoneos` without code signing.
- Sets `CFBundleVersion` from the GitHub Actions run number and verifies it.
- Packages `Payload/Veyra.app` into an unsigned IPA and verifies the archive contents.
- Uploads the IPA as a workflow artifact named `veyra-ipa-<run number>`.
- Uploads logs and the `.xcresult` bundle when a build fails.

The `release` job:

- Runs only for manual dispatch on `main`.
- Downloads the verified IPA artifact produced by the `build` job.
- Confirms the artifact exists locally and is not empty.
- Creates the draft release tagged `builds` only if no release with that tag exists.
- Refuses to modify the release if it is not a draft.
- Uploads the IPA with `--clobber`.
- Re-reads the release and fails unless the uploaded asset size matches the local file.
- Removes only superseded `Veyra-*.ipa` assets and explicitly preserves every unrelated attachment.
- Logs, but does not fail on, an individual obsolete-asset deletion failure, because the current upload is already verified.

The first hosted verification completed successfully on 7 December 2026:

- Run: [47807414778](https://github.com/shplash/Veyra/actions/runs/47807414778)
- Job: [Build, test and package](https://github.com/shplash/Veyra/actions/runs/47807414778/job/146588818631)
- Result: app compilation, all three XCTest cases, unsigned Release build, metadata validation, `Payload/Veyra.app` archive validation and workflow-artifact upload passed.

The unsigned IPA has the expected package structure but is not directly installable on a normal iPhone until it is signed appropriately. Draft-release behaviour has not yet been exercised by a real manual dispatch on `main` and must not be described as verified until it has.

### Prune workflow runs

Workflow file: `.github/workflows/prune-runs.yml`

**Scope:** every GitHub Actions workflow run in this repository, not just builds.

It retains the newest runs by creation time (two by default) and deletes only older runs whose status is `completed`. It never deletes an in-progress, queued, waiting or pending run, and it never deletes the prune run that is currently executing.

To run it:

1. Open the repository's **Actions** tab.
2. Select **Prune workflow runs**.
3. Select **Run workflow** on `main` after the workflow is merged.
4. Leave **Preview only** enabled for the first pass and review the log.
5. Re-run with **Preview only** disabled to perform the deletions.

Inputs:

| Input | Default | Meaning |
|---|---|---|
| `dry_run` | `true` | Lists what would be deleted without deleting anything |
| `keep` | `2` | Number of newest repository workflow runs to retain |

The log prints the scope banner, each retained run, each skipped run with its reason, each deletion or preview, and a final summary of totals, skips and failures. Individual API deletion failures are logged without stopping the cleanup pass.

## Repository layout

```text
.github/workflows/         Build/IPA and workflow-run maintenance automation
Veyra/                    Native iPhone application source and assets
VeyraTests/               Unit tests
Veyra.xcodeproj/          Xcode project and shared scheme
Docs/Architecture/        Architecture and feasibility assessments
Docs/Decisions/           Architecture decision records
Docs/Design/              Design-system guidance
Docs/Licensing/           Licensing strategy and dependency rules
Docs/Product/             Roadmap, phased plan and feature matrix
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
- [Phased engineering plan](Docs/Product/phased-engineering-plan.md)
- [Feature implementation matrix](Docs/Product/feature-matrix.md)
- [Security model](Docs/Security/security-model.md)
- [Handover](handover.md)

## Licensing

No open-source licence has been selected yet. The repository intentionally has no `LICENSE` file while the distribution model and execution-runtime strategy are unresolved. See [the licensing strategy](Docs/Licensing/licensing-strategy.md). OpenMinis is GPL-3.0; VEYRA is a clean, independent implementation and must not copy or link OpenMinis code without an explicit licensing decision and legal review.

## Product name

VEYRA is a working name. Complete trademark, domain and App Store availability checks before public launch.
