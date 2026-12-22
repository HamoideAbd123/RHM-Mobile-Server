# RHM Design System Reference

## Purpose

RHM uses the [VoltAgent/awesome-design-md](https://github.com/VoltAgent/awesome-design-md) repository as a curated research library for understanding and comparing documented design systems.

The collection describes visual themes, semantic color roles, typography, component styling, layout, elevation, responsive behavior, and practical prompts for design-aware coding agents.

## How RHM incorporates it

RHM does **not** adopt a third-party brand identity. Instead:

1. The repository-root [`DESIGN.md`](../DESIGN.md) is the project-specific design contract.
2. Existing Flutter theme definitions and shared widgets remain the implementation source of truth.
3. Contributors may consult upstream examples to evaluate patterns, then adapt suitable ideas to RHM's own tokens, Android constraints, and component architecture.
4. Arabic RTL, English LTR, accessibility, small-screen behavior, and privacy/security requirements are mandatory acceptance criteria.
5. Design guidance does not override [`AGENTS.md`](../AGENTS.md), the architecture documentation, or the applicable skills under `.agents/skills/`.

## Upstream source and license

- Project: [VoltAgent/awesome-design-md](https://github.com/VoltAgent/awesome-design-md)
- Upstream README: [README.md](https://github.com/VoltAgent/awesome-design-md/blob/main/README.md)
- Upstream license: [MIT License](https://github.com/VoltAgent/awesome-design-md/blob/main/LICENSE)

The upstream repository identifies itself as MIT-licensed. Its license notice must be retained when redistributing copied or substantial portions of its files. RHM's design contract is independently written for this application; this reference page links to the upstream collection rather than vendoring its full contents.

## Recommended workflow for UI work

1. Read root `AGENTS.md` and `DESIGN.md`.
2. Read the relevant skill under `.agents/skills/`.
3. Inspect the current Flutter theme, shared widgets, and target screen before proposing visual changes.
4. Select a relevant upstream example only when it solves a concrete design question.
5. Translate the idea into RHM semantic tokens and reusable components; do not paste raw third-party colors or typography blindly.
6. Implement and test both Arabic RTL and English LTR, light and dark themes, accessibility, and narrow Android layouts.
7. Record any new semantic token or reusable pattern in the app's central theme/component layer.

## Non-goals

- No runtime dependency on the upstream repository.
- No automatic downloading or executing of upstream files during app builds.
- No wholesale replacement of RHM's existing visual identity.
- No assumption that an upstream preview is accessible, responsive, localized, or suitable for RHM without verification.
