# VEYRA Handover

## Phase 2 status — 9 December 2026 (branch `feat/phase-2-provider-streaming`)

- **Base:** `f9fa2a8`, the documentation head of PR #3 (not merged when this branch was cut). Phase 1 history is unchanged.
- **Stage A, adapter and SSE parser:** `686eb7d`, fixed by `81248d7` and `5964d29`. Hosted run [48306041773](https://github.com/shplash/Veyra/actions/runs/48306041773) at `5964d29`: 190 tests, 0 failed, 45 of them new. Both earlier failures were mistakes in the test mock, not the adapter.
- **Stage A review:** independent Nemotron 3 Ultra review plus my own check against the SSE specification. Its one claimed defect (a NUL-containing `id` should reset the last event ID) was wrong, because the specification says such a field is ignored; the code is correct and is now pinned by a test. Redirect refusal was reasoned about rather than tested, so a real-redirect test was added (`a740195`).
- **Stage B, details editing:** `211b322` adds `updateAccountDetails` through the existing coordinator, gate and SwiftData store. Hosted run [48309439475](https://github.com/shplash/Veyra/actions/runs/48309439475) at `211b322`: 207 tests, 0 failed. A host (origin) change is refused while a credential exists, so a stored key can never be redirected to a new host; remove the credential first.
- **Not implemented:** connection test, model discovery, favourite/default model, non-streaming requests, retry policy, chat integration (Stage C).
- **Not verified:** any live provider request, device behaviour, rendered UI, or real-Keychain reads by the adapter.
- **Known limits:** the adapter keeps a stream's key only in memory for one request; a `Content-Type` of JSON on a 2xx response is rejected; error bodies are never read or surfaced.
- **CI workflow experiment:** branch `ci/boot-simulator-before-tests` (`d3f4cfe`) is isolated and unmerged; measurements are not conclusive.

## Phase 2 Stage C and consolidation — 9 December 2026

- **CI:** hosted run [48334090751](https://github.com/shplash/Veyra/actions/runs/48334090751) at `05f31ab`: 261 tests executed, 0 failed, 19 new (`ChatLifecycleTests`); build 31 and later launched in LiveContainer.
- **Branch:** `feat/phase-2-provider-streaming`; the icon is included (`4a7d585`, same asset as PR #4).
- **Chat integration:** `ChatSessionModel` streams into persisted conversations. The user message is saved before the request; the assistant reply is saved once when the stream ends, is stopped, or fails with partial text. Stop, Retry and Regenerate are available. Regenerate keeps the old reply until a replacement is saved, so a failed regeneration never loses it.
- **Network hang:** a stall watchdog ends a stream that produces no events for 120 s (`ProviderErrorKind.timeout`, retryable), keeps partial text and cancels the underlying request. The adapter's URLSession `timeoutInterval` covers connection and idle time only; the watchdog is the application-level bound. Any event resets it, so a slow but live stream is not cut off.
- **Tab switching:** the earlier `onDisappear { stop() }` was removed. Sessions now live in `ChatServices`, so a stream continues and is saved when the user leaves the conversation, and returning reattaches to the same running session. Idle sessions of other conversations are released; streaming ones are kept. Deleting a conversation from the list stops and discards its session first.
- **Model choice:** account and model are remembered per conversation in the existing `ModelSelection` record (conversation scope). No schema change.
- **Startup:** `fatalError` replaced by a diagnostic screen. The store is opened at an explicit `Library/Application Support/default.store`. The screen offers a confirmed "Move local data aside" action that moves (never deletes) the store files. In LiveContainer on iOS 27.0.1 build 31 launched (user-confirmed). The root cause of the earlier failure was NOT isolated; the likeliest explanation is SwiftData's default store location under LiveContainer's redirected home, which is unproven.
- **Review:** an independent Nemotron 3 Ultra review made four claims. Producer-not-terminated and double-persist were contradicted by a passing test and by main-actor sequencing; the tab-switch claim was correct and is fixed; the network-hang claim is addressed by the watchdog.
- **Not verified:** any live provider request, streaming against a real endpoint, rendered chat UI, behaviour on a physical device other than the LiveContainer launch above, long-conversation performance, context-window limits (history is sent in full).
- **Known limits:** no model discovery (the model is a free-text identifier), no connection test, no conversation rename/search/pin/export, no system prompt, no token usage display, no tool calls (a tool-call-only response is reported as unsupported).

## Phase 2 completion batch — 9 December 2026 (commit `e6814c7`, CI NOT YET CONFIRMED)

- **Status of evidence:** hosted run 48336551979 at `e6814c7` was cancelled while queued (no runner started it) and re-run; at the time of writing it had not completed. Treat everything below as implemented but UNVERIFIED until a run passes. The previous commit `05f31ab` passed 261 tests (run 48334090751).
- **Model discovery:** `OpenAICompatibleAdapter.listModels()` calls `GET {base}/models` with the stored key. Body capped at 2 MB, at most 2,000 identifiers, each at most 200 characters with no control characters, duplicates removed, natural sort. Redirects are refused. Errors use the same safe messages as chat; response bodies are never surfaced.
- **Connection test:** `testConnection()` runs the model listing and returns `ConnectionTestResult`. It proves reachability and that the key is accepted by `/models`; it does not prove chat access for any model.
- **Chat UI:** a menu beside the model field refreshes the list, tests the connection and picks a model. The field stays free text, so providers without `/models` still work. A result that arrives after the user switched account is discarded.
- **Conversations:** search (case and diacritic insensitive) and rename (whitespace collapsed, 120 characters). Deleting from a filtered list deletes the visible row.
- **Tests added (not yet run in CI):** `ModelDiscoveryTests.swift` (adapter listing, limits, redirect, errors, cancellation; chat-model discovery and stale results; title and filter helpers).
- **Independent review:** a Nemotron 3 Ultra review of this batch timed out before reporting; there are no findings from it. No independent review of this batch exists.
- **Still not implemented:** favourites and default model, system prompt, usage display, context budgeting, non-streaming requests, retry policy, tool calls, conversation pinning or export.

## Phase 1 handover — credential lifecycle closure, 8 December 2026

- **Repository:** `https://github.com/shplash/Veyra` (private); default branch `main`.
- **Working branch:** `feat/phase-1-foundation`.
- **Pull request:** [#3](https://github.com/shplash/Veyra/pull/3), open and unmerged. PR #2 was merged on 7 December; Phase 0 is historical, not the current work branch.
- **Lifecycle source:** `1bf4b78` (tests and warning fix on top of `11fe825`), hosted run [48296593887](https://github.com/shplash/Veyra/actions/runs/48296593887): 145 tests executed, 0 failed, 0 skipped; Foundation-only typecheck, unsigned Release build passed; the unused-result warnings from `11fe825` no longer appear. Run [48157401848](https://github.com/shplash/Veyra/actions/runs/48157401848) at `11fe825` passed 143 tests (historical). Earlier run `48156771596` at `2651259` failed before tests (Optional initialiser inside a Predicate macro; missing explicit switch return) and was fixed in `11fe825`.
- **Historical tested source:** `b8ecad03cd4d0eebff122d52ae6679bdc753dc53` (95/0/0) and baseline `1a17410` (CI `48056827884`); they predate the lifecycle.
- **Milestone:** Phase 1 persistence, credential security and provider-neutral contracts. Phase 2 has not started.
- **Recovery:** fixed Swift 6 schema metadata isolation, rebuilt historical UUID-only project relationships during migration, hardened local storage and validated imported provider configuration/diagnostics.

VEYRA is not a finished AI agent. Local project/conversation views still use SwiftData directly. Settings now includes the scoped credential-management implementation described below; provider contracts remain foundations, not live provider/chat/execution features. There are no provider adapters, live model requests, streaming chat, agent loop, tools, permission evaluator or browser/MCP/runtime execution.

## Credential lifecycle task state

Implementation covers secure add, replace/restore, remove-credential and confirmed account deletion; only non-secret metadata/status enters account summaries. The app shares one coordinator, Keychain actor and presentation model. Submitted/cancelled secure input is cleared; errors never echo untrusted diagnostics.

Frozen V1/V2 migrate through additive V3 (nullable credential reference plus durable non-secret cleanup outbox). Persist intent before a new Keychain write; atomically commit account reference and old-secret cleanup. Failure before commit preserves the old credential. Recovery at startup, list load, before/after operations and explicit retry handles missing items idempotently, retains locked/unavailable jobs and checks live references. A coordinator gate prevents overlapping mutations/recovery across suspension points. Failed submission cleanup is visible independently of the operation error.

Hosted CI at `1bf4b78` (run `48296593887`: 145 tests, 0 failed, 0 skipped) executed these tests and passed. Tests cover outbox/write/save/deletion failure ordering, actual disk reopen, shared-reference protection, replacement after removal, operation overlap, presentation redaction and failed-submission retry. No rendered UI or physical-device security proof is claimed.

Independent review (9 December): a Nemotron 3 Ultra adversarial review and a Nemotron test-gap analysis were validated against source. Confirmed gaps: multi-item cleanup with one failing delete, and a live reference with pending cleanup after reopen; both now have tests (`1bf4b78`). The vacuous redaction assertion was replaced with a real failure path. Reviewer claims about a leaked operation gate, an ungated drain after a mutation, startup recovery latching, and synchronous secret deletion were checked against the code and did not hold (details under Review outcome in the vault Progress note). Residual and deferred items are unchanged. No physical-device or locked-device proof.

Audit A is addressed for provider credentials only; B attachment TOCTOU is deferred; C stale attachment snapshots is contained (all eight callers are tests, production pruning disabled); D legacy UUID/relationship ownership and E release clobber/broad cleanup are deferred; F independent Keychain owners remain unsupported, contained by one app owner. Original deferred scenarios remain possible; no new attachment/release/ownership exposure is introduced. Exact residuals and prerequisite milestones are in `Docs/Security/security-model.md` under Outstanding closure-audit findings. Attachment-byte deletion is not coordinated.

Next: independent review of Phase 1, fix findings, rerun hosted CI; leave PR #3 unmerged. No paid/provider call, new dependency, README/workflow edit, release/prune or Phase 2 work is authorised.

The foundation evidence below is historical; earlier API-only/UI-absent statements describe the pre-lifecycle baseline. Build 16 IPA `Veyra-0.1.0-16.ipa` SHA-256 `6beb347626eba1842137040425ffdc185713916d80747fd849bdca53fee73b04` (unsigned, arm64, bundle `com.shplash.veyra`); artifact digest matched. Successful run still logs unused-result warnings in ProviderAccountsModel and the known CoreData checksum diagnostic.

## Historical Phase 0 implementation

Phase 0 established hosted native build/test and privilege-separated CI/IPA packaging. The source and test changes described below were added later on the Phase 1 branch; the Phase 0 statement that application Swift code was unchanged no longer describes current work.

### Repository inspection results

The checked-in source and successful hosted build establish the following configuration:

- **Project:** `Veyra.xcodeproj`
- **Application target:** `Veyra`
- **Application product:** `Veyra.app`
- **Shared scheme:** `Veyra` at `Veyra.xcodeproj/xcshareddata/xcschemes/Veyra.xcscheme`
- **Test target:** `VeyraTests`
- **Build configurations:** `Debug` and `Release` for the project, app and test target
- **Deployment target:** iOS 18.0
- **Device family:** iPhone only
- **Swift version:** Swift 6.0
- **Concurrency checking:** complete
- **Bundle identifier:** `com.shplash.veyra`
- **Marketing version:** `0.1.0`
- **Initial build number:** `1`; CI overrides this with the GitHub Actions run number
- **Info.plist:** generated by Xcode build settings
- **Asset catalogue:** `Veyra/Resources/Assets.xcassets`
- **Privacy manifest:** `Veyra/Resources/PrivacyInfo.xcprivacy`
- **Dependencies:** no runtime third-party package or project generator

The asset catalogue contains `AccentColor.colorset` only. There is no `AppIcon.appiconset` or approved release icon source. Phase 0 therefore does not manufacture a placeholder icon or copy iPaid branding.

The original three model tests remain. Phase 1 adds repository CRUD/ordering/rollback and relationship/deletion graphs, durable historical migration, real Security-framework credential operations, attachment integrity/containment and provider-contract import/diagnostic tests. Authored tests are not execution evidence; see the run-specific verification below.

## Phase 1 implementation and safety boundaries

- `VeyraSchemaV1` preserves the released three-record schema. `VeyraSchemaV2` has eleven records and explicit cascade/nullify rules. The custom migration reconstructs project relationships from historical UUID fields without deleting dangling or standalone records. Computed schema metadata satisfies Swift 6 without unsafe concurrency annotations.
- `SwiftDataRepository` is main-actor isolated and exposes value records through domain protocols. It has explicit saves, disabled autosave, rollback on failed save, fixed persistence errors and validated UUID credential references. It is not an agent state-machine implementation.
- `KeychainCredentialStore` is an actor over real Security calls. It uses non-synchronising, data-protection Keychain items with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`; updates restore that policy. SwiftData stores only opaque references. Credential replacement/deletion APIs exist; no account-management UI or automatic cross-store deletion transaction is implemented.
- `AttachmentFileStore` is an actor with UUID filenames under Application Support, atomic complete-protection writes, SHA-256 metadata, conservative orphan cleanup and fixed errors. It rejects unsafe roots, symbolic links, hard links and nonregular files. Path-based validation/I/O still has a concurrent-swap TOCTOU boundary; this is not descriptor-anchored containment. Database deletion and file/Keychain cleanup must be coordinated by a future caller.
- Provider contracts import Foundation only. Configuration/timeout decoding validates invariants, base URLs require HTTPS without user-info/query/fragment components, diagnostics use fixed typed messages, and catalogue uncertainty remains explicit. Declaring a model/provider/modality is not evidence of live support.
- Historical tests seed independently preserved pre-Phase-1 unversioned models and a frozen versioned V1 store on disk, reopen through V2, verify IDs/values/timestamps/legacy statuses/links, mutate, reopen and test deletion cascades. These are generated historical-schema fixtures, not a database exported from a physical released installation.
- Disk-backed test fixtures use unique simulator temporary directories. They are left for testhost/OS cleanup rather than unlinking SQLite files while SwiftData may retain open handles. Production stores are not reset or removed.

### Build workflow

`.github/workflows/build.yml` is adapted to VEYRA's actual project rather than copying iPaid's XcodeGen and icon-generation steps. It is split into two jobs with deliberately different privileges.

**Workflow-level permissions:** `contents: read`.

**Job `build`** (`macos-15`, pull request and manual dispatch, `contents: read`):

- Checks out with `persist-credentials: false`.
- Selects the newest installed Xcode 16 release and prints its version.
- Selects an available iPhone simulator from the runner rather than hardcoding a device name.
- Independently typechecks the Foundation-only provider contracts with Swift 6 and complete concurrency checking.
- Runs `VeyraTests` serially on an ad-hoc-signed simulator host, retaining `.xcresult` and text logs. Ad-hoc simulator signing is separate from the unsigned device build.
- Reads actual `.xcresult` metrics and requires a nonempty suite with zero failures and zero skipped tests.
- Builds `Veyra.app` for `iphoneos` in Release mode with signing disabled.
- Sets `CURRENT_PROJECT_VERSION` to `github.run_number` and fails if the built bundle disagrees.
- Packages `Payload/Veyra.app` with `ditto` and verifies the archive contents.
- Uploads the IPA as the workflow artifact `veyra-ipa-<run number>`.
- Uploads logs, timings, test-count JSON and the `.xcresult` bundle on success or failure.

**Job `release`** (`ubuntu-latest`, `workflow_dispatch` on `refs/heads/main` only, `contents: write`):

- Downloads the IPA artifact produced by `build`.
- Does **not** check out or execute repository source.
- Confirms the artifact exists and is non-empty.
- Creates the `builds` draft release only when no release with that tag exists.
- Reads `isDraft` and refuses to modify a published release.
- Uploads the IPA with `--clobber`.
- Re-reads the release and fails unless the remote asset size matches the local file.
- Deletes only superseded `Veyra-*.ipa` assets and preserves every unrelated attachment.
- Logs individual deletion failures without discarding the verified upload.

#### Why the jobs are split

The `build` job compiles and executes pull-request controlled source. Giving that job a write-capable `GITHUB_TOKEN` would let a contributed change mutate releases or repository contents. The privileged work is therefore isolated in a job that only runs for `workflow_dispatch` on `main`, holds `contents: write`, and never runs repository code. The IPA crosses the trust boundary as an inert workflow artifact.

Pull-request events cannot reach the privileged path: the job-level `if: github.event_name == 'workflow_dispatch' && github.ref == 'refs/heads/main'` condition skips the entire `release` job on pull-request runs and on manually selected feature branches, while automatic build, test and packaging verification is preserved.

### Prune workflow

`.github/workflows/prune-runs.yml` keeps the documented intention: retain the newest repository workflow runs and delete only older completed runs. The scope is deliberately repository-wide, which is now stated in the workflow name comment, the log banner and the README.

Safeguards:

- Manual trigger only.
- `actions: write` and `contents: read`.
- Concurrency group `prune-runs` with `cancel-in-progress: false`.
- `dry_run` input defaulting to `true`, so the first pass previews instead of deleting.
- `keep` input defaulting to `2`, validated as a positive whole number.
- Runs sorted by creation time on the correct field separator.
- The run currently executing the prune workflow is skipped explicitly by run id.
- Any run whose status is not `completed` is skipped with a logged reason.
- Individual deletion failures are logged and counted without aborting the pass.
- A closing summary reports totals, previews, deletions, skips and failures.

## Important technical decisions

1. **Independent implementation:** VEYRA must not copy or adapt OpenMinis source, assets, prompts, branding or build scripts.
2. **No licence yet:** do not add MIT, Apache, GPL or a proprietary notice until ownership and distribution strategy are approved.
3. **No runtime coupling:** the agent core should support native tools and future local/remote execution through a protocol boundary.
4. **Project-first security:** projects own file, memory, provider and tool scopes.
5. **Native tools first:** Apple-framework tools should register directly; they should not require a Linux command bridge.
6. **Secrets in Keychain:** SwiftData stores credential references only.
7. **No hidden reasoning:** Activity will show concise execution events and evidence, not chain-of-thought.
8. **Truthful status:** no provider, terminal or browser output may be simulated.
9. **Least-privilege CI:** untrusted-code jobs hold read-only tokens; privileged jobs never execute repository source.

## Verification status

### Phase 1 hosted evidence

| Run / source | Observed result |
|---|---|
| [47847327391](https://github.com/shplash/Veyra/actions/runs/47847327391), `f8f0152` | Failed Swift 6 non-Sendable static schema metadata; no tests executed. |
| [48014020856](https://github.com/shplash/Veyra/actions/runs/48014020856), `62966a8` | Schema fix compiled; XCTest lifecycle isolation failed; no tests executed. |
| [48017197650](https://github.com/shplash/Veyra/actions/runs/48017197650), `1bf9a25` | Swift compiler crashed lowering a schema key-path expression; no tests executed. Replaced with an equivalent closure, not a removed test. |
| [48019206298](https://github.com/shplash/Veyra/actions/runs/48019206298), `37d132f` | 89 tests executed: 88 passed, one attachment test failed with two metadata assertions. Simulator returned no Data Protection metadata. No Release build or IPA. |
| [48049660621](https://github.com/shplash/Veyra/actions/runs/48049660621), `9e46191` | 93 tests executed: 92 passed, one new read-only-save rollback test failed. Protection-policy/platform tests passed; no SQLite fixture unlink warnings found in the downloaded log. No Release/IPA. |
| [48051336972](https://github.com/shplash/Veyra/actions/runs/48051336972), `b8ecad0`, build 12 | **Succeeded:** 95 tests executed, zero failures, zero skipped; independent Foundation-only typecheck, unsigned Release build, metadata/IPA validation and artifact upload passed. Privileged release job correctly skipped for the PR. |

The `37d132f` run genuinely executed and passed both historical migration tests, repository tests, real Keychain CRUD/policy tests, provider tests and original model tests. Two Keychain status-mapping tests are deterministic unit tests, not real device lock or entitlement-denial experiments.

Complete-protection write/root policy remains required. Tests independently check requested policy and allow absent simulator metadata while device tests demand complete protection. No tests are skipped. Physical-device Data Protection while locked remains unverified. Unique disk-backed fixtures are retained for testhost/OS cleanup; no SQLite unlink warnings were found in the `9e46191` log. An Apple editable-model checksum diagnostic remains; passing migration fixtures must not be represented as validation of arbitrary stores.

Independent read-only review at `9e46191` found no P0/P1 blocker and two P2 defects: truncated complete project enumeration and post-save rejection of malformed provider metadata. Both have targeted fixes/regressions in `b8ecad0`. The failed-save test at `9e46191` demonstrated that `ModelContext.rollback()` alone left an inserted record visible; `b8ecad0` replaces the repository context and checks same-repository, fresh-context and reopened-store reads. All three recovery reads passed in run `48051336972`, together with the 501-project enumeration and rejected malformed-account mutation regressions. The independent review was source-level; this CI supplies the runtime evidence.

### Passing suite and IPA

Run `48051336972` executed 25 attachment, 2 historical migration, 17 real Keychain, 2 separate Keychain status-mapping, 27 repository, 19 provider-contract and 3 original model tests: **95 passed, 0 failed, 0 skipped**. The `.xcresult` metrics gate confirmed these counts, not just log presence. Xcode 16.4 / Swift 6 strict-concurrency builds passed. No SQLite fixture-unlink warning was found; the editable-model checksum diagnostic and deliberately induced read-only-save framework error remain disclosed.

The downloaded workflow artifact `veyra-ipa-12` contains `Veyra-0.1.0-12.ipa`, with `Payload/Veyra.app`, bundle `com.shplash.veyra`, version `0.1.0`, build `12`, and a Mach-O arm64 device executable. ZIP integrity and metadata were independently read back. IPA SHA-256: `1eb442e4049d810fa39dba907821756bf54d73294247c363f262186a2c8bab09`. This is an unsigned build artifact, not a signed/installed app or a new draft-release upload.

### Secret review

The completed bounded `rg` fallback scan at `b8ecad0` covered 32 reachable commits, 95 unique historical blobs and 45 tracked/untracked non-ignored files, with eight detection categories. Nine historical and seven working-tree candidate matches were adjudicated as synthetic rejection fixtures, workflow banner separators or the known SHA-256 digest fixture; no production credential was identified. This is not proof against every possible secret format or an audit of ignored/unreachable/external data. The working-tree scope included the integrated documentation; no gitleaks binary was present.

### Phase 0 historical evidence

Run [47825554865](https://github.com/shplash/Veyra/actions/runs/47825554865), manual dispatch on `main` at `b0682ad5be6d2bbe374902c01356b0a439448857`, succeeded under Xcode 16.4 on 7 December 2026. Complete executed logs prove tests, unsigned Release build, first draft creation, upload and remote size verification. REST confirmed draft release `472312214` and asset `845605441`.

The release asset and workflow artifact member `Veyra-0.1.0-5.ipa` were downloaded independently and byte-identical: **176,488 bytes**, SHA-256 `5853a563dcfb6bae62593599d66cd9a8be4f650b5f3ef4076fbd27233bfeedab`. Metadata records `com.shplash.veyra`, version `0.1.0`, build `5`, Xcode 16.4 / iOS SDK 18.5. The enclosing Actions artifact ZIP is a different file and size.

### Not verified or deliberately not performed

- **Draft-release cleanup:** first creation had only the new IPA. No superseded IPA deletion or unrelated-asset preservation actually ran. Echo text embedded in scripts is not execution evidence.
- **Pruning:** workflow-specific REST history showed no extant prune run. No dry-run/deletion observation; this does not prove a historical deleted run never existed. No destructive pruning was triggered for this recovery.
- **Device installation/signing:** IPA is unsigned and requires external signing. No physical-device execution, device-lock Keychain exercise or hardware Data Protection proof.
- **App icon:** no approved release icon source; none was invented.
- **UI integration:** repository/credential/attachment APIs do not establish a user-visible provider configuration or coordinated deletion flow.

## First local verification

A Mac is not required for repository progress, but local verification is still useful:

```sh
git clone https://github.com/shplash/Veyra.git
cd Veyra
open Veyra.xcodeproj
```

Then build the `Veyra` scheme, or run:

```sh
xcodebuild \
  -project Veyra.xcodeproj \
  -scheme Veyra \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

## Remaining verification and continuation

1. Review the passing Phase 1 evidence above and the documentation-only integration after `b8ecad0`. A future source change requires new executed-test/build evidence; a skipped suite or successful compile alone is not acceptance.
2. Review PR #3 without merging it. Keep any fixes and evidence on `feat/phase-1-foundation`; do not modify `main` directly or force-push.
3. Phase 0 cleanup/prune observations remain separate manual gaps. Exercise them only with explicit current approval and disposable test data; do not delete workflow history to tidy this handover.
4. Device installation, protected-file/locked-Keychain checks and any provider-management UI require separate scoped work.
5. Continue the unchanged sequence in `Docs/Product/phased-engineering-plan.md` only after review/acceptance and authorisation. Phase 2 is not authorised by this recovery.

## Boundaries respected by this handover

- Scoped application foundations, tests, CI verification and documentation were changed on the existing Phase 1 branch.
- PR #3 remains open; no merge, direct `main` change, release publication or destructive prune was performed.
- No Phase 2 provider adapter, network request, streamed chat, execution runtime, tool/permission evaluator, MCP or browser runtime was added.
- No real model requests, paid API calls, embedded secrets, new dependencies or unsafe concurrency-checking bypasses were introduced.
- Local iOS compilation is unavailable in this Alpine environment; hosted Xcode evidence is the compilation/execution authority.
