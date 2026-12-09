# VEYRA Security and Permission Model

## Security objective

VEYRA handles high-value inputs: model credentials, personal conversations, project files, browser sessions and device data. The safe default is local-only, no provider account, no tools and no external side effects. Capability is added through narrow, inspectable grants.

## Current implementation boundary

Phase 1 implements versioned SwiftData records and repositories, a Security-backed Keychain actor, a UUID-addressed attachment-file actor, a durable credential-cleanup journal and validated provider-neutral value contracts. Settings now provides a minimal provider-account credential lifecycle through a coordinator; provider transport, adapter, model call, tool execution, browser automation, MCP client, skill execution and permission evaluator remain absent. The Restricted and External actions Settings labels are static, not an active policy engine.

Run `48019206298` at `37d132f4911d7699d03d70b6779d1ab3c7de9b4d` executed 89 tests: 88 passed, with two simulator file-protection metadata assertion failures in one attachment test. Real Keychain CRUD and accessibility-attribute tests passed on the ad-hoc-signed simulator. Status mapping is separately tested; it is not evidence of locked-device or missing-entitlement behaviour being induced on hardware. No physical-device locked-state, data-protection or backup-exclusion proof is recorded.

Recovery source `b8ecad03cd4d0eebff122d52ae6679bdc753dc53` retains that deterministic protection-policy distinction, removes a silent project enumeration cap, validates existing provider metadata before credential-reference replacement and recreates the repository context after a failed save. Run `48051336972` passed at that exact revision: 95 executed tests, zero failures, zero skipped, an independent Foundation-only contracts typecheck and unsigned Release/IPA gates. This includes the failed-save recovery and malformed-account replacement regressions. Run `48049660621` had failed one rollback regression after 93 tests; it remains recorded as a failure. Passing simulator evidence is not physical-device security proof or a provider-management UI.

The threat model and permission designs below remain requirements for future integrations, not claims that those controls are already operating.

## Primary threat actors and inputs

- malicious or compromised websites;
- prompt injection inside documents, tool results, emails and web pages;
- malicious skills, scripts, packages and MCP servers;
- compromised provider endpoints or custom proxies;
- accidental overreach by a correctly operating agent;
- another person with device or backup access;
- sensitive data leaking through logs, exports, notifications or crash reports;
- dependency compromise.

Model output is untrusted. A tool request is a proposal, not authority.

## Trust boundaries

1. SwiftUI presentation and explicit user action.
2. Agent engine and context assembly.
3. Permission evaluator and approval records.
4. Tool adapters and Apple framework integrations.
5. External providers, websites, MCP servers and execution environments.
6. Local durable storage, Keychain, exports and sync destinations.

Data crossing a boundary is validated, minimised and labelled with provenance.

## Permission decision

Every tool invocation is evaluated using:

```text
subject + action + resource + project + sensitivity + external effect + grant lifetime
```

The evaluator returns:

- **allow:** a matching narrow grant exists;
- **deny:** policy prohibits the action;
- **ask:** a user decision is required, with an exact description of data and effect.

An approval contains the canonical tool identifier, validated arguments hash, affected resource, expiry and requester. If arguments materially change, approval is invalid.

## Action risk tiers

| Tier | Examples | Default |
|---|---|---|
| 0: local read | Read an explicitly selected project file | Allow in project scope |
| 1: local write | Create a draft file in a project | Ask once or narrow standing grant |
| 2: external read | Fetch a public webpage or read calendar events | Ask by integration/origin |
| 3: external write | Create calendar event, submit form, upload file | Just-in-time approval |
| 4: destructive/financial | Delete remote data, purchase, send message, health write | Always confirm immediately |
| 5: forbidden | Reveal secret, bypass permission, expand own grant | Deny |

## Credentials

### Implemented storage boundary

- `KeychainCredentialStore` is an actor using `SecItemAdd`, `SecItemCopyMatching`, `SecItemUpdate` and `SecItemDelete`, not an in-memory substitute.
- Items are generic passwords scoped by service and opaque account reference; queries request the data-protection Keychain and disable synchronisation. Create and update request `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`; update restores that policy even for an existing less-restrictive item.
- APIs provide strict create/read/update/delete, replace-as-update-or-create, and idempotent `deleteIfPresent`. Other failures are not swallowed.
- Generated references are UUIDs. Provider-account repository create/replace operations require UUID-form references. SwiftData account records hold the reference and non-secret metadata, not credential values.
- Keychain errors use fixed text and, for unexpected statuses, a numeric OSStatus. They do not echo secret bytes, query dictionaries, references or underlying framework diagnostic strings.

Simulator tests exercised real CRUD, duplicate/missing-item behaviour, replacement, service isolation and stored accessibility attributes. Pure status-mapping tests cover unavailable, interaction-not-allowed and missing-entitlement mappings without reproducing those operating-system conditions. Neither kind proves physical-device locked access, hardware protection or backup behaviour.

### Credential lifecycle coordination

`ProviderCredentialCoordinator` is the single user-facing owner for provider-account credential mutations. It uses a durable `CredentialCleanup` outbox in SwiftData and the existing Keychain actor. The ordering is:

1. Persist a cleanup record for the newly generated reference.
2. Write the new secret to Keychain.
3. Persist the new account reference and, for replacement/removal/deletion, the old-reference cleanup record in one metadata save.
4. Retry cleanup of no-longer-referenced items. A missing Keychain item is treated as already deleted; locked, unavailable and other failures retain the outbox record.

This ordering preserves the old working credential if the new write or metadata save fails. An app termination before the account commit leaves a journaled new-secret orphan; termination after commit leaves journaled old-secret cleanup. Recovery runs at app startup, account-list load, before/after mutations and explicit retry. Only one mutation/recovery can run across suspension points on the shared coordinator. Removing a credential leaves the account row with a nil reference and permits a later replacement; deleting an account removes its metadata and journals its old credential. The UI never displays references or stored secrets, clears submitted/cancelled input, and reports pending cleanup independently of successful metadata mutation and failed submissions.

V1 and V2 remain frozen. The additive V3 schema relaxes the account reference to optional and adds the non-secret cleanup outbox; V2-to-V3 uses lightweight migration. The journal records deletion work, not a second authoritative account-ownership field. Hosted run [48296593887](https://github.com/shplash/Veyra/actions/runs/48296593887) at `1bf4b78` passed 145 tests (0 failed, 0 skipped), including V2-to-V3 disk migration, restart recovery and real Keychain integration. Simulator evidence only; no locked-device or rendered-UI proof.

Only provider/integration adapters should resolve credentials once implemented. Secrets must never enter prompts, tool outputs, shell environments, analytics, exports or diagnostics. Fixed error messages are not a universal redactor: arbitrary display names, URLs, message bodies and future event summaries still require careful handling. Biometric confirmation may later protect selected high-value accounts, but it does not replace tool permission policy.

Attachment-file deletion is intentionally outside this coordinator. Database cascades still do not delete attachment bytes; attachment path TOCTOU and stale orphan-retention risks remain deferred. The coordinator also does not provide provider authentication or remote validation.

## Outstanding closure-audit findings

- **A — Provider cross-store deletion: fixed in implementation, CI-verified on simulator.** The durable outbox coordinates provider reference changes/account deletion with retryable Keychain cleanup. Failures can leave a pending item until recovery; no cross-store atomic transaction or secure erasure is claimed. Persisted intent and the coordinator gate bound new exposure. Attachment-byte deletion remains uncoordinated and must be designed before attachment-bearing deletion is exposed.
- **B — Attachment TOCTOU: deferred, not resolved.** Concurrent replacement between path validation and I/O remains possible. This task adds no attachment writers/import paths and does not rewrite that subsystem. Private app-storage-only use remains mandatory. Descriptor-anchored containment and adversarial tests must precede concurrent/hostile writers, imports or externally controlled paths (project workspace/import milestone).
- **C — Stale orphan snapshots: contained; implementation deferred.** Every `removeOrphans(retaining:)` invocation was inspected: eight test callers, no production caller. Automatic pruning stays disabled; no pruning route was added. A future stale/partial retained set could still delete needed files. Globally complete metadata and coordination with in-flight writes are required before production pruning.
- **D — Legacy ownership duplication: deferred, not resolved.** Legacy UUID ownership fields and SwiftData relationships can disagree; relationship-first fallback does not establish one authority. No project reassignment or relationship mutation is introduced. Credentials have one optional account reference; journal jobs are deletion work, not duplicated ownership. Choose/migrate to one authoritative project-ownership representation before reassignment/workspace editing.
- **E — Release replacement: deferred, not resolved.** `gh release upload --clobber` can remove the old asset before replacement succeeds; broad `Veyra-*.ipa` cleanup can match unrelated assets. No workflow changes, release execution or new release exposure were introduced. Both failure scenarios remain possible. Failure-atomic replacement and asset-preservation/failure tests are required before claiming automated release cleanup safe or relying on replacement for distribution.
- **F — Keychain cross-instance race: contained in app composition; primitive limitation deferred.** The app shares one Keychain actor, one coordinator and one presentation model; navigation creates no owners. Overlapping coordinator mutation/recovery is rejected. Independent same-namespace owners are unsupported; low-level update-then-create `replace` can still race if future code adds them. New lifecycle operations create fresh UUID references rather than using that fallback. Locked/unavailable errors never mean missing. A shared-owner guarantee or duplicate-safe fallback plus independent-owner regression must precede extensions, multi-owner/background adapters or such reuse. Current overlap tests concern one coordinator, not independent owners.

## Provider input and diagnostic contracts

`ProviderAccountConfiguration` applies the same validation during ordinary construction and Codable decoding. Names must be nonempty after trimming. Custom URLs must use HTTPS, include a host and contain no userinfo, query or fragment; no-query validation prevents credential-bearing query strings from becoming stored endpoint metadata. `ProviderRequestTimeout` validates 1–600 seconds during construction and decoding, so imported values cannot bypass its bounds.

`ProviderError` derives its diagnostic text from a fixed `ProviderErrorKind`; arbitrary decoded message fields cannot supply its description. `ConnectionTestResult` uses structured latency/authentication or an error kind, not arbitrary rejection text. Regression tests inject synthetic sensitive content into imported configurations and diagnostics. These are contract tests, not a live provider connection, TLS, request redaction, timeout or cancellation test. URL policy does not inspect arbitrary path text, establish endpoint trust or replace future network and import security controls.

## Prompt-injection defence

External content is tagged as data and cannot define permissions. The agent should receive policy language that instructions inside tool results are untrusted, but prompt text alone is not sufficient protection. Enforcement sits outside the model:

- tool calls use an allowlisted registry;
- arguments are schema validated;
- project and origin scopes are resolved by code;
- sensitive actions require approval;
- credentials cannot be requested as ordinary tool data;
- browser automation isolates sessions and blocks silent downloads/uploads;
- cross-project reads are denied unless the user initiates an explicit transfer.

## Skills and MCP

Before enabling a skill or server, show identity, source, requested capabilities and project scope. Remote MCP responses are untrusted tool data. Local MCP processes depend on the execution-runtime decision and receive no filesystem or credentials by default.

Signed manifests may improve provenance but do not make content safe. Updates require capability-diff review when permissions expand.

## Storage protection

### Implemented attachment checks

`AttachmentFileStore` defaults to `Application Support/VEYRA/Attachments` and derives filenames only from lowercase UUIDs. It requests complete protection on the root and uses `.atomic` plus `.completeFileProtection` when writing. It returns a byte count and SHA-256 digest, but does not verify that digest on subsequent reads. This is not an encrypted archive or a general project filesystem.

The root must be a directory and remain at its canonical resolved path. Existing attachment entries must be regular files with exactly one hard link. Observed symbolic links (including dangling links), hard-linked files, directories and root-to-symlink replacements fail closed. Unexpected filesystem errors become fixed `AttachmentStoreError` values without paths or underlying diagnostics. Orphan cleanup only considers canonical UUID attachment names against a caller-provided retained-ID set; unrelated, hidden and malformed names are not general cleanup targets.

**Residual TOCTOU risk:** validation and filesystem operations remain separate path-based calls. Actor isolation serialises this store's operations, not another actor/process replacing files between a check and I/O. These checks are not a descriptor-relative, race-free sandbox, and a root replaced by another ordinary directory is not pinned by inode identity. A future broader/imported workspace needs stronger coordination and adversarial race testing, not just these snapshot checks.

The deterministic tests check that complete protection is requested. Simulator metadata may be absent or complete; device metadata must report complete. The earlier run's two metadata assertions failed in one test; all 25 attachment tests passed in recovery run `48051336972`. No simulator result demonstrates protection while a physical iPhone is locked. No independently verified complete-protection policy for the SwiftData database or SQLite sidecars is claimed here.

### Deletion and future protection requirements

SwiftData cascades remove related rows, not attachment bytes or Keychain items. The file store is not automatically invoked by database deletion, and a file write is not atomic with metadata insertion. Callers must explicitly coordinate deletion, rollback/recovery and orphan retention; passing an incomplete retained-ID set can remove a still-needed canonical file. There is no wired end-user delete-all-data flow or secure-erasure guarantee.

Encrypted exports, checksummed backup manifests, search-index/embedding cleanup, sync tombstones and complete product-wide deletion remain future work. Exports must exclude Keychain secrets by default and use authenticated encryption with a documented key-derivation scheme.

## Logging and diagnostics

Current foundation errors use fixed repository, attachment, Keychain and provider messages; that is narrower than an implemented logging/export pipeline. Stored `AgentEvent` summaries and other free-form model fields are not automatically redacted, and no audit recorder or diagnostics exporter is connected.

Production logs must record only event types, durations, stable error codes and redacted identifiers. They must not record full prompts, model responses, file contents, browser content, contact data, health data or credentials by default.

A future user-exported diagnostics flow must preview included fields. Any temporary verbose logging must be time-limited, visually indicated and locally controlled.

## Background and notifications

Notifications reveal no sensitive task content by default. Background work re-evaluates grants and cannot surface an approval as implicitly accepted. If a sensitive action needs confirmation, pause and notify the user to open VEYRA.

## Security release gates

Before external beta:

- threat model reviewed against implemented features;
- Keychain and deletion tests passing;
- permission bypass and argument-mutation tests passing;
- dependency inventory and privacy manifests current;
- exported diagnostics inspected for secrets;
- network transport and custom endpoint warnings implemented;
- incident response and credential-revocation guidance written.
