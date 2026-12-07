# iOS Execution Sandbox Feasibility

## Recommendation

Do not make an embedded Linux environment a dependency of VEYRA's first agent release. Design an execution abstraction now, ship native tools and optionally a remote execution environment first, and treat an on-device Linux runtime as a separately approved research track.

This recommendation trades offline shell breadth for a lower legal, App Store, security and maintenance risk. It also prevents the agent engine from becoming coupled to one emulator.

## What is feasible

An iPhone application can embed a user-mode emulator or interpreter that executes code inside its own process and app container. A persistent virtual filesystem, pseudo-terminal UI, package files and network access through the host process are technically possible. Native bridges can expose carefully selected Apple framework operations.

That does not mean unrestricted Linux execution exists:

- no arbitrary child processes outside the application's process model;
- no general access beyond the app sandbox and explicit document permissions;
- finite memory and CPU under mobile thermal constraints;
- suspension when background execution time ends;
- architecture and package compatibility limited by the chosen runtime;
- App Review scrutiny for downloaded or interpreted code and product behaviour;
- substantial attack surface from parsers, packages, shell commands and network clients.

## Distribution options

| Option | Offline | Capability | Main cost |
|---|---:|---:|---|
| Native VEYRA tools only | Yes | Medium | Each capability needs a typed adapter |
| Restricted embedded scripting, such as JavaScriptCore | Yes | Medium | Not a Linux environment; strict APIs needed |
| Embedded user-mode Linux runtime | Yes | High | Licensing, review, security and build complexity |
| User-hosted remote runner | No | High | Setup burden and remote data exposure |
| Managed remote runner | No | High | Infrastructure cost, trust and compliance obligations |
| Hybrid native plus optional runners | Partial | Highest | More product and policy complexity |

## Licensing gate

OpenMinis documents its combined application as GPL-3.0 because it links GPL runtime components. VEYRA cannot assume that another project's iOS distribution exception, fork licence or compliance process transfers to it. Before evaluating code-level integration:

1. identify candidate runtime implementations and exact versions;
2. obtain their complete licence texts and exceptions;
3. establish static/dynamic linkage and distribution form;
4. review App Store terms and source-delivery obligations with counsel;
5. decide VEYRA's product licence;
6. record the accepted decision in an ADR.

Until that gate passes, runtime research remains documentation and isolated prototypes outside the production target.

## Proposed abstraction

```swift
protocol ExecutionEnvironment: Sendable {
    var capabilities: ExecutionCapabilities { get async }
    func startSession(configuration: SessionConfiguration) async throws -> ExecutionSession
}

protocol ExecutionSession: Sendable {
    func execute(_ request: CommandRequest) -> AsyncThrowingStream<CommandEvent, Error>
    func sendInput(_ input: Data) async throws
    func resize(columns: Int, rows: Int) async
    func cancel(commandID: UUID) async
    func close() async
}
```

The real contracts must include bounded output, timeouts, working-directory handles, environment-variable references, resource metrics and evidence of exit status. Secrets should be injected through a narrow broker and never written into command history or activity logs.

## Project isolation model

Each project gets:

- an immutable internal identifier;
- its own file root and environment metadata;
- a dedicated serial command actor;
- quotas for stored bytes, output, CPU time and concurrent commands;
- explicit read-only or read-write mounts;
- a permission ledger;
- export and reset operations.

A global scheduler enforces device-level limits. Sub-agents cannot inherit broader access than the parent run and receive time-limited capabilities rather than raw paths.

## Terminal design

The terminal must display actual streamed bytes from an execution session. It needs terminal emulation rather than a styled text log, including:

- PTY resize and lifecycle;
- ANSI colour and cursor behaviour;
- keyboard accessory for control keys;
- selection, copy and paste;
- command and output search;
- visible process/connection state;
- clear cancellation and timeout feedback;
- accessible alternatives for important status.

No terminal UI should ship until it can execute a command, capture its real exit status and prove cancellation.

## Background limits

A long-running on-device process cannot be promised when iOS suspends the app. VEYRA should checkpoint environment metadata and command records, then either:

- require foreground continuation;
- ask the user to resume through a notification;
- run eligible short maintenance through scheduled background tasks;
- hand explicitly approved work to a remote runner.

The UI must distinguish running, suspended, interrupted and remotely running states.

## Security requirements before production

- No host path access without a scoped capability.
- Network policy by project and destination class.
- Package downloads and imported scripts treated as untrusted.
- Output and file-size limits.
- Wall-clock timeout and cooperative cancellation, with hard termination where the runtime supports it.
- Root filesystem integrity verification.
- Audit events for command, requester, grants, exit status and produced files.
- Fuzzing and malicious archive/path traversal tests.
- Dependency and CVE response process.

## Research acceptance criteria

An embedded runtime is eligible for a production ADR only if a prototype can:

1. build reproducibly for device and simulator where claimed;
2. run representative shell, Python, Git and package workflows with real output;
3. enforce two project filesystem boundaries under adversarial tests;
4. cancel runaway work and recover without app restart;
5. remain stable under memory pressure and repeated suspend/resume;
6. pass dependency and licence review;
7. present a credible App Store distribution plan;
8. show that the product value exceeds the ongoing maintenance cost.
