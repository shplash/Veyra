# VEYRA Licensing Strategy

## Current decision

Do not add a `LICENSE` file yet. Until the owner selects a licence, normal copyright protections apply. This is deliberate, not an omission.

This document is engineering guidance, not legal advice. Obtain qualified counsel before distribution, accepting outside contributions or linking copyleft runtime components.

## OpenMinis boundary

OpenMinis declares GPL-3.0 for the combined application and documents GPL-licensed iSH and PRoot components. VEYRA therefore follows a clean implementation rule:

- no OpenMinis source, assets, translations, prompts or build scripts;
- no code copied and renamed;
- no linkage to OpenMinis binaries or forks;
- no assumption that an App Store exception for another project automatically covers VEYRA;
- architectural concepts may be studied, but VEYRA code must be authored independently.

## Decision required before public distribution

Choose one of these product-level strategies:

1. **Proprietary application.** Keep all first-party source closed and use only compatible permissive dependencies. An on-device Linux runtime would need an independently licensed implementation or be replaced by remote execution.
2. **Permissive open source.** Licence VEYRA under MIT, Apache-2.0 or a similar licence, while still avoiding linked strong-copyleft components unless their terms are compatible with the complete distribution plan.
3. **GPL application.** Adopt GPL obligations for the combined work and assess App Store terms, source delivery, installation-information issues and every linked dependency. This requires legal review and an operational source-release process.
4. **Split architecture.** Keep the native client under the chosen licence and communicate over a documented network boundary with a separately deployed execution service. Counsel should confirm that the components remain separate works in the intended deployment.

## Dependency intake checklist

Before adding a package or binary, record:

- exact name, version, source and checksum;
- direct and transitive licences;
- static versus dynamic linkage;
- source-offer, attribution and notice obligations;
- privacy manifest and required-reason API declarations;
- network endpoints and telemetry;
- maintenance health and minimum supported iOS version;
- whether equivalent native code is practical.

## Contribution policy

Do not accept significant external contributions until the project has a licence and a contributor policy. A contributor licence agreement or Developer Certificate of Origin may be appropriate depending on the selected business model.

## Branding

VEYRA is a working mark. Complete trademark clearance, App Store name checks, domain checks and social-handle checks before release. Source-code availability does not grant trademark rights.
