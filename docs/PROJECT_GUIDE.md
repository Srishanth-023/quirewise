# Quirewise: Complete Project Guide (A to Z)

Quirewise is an offline-first PDF toolkit for **Windows (x64 and arm64)** built with **Tauri 2**, **Rust** (2024 edition), and **Svelte 5**. Every operation runs locally on the user's machine with zero cloud uploads and zero telemetry.

---

## 1. Core Principles & Design Goals

- **Offline-first & private**: Files never leave the computer. Network access is limited to explicit user-initiated actions (on-demand component downloads with minisign/SHA-256 verification, optional local Ollama loopback calls, and optional timestamp/revocation checks in digital signing behind explicit consent).
- **Process isolation for untrusted inputs**: Untrusted PDF bytes are only parsed inside `quirewise-worker.exe`, confined in a **Windows Job Object** with strict memory and CPU limits.
- **Atomic, non-destructive writes**: Output files are written via `AtomicFileStore::publish` to temporary files first, verified, and renamed atomically using `resolve_collision` so existing files are never overwritten.
- **Single source of truth for tools & IPC**: Tools implement one `Tool` contract and register in `ToolRegistry`. JSON Schemas generated from Rust DTOs drive both TypeScript IPC types and dynamic Svelte option forms.
- **Strict quality gates**: `#![forbid(unsafe_code)]` across core crates and desktop shell (only the DPAPI/Job Object boundary in infrastructure/worker uses controlled OS FFI), `unwrap_used = "deny"`, `expect_used = "deny"`, `missing_docs = "warn"`, logical CSS properties, WCAG 2.2 AA contrast tests, and `axe-core` accessibility checks.

---

## 2. Repository Layout

| Path | Role |
|---|---|
| `apps/desktop/src-tauri` | Tauri 2 Rust desktop shell (`quirewise-desktop`), command handlers, event bridge, single-instance launch handling |
| `apps/desktop/ui` | Svelte 5 + Vite 8 + TypeScript 6 frontend, design tokens, stores, feature views, `mockTauri.ts`, Vitest/axe/visual-lint tests |
| `crates/domain` | Pure business types and rules (`#![forbid(unsafe_code)]`, no I/O): page ranges, naming, limits, settings, tools, recipes, error codes |
| `crates/application` | Use cases (`RunTool`, batch planning, recipe chaining, `NamingService`), `Tool` trait, `ToolRegistry`, ports, IPC DTOs |
| `crates/infrastructure` | Adapters: `AtomicFileStore`, `JobQueue`, `JobManager`, `WorkerSupervisor`, `WorkerSession`, settings/recent/recipe/signature stores, `ComponentManager`, Explorer menu integration, logging |
| `crates/engines/*` | 13 specialized engine crates implementing application ports (PDFium, qpdf, lopdf, raster, export, OCR, Office, Edge HTML, CMS signing, veraPDF, llama.cpp, Ghostscript plugin) |
| `crates/worker` | Isolated worker executable (`quirewise-worker.exe`) hosting engines inside a Windows Job Object |
| `crates/cli` | Headless CLI (`qw`) exposing tool execution, recipes, inspection, thumbnails, component management, and JSON Schema export |
| `crates/test-support` | Shared test fixtures, PDF builders, and test helpers |
| `fixtures/` | Sample PDFs (valid, damaged, encrypted, forms, scanned, signed, PDF/A, large, malicious), images, Office files, and golden outputs |
| `fuzz/` | `cargo-fuzz` targets (`component_manifest`, `naming_pattern`, `options_json`, `page_range`, `pdf_load`) |
| `scripts/` | Pinned native binary fetchers (`fetch/`), packaging (`package/`), signing & SBOM (`release/`), and CI checks (`checks/`) |
| `vendor/` | Gitignored local directory populated by `scripts/fetch/*.ps1` with pinned native engines & models for dev/packaging |
| `docs/` | Architecture Decision Records (`adr/0001`..`0012`), design docs, per-tool docs (`tools/*.md`), setup/install guides, legal notices, changelog |
| `.github/workflows/` | CI (`ci.yml`), security audit (`audit.yml`), fuzzing (`fuzz.yml`), and signed release (`release.yml`) |
| `build-msi.ps1` | One-step Windows `.msi` build script at repository root |

---

## 3. Architecture & Dependency Boundaries

Quirewise enforces **Clean Architecture** with inward-only dependencies:

```text
ui (Svelte 5)
  -> app-shell (apps/desktop/src-tauri)
    -> application (crates/application)
      -> domain (crates/domain)

crates/engines/*       --implement--> crates/application ports
crates/infrastructure  --implement--> crates/application ports
crates/worker          --hosts------> engines/* + infrastructure (inside Windows Job Object)
crates/cli             --uses-------> domain + application + infrastructure + engines/*
```

### Layer Rules (Enforced by `scripts/checks/check-deps.ps1`)
- **`domain`**: Zero internal crate dependencies. Allowed external crates: `serde`, `schemars`, `thiserror`.
- **`application`**: Depends only on `domain`. Defines traits (ports), `ToolRegistry`, `RunTool`, `BatchPlan`, `Recipe` execution, and IPC DTOs (`IpcTypes`).
- **`engines/*`**: Depend only on `domain` and `application`. Engines never import each other or `infrastructure`.
- **`infrastructure`**: Depends on `domain` and `application`. Implements file store, settings, logging, component installer, job queue, worker supervision, and Windows Explorer integration.
- **`app-shell` (`quirewise-desktop`)**: Thin Tauri adapter (`domain`, `application`, `infrastructure` only; no PDF engines linked in-process).
- **`worker` & `cli`**: Wire `domain`, `application`, `infrastructure`, and `engines/*`.
- **Opt-in license boundary**: `agpl-ghostscript` in `crates/engines/gs-plugin` is strictly opt-in and must never be enabled by default.

---

## 4. Process Model, Concurrency & Delivery Flow

### 4.1 Worker Isolation & Persistent Queries
- **Batch jobs (`WorkerSupervisor`)**: `JobQueue` executes batch units concurrently up to a bounded slot count. Each unit spawns or dispatches to `quirewise-worker.exe`, which applies a Windows Job Object (`confine_current_process`) before reading any input bytes.
- **Interactive queries (`WorkerSession`)**: Read-only operations (PDF inspection, page thumbnail rendering, text/form extraction, redact match search, editor fonts) reuse a persistent worker session over framed stdio IPC so scrolling thumbnails and inspecting documents stays fast.

### 4.2 Desktop Staging & Downloads Delivery Flow
Desktop runs decouple processing from final saving to the user's **Downloads** folder:

1. **Resolution in `commands/jobs.rs` & `commands/recipes.rs`**:
   - If an explicit `output_dir` is provided (e.g., Recipes with a chosen output folder), `DeliveryMode::Direct` writes straight to that folder.
   - Otherwise, if `auto_download` is `false` (the default), `DeliveryMode::StageOnly` is used.
   - If `auto_download` is `true` (via Settings, RunBar, or Recipes toggle), `DeliveryMode::AutoDownload` is used.
2. **Unit-isolated staging**:
   - In `StageOnly` and `AutoDownload` modes, outputs are staged per job and per unit (`<temp>/Quirewise/staged/job-<id>/u<unit>/`) so concurrent units never race on filenames and multi-file outputs (such as `pdf-to-markdown` assets) remain intact.
   - In `StageOnly` mode, `BatchEvent::UnitFinished` emits `saved: false`. The UI displays **Ready to download** with **Download** (or **Download all** for 2+ files) and **Open**.
3. **Saving to Downloads (`download_outputs`)**:
   - Clicking **Download** / **Download all** calls `download_outputs` (`JobManager::download_outputs`), which verifies the path belongs to a known Quirewise output, acquires `download_lock`, and atomically copies the file into the OS Downloads folder via `copy_unique_to_dir` (`sanitize_stem` + `resolve_collision` + `AtomicFileStore::publish` + exact byte-length verification).
   - Existing files in Downloads are never overwritten; collisions automatically receive a unique suffix (e.g., `name (2).pdf`).
   - Once saved, the UI updates the item badge to **In Downloads**, reveals **Show in folder**, and passes the final Downloads path if the user clicks **Run another tool on result**.
4. **CLI (`qw run` / `qw recipe`)**:
   - Always uses `DeliveryMode::Direct`, writing next to each source file or to `--out <dir>`.

---

## 5. Typed IPC & Schema Pipeline

Quirewise eliminates manual TypeScript/Rust contract drift:

1. Rust DTOs in `crates/application/src/dto.rs` and domain option structs derive `schemars::JsonSchema` and register under `IpcTypes`.
2. `qw schema` outputs the combined JSON Schema to stdout.
3. `apps/desktop/ui/scripts/gen-types.mjs` (via `pnpm -C apps/desktop/ui gen:types`) invokes `qw schema` and compiles `apps/desktop/ui/src/lib/ipc/generated.ts` using `json-schema-to-typescript`.
4. `apps/desktop/ui/src/lib/ipc/client.ts` wraps Tauri `invoke` calls (`run_batch`, `download_outputs`, `run_recipe`, `inspect_document`, `render_thumbnail`, `get_settings`, `save_settings`, etc.) and event listeners (`batch`, `component-progress`, `launch`).

---

## 6. Complete Tool Catalog (70 Documented Capabilities)

All tools live behind `ToolRegistry` and are grouped into 9 `ToolGroup` categories (plus `inspect` and `recipes` workflows documented in `docs/tools/`):

| Group | Tools (`docs/tools/<id>.md`) |
|---|---|
| **Organize** | `merge`, `alternate-mix`, `organize`, `split-ranges`, `split-every-n`, `split-by-bookmarks`, `split-in-half`, `split-by-size`, `split-by-text`, `extract-pages`, `remove-pages`, `insert-pages` |
| **Optimize** | `compress`, `repair`, `linearize`, `ocr`, `deskew` |
| **Convert to PDF** | `images-to-pdf`, `tiff-to-pdf`, `word-to-pdf`, `powerpoint-to-pdf`, `excel-to-pdf`, `html-to-pdf`, `scan-to-pdf` |
| **Convert from PDF** | `pdf-to-images`, `extract-images`, `pdf-to-text`, `pdf-to-tiff`, `pdf-to-word`, `pdf-to-powerpoint`, `pdf-to-excel`, `pdf-to-markdown`, `pdf-to-html`, `pdf-to-pdfa` |
| **Edit** | `rotate`, `crop`, `resize`, `flip`, `n-up`, `grayscale`, `page-numbers`, `header-footer`, `bates`, `watermark`, `bookmarks`, `attachments`, `page-labels`, `rename-by-content`, `edit-metadata`, `remove-annotations`, `edit-pdf`, `annotate` |
| **Forms** | `fill-sign`, `sign-pdf`, `create-forms`, `flatten` |
| **Security** | `protect`, `unlock`, `sanitize`, `redact`, `compare`, `digital-sign`, `verify-signatures` |
| **Intelligence (Local AI)** | `smart-split`, `ai-summarizer`, `translate-pdf` |
| **Validation** | `validate-pdfa`, `check-pdfua` |
| **Inspection & Automation** | `inspect`, `recipes` |

---

## 7. Engines & On-Demand Components

### Built-in / Bundled Engines
- **`pdfium` (`crates/engines/pdfium`)**: Page rendering, thumbnails, text/character layout extraction, image export.
- **`qpdf` (`crates/engines/qpdf`)**: Lossless structural rewriting, merging, splitting, encryption (`--copy-encryption`), decryption, compression/object streams, repair, linearization.
- **`lopdf-ops` (`crates/engines/lopdf-ops`)**: Content-stream operations, stamping (page numbers, headers/footers, Bates, watermarks), AcroForm reading/writing, annotations, redaction, PDF/A normalization.
- **`raster` (`crates/engines/raster`)**: Image decoding/encoding (PNG, JPEG, TIFF, HEIC, EXIF orientation), deskew, scan cleanup, visual diffing for `compare`.
- **`export` (`crates/engines/export`)**: Pure layout analysis (reading order, headings, tables, lists) and Open XML writers for Word (`.docx`), PowerPoint (`.pptx`), Excel (`.xlsx`/`.csv`), Markdown, and HTML.
- **`sign-cms` (`crates/engines/sign-cms`)**: In-house PAdES (`ETSI.CAdES.detached`) CMS signing and verification supporting PFX/P12 and Windows Certificate Store (CNG/smart cards), B-B through B-LTA levels.
- **`html-webview2` (`crates/engines/html-webview2`)**: Headless Microsoft Edge WebView2 / Edge printing for `html-to-pdf`.
- **`office-msoffice` (`crates/engines/office-msoffice`)**: Local Microsoft Office COM automation fallback for Office-to-PDF when installed.

### On-Demand Components (`ComponentManager`)
Large or specialized runtimes are kept out of the base installer and downloaded on demand with **minisign** signature + **SHA-256** verification (or imported offline via `.qwpkg`):
- **Tesseract + `tessdata-<code>`** (`crates/engines/ocr-tesseract`): Searchable PDFs and OCR text extraction.
- **veraPDF** (`crates/engines/pdfa-verapdf`): PDF/A conformance validation and PDF/UA accessibility checks.
- **llama.cpp + GGUF models** (`crates/engines/ai-llamacpp`): Local AI server over loopback (or user-configured local Ollama).
- **LibreOffice** (`crates/engines/office-libreoffice`): Cross-tool Office-to-PDF conversion.
- **Ghostscript (`gs-plugin`)**: Strictly opt-in (`agpl-ghostscript` Cargo feature), run only as a separate process.

---

## 8. Desktop UI (`apps/desktop/ui`)

### Tech Stack & Styling
- **Framework**: Svelte 5 (runes `$state`, `$derived`, `$props`), Vite 8, TypeScript 6.
- **Internationalization**: `intl-messageformat` backed by `src/lib/i18n/en.json` (`t(...)` and `tDynamic(...)`), locale-aware number/byte formatting (`src/lib/format.ts`).
- **Theme ("Ink and Paper")**: `src/lib/design/tokens.css` provides `light` (default white & red), `dark`, and `system` themes. Visual lint (`scripts/visual-lint.mjs`) bans raw hex colors outside `tokens.css`, `box-shadow`, gradients, inline `style="..."` (for strict CSP `style-src 'self'`), `border-radius > 4px`, U+2014 em dashes, and physical CSS directions (`margin-left`, `text-align: left`, etc. in favor of logical properties).

### Key UI Modules
- **App Shell (`src/app/`)**: `App.svelte`, `Shell.svelte`, `Header.svelte`, `Nav.svelte` (searchable tool categories), `Workspace.svelte`, `RightPanel.svelte` (Inspect properties), `StatusBar.svelte` (live job progress, ready/saved output counts).
- **Queue & Results (`src/lib/features/queue/`, `src/lib/stores/`)**: `files.svelte.ts`, `jobs.svelte.ts`, `options.svelte.ts`, `settings.svelte.ts`, `RunBar.svelte`, `Completion.svelte`, `ResultsList.svelte`, `results.ts`.
- **Dynamic Forms (`src/lib/forms/`)**: `SchemaForm.svelte` automatically builds controls (ranges, selects, passwords, permissions, color pickers, regions, row lists) from each tool's JSON Schema.
- **Interactive Page Editor (`src/lib/features/editor/`)**: Shared canvas/overlay workspace for `edit-pdf`, `annotate`, `fill-sign`, `sign-pdf`, `create-forms`, and `redact` match previews, with undo/redo and keyboard navigation.
- **Recipes (`src/lib/features/recipes/`)**: Visual multi-step pipeline builder validating tool role ordering (`source-first`, `middle`, `last-only`), folder/recursive batching, JSON import/export, and staged Download controls.
- **Settings & Windows Integration (`src/lib/features/settings/`)**: Theme, recent files toggle, `auto_download` toggle, Explorer right-click menu configurator (up to 5 pinned tools + "Open with Quirewise"), and on-demand Component Manager.
- **Browser Dev Mode (`src/dev/mockTauri.ts`)**: Simulates Tauri IPC (`run_batch`, `download_outputs`, `get_settings`, thumbnails, inspection) when running `pnpm -C apps/desktop/ui dev` in a standard browser.

---

## 9. Headless CLI (`qw`)

`crates/cli` compiles to `qw.exe` and provides scriptable headless access:
- `qw version` / `qw tools list` / `qw schema`: Inspect version, tool registry, and IPC JSON Schema.
- `qw ranges <expr> --pages <n>`: Validate page range syntax (`1,3,5-8,last`).
- `qw name ...`: Preview `OutputNamingPattern` tokens (`{filename}`, `{tool}`, `{n}`, `{page}`, `{pages}`, `{text}`, `{bookmark}`).
- `qw run <tool> <files...> [--options <json> | --options-file <path>] [--out <dir>] [--password-stdin]`: Execute any registered tool through the worker (`--options-file` avoids leaking secrets in process arguments).
- `qw recipe <recipe.json> [files...] [--folder <dir> --recursive] [--out <dir>]`: Execute an exported recipe JSON.
- `qw inspect <path>` / `qw thumbnail <path> --out <png>` / `qw certificates`: Query PDFs and Windows certificates.
- `qw components ...`: List, install, import, and remove on-demand components.

---

## 10. Settings, Persistence & Windows Features

- **Settings (`SettingsStore`)**: Versioned JSON (`version: 2`, migrated automatically from v0/v1) storing `theme`, `remember_recent_files`, `auto_download`, and `explorer_tools`.
- **Signature Store**: Saved drawn/typed/image signatures sealed at rest using **Windows DPAPI**.
- **Explorer Context Menu (`crates/infrastructure/src/explorer.rs`)**: Registers/removes a HKCU-only `reg.exe` context menu entry for `.pdf` files with up to 5 chosen tools and forwards second-instance launches (`quirewise.exe --tool <id> -- <files>`) to the running window via `tauri-plugin-single-instance`.

---

## 11. Development, Testing, Fuzzing & Release Pipeline

### Common Developer Commands (PowerShell)
```powershell
# 1. Fetch pinned native binaries into vendor/ (pdfium, qpdf, etc.)
powershell -ExecutionPolicy Bypass -File scripts/fetch/fetch-pdfium.ps1
powershell -ExecutionPolicy Bypass -File scripts/fetch/fetch-qpdf.ps1

# 2. Install UI dependencies & regenerate TypeScript IPC types after Rust DTO changes
pnpm -C apps/desktop/ui install --frozen-lockfile
pnpm -C apps/desktop/ui gen:types

# 3. Rust checks & full workspace test suite
cargo fmt --all --check
powershell -ExecutionPolicy Bypass -File scripts/checks/check-deps.ps1
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# 4. UI typecheck, ESLint + visual lint, Vitest + axe + contrast, and Vite build
pnpm -C apps/desktop/ui check
pnpm -C apps/desktop/ui lint
pnpm -C apps/desktop/ui test
pnpm -C apps/desktop/ui build

# 5. Cross-check ARM64 build
cargo check --target aarch64-pc-windows-msvc -p quirewise-desktop -p quirewise-worker
```

### Fuzzing & Packaging
- **Fuzz targets (`fuzz/fuzz_targets/`)**: `component_manifest`, `naming_pattern`, `options_json`, `page_range`, `pdf_load` (run via `.github/workflows/fuzz.yml`).
- **Installers & Portable Build**:
  - `scripts/package/stage-installer.ps1`: Stages worker and native PDF engines for bundling (`tauri.bundle.conf.json`).
  - `build-msi.ps1`: Builds the Windows `.msi` installer.
  - `scripts/package/make-portable.ps1`: Packages a portable `.zip` distribution.
  - `scripts/release/sign.ps1` & `sbom.ps1`: Signs release binaries/installers and generates SBOM artifacts.
