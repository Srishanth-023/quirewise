# Quirewise Accessibility and UX Conformance Report

**Audit Date:** 2026-12-02
**Target Standard:** WCAG 2.2 AA & Windows Accessibility Guidelines

---

## 1. Automated Accessibility & Contrast Verification

All frontend accessibility, contrast, and visual hygiene checks ran cleanly after edits:

| Verification Gate | Command | Result | Scope Covered |
| --- | --- | --- | --- |
| Structural Axe-Core Audit | `vitest run src/tests/a11y.test.ts` | **7 / 7 PASS** | Home + recent files, active workspace + inspector, locked file inline password form, Settings, About, Legal views, Command Palette, tool search navigation |
| Contrast Ratio Mathematical Check | `vitest run src/tests/contrast.test.ts` | **12 / 12 PASS** | Every light & dark theme token pair (`bg`, `surface`, `surface-2`, `selection`, `accent-surface` vs `text`, `text-muted`, `accent`, `success`, `warning`, `danger` >= 4.5:1; `focus` & `control-border` >= 3:1) |
| Svelte Template & Type Diagnostics | `svelte-check --fail-on-warnings` | **0 errors, 0 warnings** | ARIA attributes, bindings, Svelte 5 reactivity across all UI views |
| ESLint + Ink & Paper Visual Lint | `pnpm -C apps/desktop/ui lint` | **PASS (0 findings)** | Logical RTL CSS (`margin-inline`, `padding-inline`, `text-align: start/end`), no raw hex outside `tokens.css`, no shadows/blur/gradients, no em dashes |

---

## 2. Accessibility Architecture Inspection

Static inspection of `apps/desktop/ui/src/` verified strong built-in accessibility discipline:
- **Semantic Landmarks & Controls**: `aria-` attributes (`133` occurrences), explicit `role=` annotations (`42` occurrences), `aria-current="page"`, `aria-expanded` / `aria-controls` accordion categories (`Nav.svelte`), `role="status"` live regions for tool search/loading states, and determinate `<ProgressBar>` page counts.
- **Keyboard Focus & Native Modals**: `Dialog.svelte` renders HTML `<dialog>` via `showModal()`, providing native browser focus trapping, `Escape` key cancellation, and focus return cleanly without brittle JS focus-trap hacks. Six components style explicit `:focus-visible` outlines (`2px` `--focus` with `2px` offset, `24x24px` minimum interactive targets in `tokens.css`).
- **Windows High Contrast (`forced-colors: active`)**: `tokens.css:110-130` maps every surface, border, text, selection, and focus token cleanly to Windows system colors (`Canvas`, `CanvasText`, `Highlight`, `HighlightText`) across `5` CSS rules.
- **Reduced Motion (`prefers-reduced-motion: reduce`)**: `tokens.css:132-137` zeroes `--motion-fast` and `--motion-base` transitions cleanly to `0ms`.
- **RTL & Internationalization Readiness**: `visualLintRules.mjs:66` automatically rejects physical directional CSS (`margin-left`/`right`, `padding-left`/`right`, `text-align: left/right`), enforcing logical CSS properties cleanly.

---

## 3. Limitations & Unverified Accessibility Areas (`NOT TESTED`)

1. **Axe Rules Suppressed in jsdom (`apps/desktop/ui/src/tests/a11y.test.ts:69`)**: `axe.run` explicitly sets `{ 'color-contrast': { enabled: false }, region: { enabled: false } }`. Live computed CSS contrast inside WebView2 is partially mitigated by `contrast.test.ts` on raw tokens, though dynamic overlaid states (`Disabled`, `Selection` in PDF viewer/editor canvas, `Toast`) are not visually rendered by jsdom (`HTMLCanvasElement.getContext()` unimplemented warnings logged during Vitest).
2. **Assistive Technology / Live Screen-Reader Testing (`NOT TESTED`)**: Real keyboard-only navigation walkthroughs, Windows Narrator / NVDA screen-reader announcement testing on the running Tauri desktop window, and 200%/400% Windows DPI zoom checks across PDF Editor / Organizer grids have NOT been performed interactively.
3. **PDF/UA Remediation Scope**: Note `CheckPdfua` validates PDF/UA structure of PDFs, while live interactive PDF Editor canvas annotations render primarily visually via PDFium + `<canvas>`.
