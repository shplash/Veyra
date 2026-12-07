# Contributing to VEYRA

VEYRA is in an early private foundation stage.

## Before changing code

1. Read `Docs/Architecture/architecture.md` and the relevant architecture decision records.
2. Check `Docs/Product/feature-matrix.md`; do not mark a feature complete because a view exists.
3. Keep the implementation independent from GPL-licensed OpenMinis source.
4. Open an issue for changes that add a dependency, entitlement, provider authentication method, background mode or executable runtime.

## Engineering rules

- Use Swift and SwiftUI for application code and interface work.
- Prefer structured concurrency; do not introduce detached tasks without a documented lifetime.
- Isolate mutable shared services in actors or on `@MainActor` as appropriate.
- Store credentials only in Keychain. Never place secrets in SwiftData, logs, fixtures or diagnostics.
- Treat provider output, web content, skills, tool results and imported files as untrusted.
- Require explicit confirmation for external side effects unless a user has granted a narrow, revocable standing permission.
- Add tests for new domain behaviour and regression fixes.
- Use SF Symbols and native components unless the design document justifies a custom control.
- Keep all controls functional. If a capability is not implemented, label it accurately or omit it.

## Commit style

Use concise imperative Conventional Commit messages:

- `feat: add provider account validation`
- `fix: cancel streaming request when conversation closes`
- `docs: record sandbox distribution decision`
- `test: cover permission escalation denial`

Keep commits focused and leave the default branch buildable.

## Pull-request checklist

- [ ] iPhone app builds without warnings introduced by the change.
- [ ] Relevant unit, integration or UI tests pass.
- [ ] Accessibility labels and 44-point touch targets are present.
- [ ] Errors are visible and actionable; none are silently swallowed.
- [ ] Logs and diagnostics contain no credentials or private content.
- [ ] `feature-matrix.md` and `handover.md` reflect material status changes.
- [ ] New dependencies include licence and privacy reviews.
