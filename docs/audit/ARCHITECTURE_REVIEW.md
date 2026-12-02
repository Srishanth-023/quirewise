# Quirewise Architecture Review

**Audit Date:** 2026-12-02
**Verification Gate:** `scripts/checks/check-deps.ps1` passed cleanly (`check-deps: layer boundaries OK`)

---

## 1. Layering and Boundary Integrity

Quirewise implements a strict Clean Architecture across 20 Cargo workspace crates:

```text
  [ apps/desktop/ui (Svelte 5) ]
               |  Tauri IPC (`invoke`, Event channel)
               v
  [ apps/desktop/src-tauri ] -----> [ crates/application ] -----> [ crates/domain ]
               |                            ^                            ^
               | (spawns Job-confined       | (implements ports)         | (pure types,
               |  worker over stdio IPC)    |                            |  validation, naming,
               v                            |                            |  error codes)
  [ crates/worker ] ------------------------+- [ crates/infrastructure ]-+
        |  (owns Engine wiring)
        v
  [ crates/engines/* (14 engine adapter crates) ] + [ crates/cli (`qw.exe`) ]
```

Verified Dependency Rules (`check-deps.ps1`):
- `domain` depends solely on `serde`, `schemars`, `thiserror` (zero I/O, zero async runtime, zero OS APIs).
- `application` depends solely on `domain` (defines 30+ port traits, `ToolRegistry`, `RunTool`, `QueryService`, `InspectDocument`, `Recipe`, `IpcTypes`).
- `infrastructure` implements persistence, DPAPI, logging, worker supervision, job queue, HTTP (`HttpWeb`), and components without importing any engine crate.
- `engines/*` depend only on `domain` and `application` (plus native/OS crates) and never import `infrastructure` or each other (`sign-cms`, `pdfium`, `qpdf`, `lopdf-ops`, `raster`, `html-webview2`, `ocr-tesseract`, `office-libreoffice`, `office-msoffice`, `export`, `pdfa-verapdf`, `ai-llamacpp`, `gs-plugin`).
- Single Tool Truth: `crates/application/src/tools/mod.rs::register_all` registers all **68 `ToolId` variants** (`every_known_tool_id_is_registered_with_matching_schema`), and `qw schema dtos` keeps Rust DTOs synchronized with `apps/desktop/ui/src/lib/ipc/generated.ts`.

---

## 2. Strengths Observed

1. **Isolated Unsafe Footprint**: `#![forbid(unsafe_code)]` spans desktop, domain, application, CLI, and 13 engines; only OS boundary adapters (`infrastructure/dpapi.rs`, `worker/job_object.rs`, `engines/sign-cms/store.rs`) use `#![allow(unsafe_code)]` cleanly with `// SAFETY:` comments.
2. **Unified Execution Semantics**: Both `qw.exe` CLI and `quirewise-worker.exe` call `build_services` -> `register_all`, guaranteeing identical tool behavior, safety checks, collision avoidance, and schema validation.
3. **Crash Resilience Over Out-of-Proc Isolation**: Heavy native C/C++ parsing (`pdfium.dll`, `qpdf30.dll`) occurs out-of-proc in `quirewise-worker.exe`, keeping a corrupted PDF crash from bringing down the Tauri desktop shell or losing UI batch progress (`WorkerSession` recovers with bounded error reporting).
4. **Non-Destructive Output Lifecycle**: Staging into scratch folders, validating outputs (`%PDF-`, page count, etc.), publishing atomically via hardlink/rename, and waiting for explicit user `Download` action (`auto_download: false` default) guarantees source files are never overwritten or polluted mid-run.

---

## 3. Architectural Weaknesses & Recommendations

1. **`SafetyLimits` Configuration Propagation Gap (`domain/limits.rs`, `worker/src/main.rs`)**:
   - `Settings` lets users customize limits, and `domain::limits::SafetyLimits` defines `max_input_size`, `max_pages`, `max_memory`, `max_cpu_seconds`, `max_objects`, and `max_decompression_ratio`.
   - `WorkerSupervisor` only passes `--max-memory-bytes` and `--max-cpu-seconds` as CLI flags; `worker/src/main.rs` instantiates `SafetyLimits::default()` for everything else (`max_pages`, `max_input_size` overrides from `settings.toml` do not reach the worker!). Moreover, `max_decompression_ratio` is unimplemented across all engines (`lopdf-ops` uses fixed `MAX_STREAM_EXPANSION = 256 MiB`, and `raster/src/compress.rs:104` calls unbounded `get_page_content`).
   - **Recommendation**: Serialize validated `SafetyLimits` over the worker startup handshake or CLI flags, wire `max_decompression_ratio` inside `lopdf-ops`/`raster`, and guard `compress.rs:104` with `get_page_content_with_limit`.
2. **Job Object vs. Security Sandbox Gap (`worker/src/job_object.rs`)**:
   - Job Objects enforce resource/UI containment, not privilege/filesystem isolation. Recommend evolving toward a two-tier worker architecture: an AppContainer / Low-Integrity restricted-token worker for pure-Rust + PDFium + qpdf tools, leaving COM/Edge helpers cleanly isolated.
3. **Component Installer Readiness (`infrastructure/src/components.rs`, `trust/components.pub`)**:
   - Component architecture (`minisign` + SHA-256 + `.qwpkg`) is well designed, but `trust/components.pub` is empty and `DEFAULT_MANIFEST_URL` points to `components.invalid`. Add manifest expiration (`expires_at`) and anti-rollback epoch (`manifest_seq`) to protect against replay attacks once live component hosting is enabled.
4. **HTML-to-PDF Profile Temp Location (`engines/html-webview2/src/lib.rs:137`)**:
   - While `worker/src/main.rs` now uses `AppPaths::temp_root` (fixing portable mode scratch isolation), `EdgePrinter::print` still creates `qw-edge-*` Chromium profiles in `std::env::temp_dir()`. Pass configured scratch root into `EdgePrinter` so portable runs leave zero artifacts in `%TEMP%`.
5. **Single-Engine Testability Dependency Injection (`worker/src/engine.rs`)**:
   - Cleaned up during audit via `build_services_with_deps`, cleanly decoupling `HttpWeb` overrides in integration harnesses.
6. **Multi-File Export Download UX Edge Case (`application/src/tools/export.rs`)**:
   - `PdfToHtml` / `PdfToMarkdown` with external (non-inline) images emit secondary image outputs alongside the `.html`/`.md` primary document; individual single-file download or filename collision renaming in Downloads breaks relative asset links unless downloaded together cleanly or bundled as a folder/zip (note: inline assets or single-file outputs work cleanly).
