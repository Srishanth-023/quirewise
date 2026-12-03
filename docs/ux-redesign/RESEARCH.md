# Quirewise UX Research & External Pattern Synthesis

**Date:** 2026-12-03
**Scope:** Windows Desktop (Fluent 2 / professional document tools) and Android Mobile (Material Design 3 adaptive & scanner flows)

---

## 1. Methodology & Epistemic Separation

Every section below explicitly separates:
- **Observed Evidence:** Documented product guidance, official design-system specifications, and public product patterns.
- **Inference:** Behavioral conclusions drawn from those patterns.
- **Quirewise Design Decision:** Concrete architectural choices applied to Quirewise Desktop and Quirewise Mobile without copying proprietary assets or layouts.

Note: Microsoft Lens is retired and excluded as a current product reference.

---

## 2. Microsoft Fluent 2 & Windows Desktop Patterns

- **Observed Evidence (Microsoft Fluent 2 Design System & Windows App UX):**
  - Fluent 2 separates global structural navigation (`NavigationView`) from horizontal command bars (`CommandBar`) and modal/contextual overlays.
  - Keyboard traversal uses `Tab` / `Shift+Tab` between regions, arrow keys inside toolbars/lists, `Enter`/`Space` activation, and `Esc` dismissal without focus traps.
  - Shortcuts (`Ctrl+O`, `Ctrl+K`, `Ctrl+F`, `Ctrl+Z`, `Ctrl+Y`, `Delete`, `F1`) are surfaced in tooltips, menus, and command lists with programmatic ARIA labels.
- **Inference:** Keeping 68 tools permanently expanded inside the primary left navigation competes with global routes and forces linear scrolling for routine tasks.
- **Quirewise Design Decision:**
  - Collapse Desktop left navigation into compact top-level destinations (`Workspace`, `Tools`, `Jobs`, `Recipes`, `Settings`) with collapsible rail support.
  - Provide a dedicated searchable **Tools** catalog view + deterministic `Ctrl+K` **Command Palette** with synonym matching (`combine` -> Merge, `shrink` -> Compress, `black out` -> Redact, `OCR`, `pages`).

---

## 3. Document Canvas & Contextual Editing (Drawboard PDF, Figma, PDF Expert, Linear)

- **Observed Evidence:**
  - **Figma:** Keeps a clean top-center creation toolbar and renders a **selection-dependent right-side inspector** (page settings when nothing is selected; typography/stroke/layout properties when an object is selected).
  - **Drawboard PDF:** Docks markup tools near the canvas edge with a right-side properties/layers panel so cursor/stylus travel distance (Fitts's Law) stays minimal.
  - **PDF Expert:** Combines a restrained top bar, collapsible left thumbnails/outline rail, and selection-contextual inspector.
  - **Linear:** Pairs instantaneous `Ctrl+K` deterministic command search with concise status pills and single-click follow-up actions.
- **Inference:** Quirewise Desktop's current `Workspace.svelte` stacks `RunBar`, `Completion`, `Queue`, and `Preview` vertically above the PDF thumbnails, pushing the document below the fold on smaller windows and burying tool actions.
- **Quirewise Design Decision:**
  - Shift Desktop Workspace into a 3-region document-first layout (`Global Navigation | Primary Document Canvas | Contextual Inspector`) where the PDF page / organizer / editor canvas dominates center stage.
  - Add a collapsible document utility bar (single-page focused view vs thumbnail grid, zoom/fit controls, page nav, inspector toggle) and move Run / Schema options / Inspect facts into a crisp right-side Contextual Inspector.

---

## 4. Material Design 3 Adaptive Layouts & Android Patterns

- **Observed Evidence (Material Design 3 & Android Platform Guidance):**
  - M3 defines explicit width breakpoints: **Compact** (`<600dp`), **Medium** (`600-839dp`), and **Expanded** (`>=840dp`).
  - Canonical **Supporting Pane** and **List-Detail** layouts show one pane at a time on Compact phones and side-by-side panes on Medium/Expanded tablets and foldables.
  - Modern Android (API 35/36) enforces **edge-to-edge** rendering with proper `SafeArea` / gesture inset clearance, **Predictive Back** hierarchy (`PopScope` / sheet-first dismissal), and minimum `48dp` touch targets.
  - Current Android document capture patterns (Google Drive / OneDrive document scan) defer camera permission until Scan starts, provide immediate page-count feedback after capture, and support review/crop/rotate/reorder before saving.
- **Inference:** While `HomeShell` already switches `NavigationBar` -> `NavigationRail` at `600dp`, individual screens (`ToolsScreen`, `ViewerScreen`, `ToolExecutionScreen`, `JobsScreen`, `SettingsScreen`) still render single-column mobile stacks even on `840dp+` tablets, and lack unified `PopScope` hierarchy guards when jobs are active.
- **Quirewise Design Decision:**
  - Keep phone Compact UX thumb-reachable (bottom bar, full-page configuration for complex forms, contextual sheets for bounded choices).
  - Upgrade Medium/Expanded layouts to true Supporting Pane / List-Detail views (`ToolsScreen`: searchable catalog + live detail preview; `ToolExecutionScreen`: inputs/preview + configuration/results side-by-side; `ViewerScreen`: page canvas + collapsible thumbnail/facts rail).
  - Enforce `PopScope` predictive back hierarchy across tool forms, modals, and active jobs.
