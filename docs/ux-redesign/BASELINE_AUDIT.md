# Quirewise Baseline UX Audit & Capability Inventory

**Audit Date:** 2026-12-03
**Baseline Captures:** `docs/ux-redesign/baseline/desktop/` (`01`..`07`), `docs/ux-redesign/baseline/android/` (`01`..`02`)
**Viewport / Environments:** Desktop Vite + `mockTauri` (`1280x800` light, `900x600` dark); Android 16 `Pixel_10` Release APK (`1080x2424`)

---

## 1. Verified Capability Baseline

- **Rust `ToolRegistry`:** `68` registered capabilities across 9 tool groups (`organize`, `optimize`, `convert-to-pdf`, `convert-from-pdf`, `edit`, `forms`, `security`, `intelligence`, `validate`).
- **Desktop (`apps/desktop/ui`):** Full `ToolRegistry` wired via Tauri IPC; Vite browser mock (`mockTauri.ts`) previously only mocked 9 preview tools and failed to populate tools in certain dev scenarios (`01-home-1280x800.png` showed `"No tools are available in this build yet"`).
- **Android (`apps/mobile`):** `57` tools Ready out-of-the-box (`ToolAvailability.available`), `OnDemand` for `ocr` and local AI GGUF tools, `DesktopOnly` for MS Office/LibreOffice (`word-to-pdf`, `powerpoint-to-pdf`, `excel-to-pdf`), veraPDF (`pdf-to-pdfa`, `validate-pdfa`, `check-pdfua`), and `linearize`.

---

## 2. Heuristic UX Findings

| ID | Severity | Platform | Workflow | Evidence | Consequence | Proposed Resolution | Validation |
|---|---|---|---|---|---|---|---|
| `UX-01` | **High** | Desktop | Global Nav & Discovery | `Nav.svelte` embeds all 9 categories + 68 tools in left sidebar alongside `Home`, `Recipes`, `Settings`, `About`, and 3 legal links | Cluttered sidebar, no dedicated searchable catalog view, slow scanning for non-shortcut users | Separate slim global nav (`Home`, `Tools`, `Jobs`, `Recipes`, `Settings`) + dedicated `Tools` catalog with favorites, recent tools, categories, and availability badges | Vitest + Playwright + keyboard nav test |
| `UX-02` | **High** | Desktop | Document Workspace | `03-workspace-viewer-inspect.png`: `RunBar`, `Queue`, and `Completion` sit vertically above `Viewer`, and `Viewer` only shows a thumbnail grid (`PageGrid`) | Document canvas is pushed downward; no focused single-page reader, zoom, fit-width, or collapsible inspector | Make document canvas primary; add reader mode toggle (Focused Page vs Grid), zoom/fit controls, collapsible inspector, and responsive `<1060px` drawer/tab | Vitest + Playwright 900x600 & 1280x800 |
| `UX-03` | **High** | Desktop | Schema Tool Forms | `SchemaForm.svelte` renders all options flatly in one long list with technical labels | Security/common options buried alongside low-level flags; errors discovered only after clicking Run | Classify schema fields (`required`, `common`, `advanced`, `conditional`) with progressive disclosure (`Advanced` disclosure), clearer copy, and inline validation | `forms.test.ts` + schema classification unit tests |
| `UX-04` | **High** | Cross-Platform | Results & Continuation | `Completion.svelte` shows `"Continue with another tool"` opening raw `Ctrl+K`; Mobile has no contextual follow-up chips | Users must manually search/guess logical next steps after Merge, OCR, Scan, or Compress | Add deterministic **"Continue with..."** ranked quick-actions (e.g. Merge -> Organize/Compress/Protect/Page Numbers; OCR -> Compress/Word/Redact) + compression savings delta when measured | `download-flow.test.ts` + Flutter widget test |
| `UX-05` | **Medium** | Desktop | Command Palette (`Ctrl+K`) | `commands.ts` lacks synonym matching (`combine`, `shrink`, `black out`) and document-context actions | Users searching natural task verbs miss matching tools | Add deterministic synonym table + active-document commands (`Inspect`, `Organize pages`, `Close files`, `Toggle theme`) + keyboard shortcut hints | `palette.test.ts` |
| `UX-06` | **Medium** | Desktop | Jobs & Status Visibility | `StatusBar.svelte` shows single status line; no dedicated `Jobs` view separating queued/running/ready/failed/cancelled history | Batch/long-running jobs lack elapsed time, stage clarity, or batch result management | Add dedicated `Jobs` destination + status bar live job indicator linking straight to active/recent jobs | `stores.test.ts` + UI interaction test |
| `UX-07` | **Medium** | Desktop | Browser Dev Mock | `01-home-1280x800.png` showed empty sidebar tools when previewed cleanly | Makes visual regression & Playwright checks blind to tool catalog states | Ensure `mockTauri.ts` cleanly seeds representative catalog groups, jobs, and component states for deterministic Playwright verification | Playwright baseline/comparison script |
| `UX-08` | **High** | Android | Adaptive Medium/Expanded Layouts | `HomeShell` has `NavigationRail >=600dp`, but `ToolsScreen`, `ToolExecutionScreen`, `ViewerScreen` render single-column stacks at tablet widths | Wasted horizontal space on tablets/foldables (`>=600dp` / `>=840dp`) | Add `LayoutBuilder` adaptive breakpoints (`Compact <600dp`, `Medium 600-839dp`, `Expanded >=840dp`) with Supporting Pane / List-Detail layouts | Flutter responsive widget tests (390x844, 700x900, 1200x800) |
| `UX-09` | **Medium** | Android | Design Token Parity & Progressive Disclosure | `ink_paper_theme.dart` exposes only basic colors; `ToolExecutionScreen` renders all schema options flatly | Less consistent spacing/surface hierarchy and noisy mobile forms when keyboard is open | Add `InkPaperTokens` `ThemeExtension` aligned semantically with Desktop CSS tokens; add `Common` / `Advanced` disclosure + `Continue with...` chips + `PopScope` predictive back guard | `flutter test` + Semantics/a11y checks |
| `UX-10` | **Medium** | Cross-Platform | Security & Empty/Error Clarity | Redact/Protect/Sanitize warnings vary in prominence; some empty/error states lack recovery CTA | Users could misunderstand temporary overlay vs permanent redaction or get stuck on missing component errors | Standardize `EmptyState` / `ErrorState` / security notice banners with explicit file-safety reassurance and direct recovery action | `a11y.test.ts` + Flutter widget tests |
