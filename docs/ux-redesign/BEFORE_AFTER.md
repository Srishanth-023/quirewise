# Before & After Summary (Ink & Paper Next)

## Key UX Improvements

| Area | Before | After |
| :--- | :--- | :--- |
| **Desktop Discovery** | Tools hidden in narrow sidebar tree; no category filter chips or pins; no synonym matching. | Dedicated `Tools` catalog view (`CatalogView.svelte`) + `Ctrl+K` synonym keywords (`combine`, `shrink`, `black out`, `ocr`) + `Pinned` & `Recent` strips. |
| **Desktop Header & Trust** | Minimal breadcrumb + `Ctrl+K` button; theme buried in Settings; no live job status indicator. | Persistent `Local` privacy chip, live `Jobs` status pill, one-click Light/Dark toggle, and `Offline & local` badge on Home. |
| **Desktop Forms & Viewer** | All schema options rendered flat; viewer had no zoom or page-step toolbar. | Progressive disclosure in `SchemaForm.svelte` (`Advanced options` `<details>` for expert flags while keeping security/password fields primary) + Viewer toolbar (`Prev/Next`, `75%-150%` zoom). |
| **Workflow Chaining** | Generic "Run another tool on result" button requiring manual palette search. | Deterministic **"Continue with..."** follow-up chips (`nextToolsFor`) on both Desktop `Completion.svelte` and Android `StagedOutputsSection`. |
| **Android Adaptive & Back** | Fixed single-column Tool Execution & Viewer; no `PopScope` predictive back; no `ListDetail` in Tools. | `WindowSizeClass` (`compact`/`medium`/`expanded`) across `HomeShell`, `ToolsScreen` (`ListDetail` `>= 760dp`), `ToolExecutionScreen` (`SupportingPane` `>= 840dp`), `ViewerScreen` (`SupportingPane` `>= 720dp`), `PopScope` predictive back, and `48dp` touch targets. |

## Desktop Comparison Captures (`docs/ux-redesign/comparison/desktop/`)

- `01-home-1280x800.png`: Updated Home with `Local` chip, Theme toggle, `Tools`/`Jobs` nav items, and `Offline & local` badge.
- `02-command-palette.png`: `Ctrl+K` Command Palette matching `'combine'` to `Merge PDF`.
- `03-tools-catalog.png`: Searchable `Tools Catalog` with category filter tabs and pin toggles.
- `04-jobs-empty.png`: Dedicated `Jobs & Results` empty state with recovery CTAs.
- `05-dark-900x600.png`: Responsive `900x600` Dark Theme layout.
