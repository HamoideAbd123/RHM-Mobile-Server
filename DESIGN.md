# RHM Design System

> Product UI contract for RHM Mobile. This document defines how the interface should look and behave; `AGENTS.md` remains authoritative for architecture, security, runtime, and engineering workflow.

## 1. Product identity

RHM is a focused, dependable mobile workspace for projects, tasks, memory, conversations, files, and AI-assisted work. The interface should feel calm, precise, fast, and trustworthy—not like a generic admin dashboard or a marketing landing page.

Design priorities, in order:

1. Clarity of information and user intent.
2. Consistency across screens and interaction states.
3. Readability in Arabic and English.
4. Accessibility and comfortable touch interaction.
5. Efficient use on small Android screens.
6. Visual polish without decorative noise.

Do not imitate another company's brand identity. Use the Awesome DESIGN.md collection as a research/reference library only; RHM must retain its own product identity.

## 2. Source of truth and token discipline

Before changing UI, inspect the current Flutter theme, shared widgets, typography setup, and existing screen patterns. Reuse the repository's actual design tokens and components.

- The existing Flutter theme and shared component layer are the implementation source of truth.
- Do not invent or silently replace brand colors, font families, corner radii, spacing scales, elevation, or breakpoints.
- If a token is missing, propose a semantic token, document its role, and implement it centrally rather than scattering literal values.
- Prefer semantic roles such as `surface`, `onSurface`, `primary`, `onPrimary`, `outline`, `error`, `success`, and `muted` over raw color literals.
- Keep light and dark schemes semantically equivalent and verify contrast in both.
- Avoid one-off styling when an existing shared component or token can express the same design.

## 3. Layout and navigation

- Design mobile-first for Android portrait layouts; support landscape and larger widths without stretching content awkwardly.
- Respect system insets, keyboard/IME, display cutouts, and Android navigation behavior.
- Keep primary navigation stable and predictable. Use clear labels and icons; never rely on icons alone for unfamiliar actions.
- Give each screen one clear primary action. Secondary and destructive actions must be visually subordinate.
- Use consistent page gutters, section spacing, alignment, and content hierarchy.
- Avoid horizontal scrolling for primary workflows. Use responsive wrapping or progressive disclosure.
- Long lists must have explicit loading, empty, error, refresh, and pagination states where applicable.

## 4. Typography and localization

- Support Arabic and English as first-class interface languages.
- Arabic screens must use correct RTL layout direction, alignment, reading order, punctuation behavior, and mirrored navigation affordances where appropriate.
- Do not manually reverse strings or mirror brand/logotype assets.
- Use the app's configured font assets and type scale. Do not introduce a new font dependency without checking licensing, Android packaging, and fallback behavior.
- Maintain a clear hierarchy for screen titles, section headings, body text, labels, helper text, and metadata.
- Avoid truncating important Arabic labels. Test realistic Arabic and Sudanese-Arabic content, not only short placeholder strings.
- Format dates, numbers, and relative time according to the active locale.

## 5. Components and interaction states

Build from shared Flutter components and theme extensions wherever possible. Components should have consistent dimensions, typography, shape, and spacing.

Every interactive component must define and test the relevant states:

- Default, pressed, focused, selected, disabled.
- Loading and progress where work is asynchronous.
- Validation, success, warning, and recoverable error.
- Empty and unavailable states for data-driven components.

Buttons:
- Distinguish primary, secondary, text, and destructive actions by semantic role.
- Use concise action labels with verbs.
- Prevent accidental duplicate submissions while an action is running.

Forms:
- Keep labels visible; do not use placeholder text as the only label.
- Explain validation errors next to the relevant field.
- Preserve entered values when safe after recoverable errors.
- Make password/API-key visibility and save states explicit without exposing secrets in logs or diagnostics.

Cards and lists:
- Use cards only when grouping improves scanning; do not wrap every row in a card.
- Make the whole row tappable only when that behavior is unambiguous.
- Keep metadata visually subordinate and align repeated list content consistently.

Dialogs and destructive actions:
- Explain the consequence and target of destructive operations.
- Require explicit confirmation for irreversible or high-impact actions.
- Support Android back behavior and accessible focus order.

## 6. RHM screen patterns

Apply these patterns consistently to the existing product areas; do not invent new product scope while restyling.

- **Projects and Tasks:** clear project context, status, ownership/scope, useful filters, stable loading and pagination behavior.
- **Memory:** distinguish saved content, scope, source, and available actions; make privacy and deletion consequences clear.
- **Conversations and Chat:** prioritize message readability, streaming status, cancellation, retry, and composer usability; preserve long-message and code readability.
- **Provider settings:** clearly show provider/profile identity and connection status; never reveal stored API keys after save.
- **Files and Backup/Restore:** communicate progress, validation, size, and failure recovery; confirm destructive restore/overwrite operations.
- **Activity and Diagnostics:** show actionable, human-readable status without leaking tokens, credentials, private paths, or sensitive payloads.

## 7. Accessibility and motion

- Meet WCAG 2.2 AA contrast targets where applicable; verify text and controls in both themes.
- Provide touch targets at least 48 dp where practical.
- Support TalkBack semantics, meaningful labels, logical focus order, and scalable text.
- Never encode status using color alone; pair color with text, iconography, or shape.
- Respect reduced-motion preferences. Use motion to explain state changes, not as decoration.
- Avoid flashing, excessive animation, and layout shifts during streaming or loading.

## 8. Responsive behavior and performance

- Validate on narrow Android devices, common phone widths, landscape, and large text settings.
- Avoid fixed heights for content that can grow with Arabic text, keyboard appearance, or accessibility scaling.
- Keep scrolling ownership unambiguous; avoid nested scroll traps.
- Use skeletons or progress indicators only when they clarify a real wait.
- Avoid expensive rebuilds, unnecessary image decoding, and animations in long lists.
- Preserve offline/local-state feedback and distinguish local server readiness from cloud-provider availability.

## 9. Content and visual quality

- Prefer concise, specific language over generic labels such as "Something went wrong".
- Provide a useful next step for recoverable errors.
- Use consistent icon families and avoid mixing filled/outlined styles arbitrarily.
- Use illustrations and gradients sparingly; never let decoration compete with task content.
- Keep spacing and alignment consistent across screens.
- Do not add fake data, misleading success states, or placeholder controls that appear functional.

## 10. Implementation and review checklist

Before marking a UI change complete:

- [ ] Read this file and the applicable `.agents/skills/` instructions.
- [ ] Inspect and reuse existing theme tokens and shared widgets.
- [ ] Verify Arabic RTL and English LTR layouts with realistic content.
- [ ] Verify light and dark themes, including contrast and disabled/error states.
- [ ] Verify small-screen, landscape, keyboard, and large-text behavior.
- [ ] Verify TalkBack labels, focus order, and touch target sizes.
- [ ] Verify loading, empty, error, retry, and success states.
- [ ] Confirm provider credentials, bearer tokens, and private data are never displayed or logged.
- [ ] Add/update Flutter widget tests for changed behavior and run relevant tests and analysis.
- [ ] Capture screenshots only from a real build/device or a deterministic test environment; do not claim visual verification otherwise.

## 11. Reference library

The following project is a design research source, not a runtime dependency:

- [VoltAgent/awesome-design-md](https://github.com/VoltAgent/awesome-design-md)
- [DESIGN.md collection](https://github.com/VoltAgent/awesome-design-md/tree/main/design-md)

When borrowing a pattern, adapt it to RHM's own semantic tokens, accessibility requirements, Arabic/RTL behavior, and existing Flutter components. Do not copy an entire third-party brand system as RHM's identity.

See [docs/DESIGN_SYSTEM_REFERENCE.md](docs/DESIGN_SYSTEM_REFERENCE.md) for provenance, licensing notes, and the workflow for using the collection.
