# Information Architecture (Ink & Paper Next)

## Desktop (Windows - Tauri 2 + Svelte 5)

Top-level routes in `Nav.svelte` and `App.svelte`:
- **Home / Workspace** (`route === 'home'`): Document-first drop zone, quick tools, recent files, and scan integration when no files are loaded; transitions into the 3-pane `Workspace` (Files + Viewer/Organizer/Editor + Tool Options/Run/Completion) once files or a no-input tool are active.
- **Tools** (`route === 'tools'`, `CatalogView.svelte`): Searchable `ToolRegistry` directory with deterministic synonym matching (`combine`, `shrink`, `black out`, `ocr`), category filter chips, Pinned/Recent strips, and multi-file/per-file metadata.
- **Jobs** (`route === 'jobs'`, `JobsView.svelte`): Dedicated active job progress, batch output inspection, retry/cancel controls, and empty-state recovery.
- **Recipes** (`route === 'recipes'`): Multi-step automation workflow builder.
- **Settings / About / Legal** (`route === 'settings' | 'about' | 'license' | 'privacy' | 'terms'`).

Global Header & Shortcuts:
- Header shows `Local` privacy chip, active `Jobs` pill when running or when results are ready, Light/Dark theme toggle, and `Ctrl+K` Command Palette trigger.
- Keyboard shortcuts: `Ctrl+K` (Command Palette), `Ctrl+O` (Add files), `Ctrl+F` (Focus search), `Ctrl+S` (Save outputs), `Ctrl+Enter` (Run tool), `Esc` (Confirm cancel), `?` (Shortcuts help).

## Android (Flutter + Riverpod + GoRouter)

Adaptive Shell (`HomeShell` in `home_shell.dart`):
- **Compact** (`< 600dp`): Bottom `NavigationBar` across Home, Tools, Documents, Jobs, Settings.
- **Medium** (`600dp - 839dp`): `NavigationRail`.
- **Expanded** (`>= 840dp`): Extended `NavigationRail` with labels.
- **Predictive Back (`PopScope`)**: Back navigation from non-Home tabs returns to Home (`_tab = 0`); `ToolExecutionScreen` guards active isolated-worker jobs from accidental back exit.

Adaptive Detail & Supporting Panes:
- **Tools** (`tools_screen.dart`): Single-pane searchable list on `< 760dp`; **ListDetail** split pane on `>= 760dp` with live tool summary and `Configure & Run` CTA, synonym search, and `48dp` favorite pin buttons.
- **Tool Execution** (`tool_execution_screen.dart`): Stacked scroll view on `< 840dp`; **SupportingPane** side-by-side (`Input Queue + Options` | `Output Preview + Run + Staged Outputs`) on `>= 840dp`, plus deterministic **"Continue with..."** follow-up chips on staged PDF outputs.
- **PDF Viewer** (`viewer_screen.dart`): Full-bleed `InteractiveViewer` + bottom page scrubber (`>= 48dp` targets) on `< 720dp`; side-by-side **Document Facts & Quick Tools** `SupportingPane` on `>= 720dp`.
