# OpenMinis Architecture Assessment

## Scope and provenance

Assessment performed on 7 December 2026 from the public `OpenMinis/OpenMinis` repository, including its root layout, README, build guide, third-party licence inventory, iOS source organisation, provider directory, chat/agent directory and iOS sandbox summary. This is a research assessment, not a code-import plan.

No OpenMinis source has been copied into VEYRA.

## What OpenMinis demonstrates well

### Breadth in a real native product

The repository contains distinct iOS targets for the application, sharing, widgets and file-provider behaviour, plus native integrations, provider adapters, browser use, backup, background work and a Linux runtime. This is stronger evidence of working product scope than a UI-only agent prototype.

### Explicit provider and agent concerns

The public tree separates provider implementations and includes model catalogues, OAuth refresh coordination, quotas, thinking levels and sub-agent definitions. Its chat area exposes dedicated files for the agent loop, concurrent tools, cancellation, context usage, compaction, fallback, persistence, SSE, tool preflight and recovery-related behaviour.

### Practical iOS sandbox design

The documented sandbox combines an ARM64 iSH fork, Alpine userspace, a fake filesystem, scoped bind mounts and native command offloads. It recognises that direct guest access to Apple frameworks is impossible and routes narrow commands through native handlers.

### Honest build and licence documentation

The build guide identifies source-built native dependencies, device/simulator architecture constraints and licence-sensitive FFmpeg configuration. The third-party inventory makes the GPL basis and transitive licences visible.

## Weaknesses and risks VEYRA should avoid

### Very large feature-centric files

The inspected iOS tree includes provider/configuration files exceeding 100 KB and many `AIChatViewModel` extensions ranging into tens or hundreds of kilobytes. File splitting alone does not create clean boundaries. A central view model that owns orchestration, persistence, provider conversion, tools, speech, background behaviour and UI state becomes hard to reason about and test.

**VEYRA response:** put the agent state machine, provider translation, run persistence and UI projection in separate types. SwiftUI observes a compact feature model rather than acting as the engine.

### Runtime serialisation bottleneck

The public iOS sandbox summary describes a single FIFO command coordinator across sessions. This simplifies safety but conflicts with independently progressing project environments and sub-agents.

**VEYRA response:** if a local runtime is approved, give each environment its own serial executor and enforce a global resource budget above them. Parallelism should be explicit and bounded.

### Session-oriented mounts versus project isolation

The documented paths centre on session directories plus global memory and skills. That is useful, but VEYRA's product model requires project-first filesystem and permission boundaries.

**VEYRA response:** stable project containers own files, environment metadata and access grants; conversations receive scoped views of those resources.

### Coupling native tools to guest command interception

Native offloads are powerful, but making a Linux command path the central bridge can force native integrations through runtime assumptions.

**VEYRA response:** use a native tool registry as the primary abstraction. A shell adapter can invoke registered tools, but EventKit, Contacts and other integrations should not require a Linux guest.

### Copyleft and distribution constraints

OpenMinis explicitly attributes GPL-3.0 status to linked GPL runtime components. Reusing its iSH fork or source would create material obligations and could determine VEYRA's entire distribution model.

**VEYRA response:** clean implementation; no runtime selection until licensing counsel and product ownership decide between proprietary, permissive, GPL or split-service strategies.

### Complexity cost

The public repository combines mobile platforms, native dependencies, root filesystems, media stacks, cloud backup and many extensions. This has a high build and maintenance burden.

**VEYRA response:** earn scope through vertical slices. Keep the repository buildable without large generated binaries, and gate each advanced subsystem behind an accepted architecture decision.

## Concepts worth retaining independently

- Provider adapters behind a VEYRA-owned protocol.
- Explicit streaming, cancellation, fallback and context compaction.
- User-visible activity instead of exposing hidden reasoning.
- Folder-based skills loaded on demand.
- Native offloads for operations best handled by Apple frameworks.
- Scoped filesystem mounts and persistent project storage.
- Verifiable browser actions.
- Build documentation that names real limitations.
- A complete third-party licence inventory.

These are product and architecture patterns. Their VEYRA implementations must be independently designed and authored.

## Recommended VEYRA differentiators

1. **Project-first model:** permissions, memory, files, environments and provider preferences derive from a project boundary.
2. **Typed activity ledger:** every model request, approval and tool run becomes a concise, user-visible event with evidence and cost where verified.
3. **Composable engine:** the agent core works with native tools, remote tools or a sandbox without changing its state machine.
4. **Memory provenance:** every remembered fact names its source and scope and can be corrected.
5. **Consumer-safe defaults:** no external side effect without clear authority; no hidden credential movement into prompts or guest environments.
6. **Smaller auditable components:** prefer actors and use cases with focused tests over a central multi-thousand-line chat view model.

## Research still required

- Inspect permission and MCP implementations in greater depth before defining wire-level compatibility.
- Test actual iSH/App Store behaviour and current Apple review policy if an on-device runtime remains a goal.
- Compare current skill conventions from multiple ecosystems using clean-room documentation.
- Confirm official OAuth policies for every target provider before implementation.
- Review OpenMinis backup, conflict resolution and browser automation evidence flows at behavioural level only.
