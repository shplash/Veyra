# ADR 0001: Independently implement VEYRA

- **Status:** Accepted
- **Date:** 2026-12-07

## Context

OpenMinis demonstrates a broad mobile-agent product and is distributed under GPL-3.0. It also links GPL components, including its iSH fork. VEYRA may be inspired by product concepts and publicly documented behaviour, but its ownership, distribution and App Store strategy are not yet settled.

## Decision

VEYRA will be implemented independently:

- Do not copy, translate or adapt OpenMinis source code, resources, prompts, layouts or branding.
- Keep VEYRA in a separate repository with its own module boundaries, names and design language.
- Use public specifications, platform documentation and observed product concepts only as research inputs.
- Record provenance for material architecture decisions.
- Do not add GPL or other strong-copyleft code until the repository owner approves a licensing and distribution strategy after qualified legal review.
- Place every proposed dependency through licence, privacy, security and maintenance review.

## Consequences

The initial implementation takes longer than a fork or reskin, but VEYRA retains freedom to choose a commercial or open-source model. Some capabilities, particularly an on-device Linux runtime, remain blocked pending a runtime and licence decision.
