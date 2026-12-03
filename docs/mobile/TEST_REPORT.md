# Quirewise Android - Phase 6 Test Report

**Audit Date:** 2026-12-03
**Scope:** Full Rust workspace (Windows desktop + Android shared core + Android worker/platform crates), Desktop UI regression suite, Flutter mobile suite, R8 Release APK/AAB packaging checks, and live 16 KB Android 16 emulator verification.

---

## 1. Automated Test Suites Summary

All suites below were executed **after** the final source code edits in `crates/engines/raster`, `crates/application`, `crates/mobile-bridge`, and `apps/mobile/android`.

| Layer / Suite | Command | Result | Coverage / Notes |
| --- | --- | --- | --- |
| Workspace Layer Boundaries | `powershell -ExecutionPolicy Bypass -File scripts/checks/check-deps.ps1` | **PASS** | `check-deps: layer boundaries OK` |
| Rust Formatting | `cargo fmt --all -- --check` | **PASS** | Exit code `0` across all 20 crates |
| Rust Static Lints | `cargo clippy --workspace --all-targets --locked -- -D warnings` | **PASS** | Exit code `0`, `0` warnings (`unwrap_used` / `expect_used` denied) |
| Rust Full Workspace Tests | `cargo test --workspace --locked` | **PASS** | **`1345 passed, 0 failed, 0 ignored`** across **`64` test targets** |
| Android Engine Slice Tests | Included above (`quirewise-engine-raster`, `quirewise-mobile-bridge`) | **PASS** | `47 passed` in `quirewise-engine-raster`; `9 passed` in `quirewise-mobile-bridge` |
| Flutter Static Analysis | `flutter analyze` (`apps/mobile`) | **PASS** | `No issues found! (ran in 83.3s)` |
| Flutter Unit & Widget Tests | `flutter test` (`apps/mobile/test/widget_test.dart`) | **PASS** | **`6 passed, 0 failed`** |
| Desktop UI Regression | `pnpm check`, `pnpm lint`, `pnpm test --pool=forks --maxWorkers=1` (`apps/desktop/ui`) | **PASS** | `svelte-check`: `0 errors, 0 warnings`; `visual-lint: clean`; Vitest: **`25 files, 182 tests passed`** |
| Dependency License / Advisory CLI | `Get-Command cargo-deny` | **NOT INSTALLED** | `cargo-deny` binary not installed on host; skipped locally |

---

## 2. Highlighted Mobile & Isolated Worker Tests

- `quirewise_mobile_bridge::availability::tests::covers_every_tool_without_gaps`: Verifies every `ToolId` across all 68 tools has an explicit Android availability mapping.
- `quirewise_mobile_bridge::api::tests::list_tools_and_classify_work_without_loading_pdfium`: Confirms main UI isolate lists all 68 tools and validates inputs without ever dynamically loading `libpdfium.so`.
- `quirewise_mobile_bridge::vfs_isolated::tests::isolated_vfs_executes_inspect_render_and_merge_without_disk_io`: Proves PDF reading, rendering, and merging execute entirely inside `/__qw_isolated__` without filesystem writes.
- `quirewise_mobile_bridge::worker_runtime::tests::isolated_vfs_compress_grayscale_and_redact_roundtrip`: Regression test added in Phase 6 after discovering `RasterConverter` (`compress.rs`, `pages.rs`) bypassed `application::vfs`; verifies `Compress` and `Redact` end-to-end inside `IsolatedVfs`.
- `quirewise_mobile_bridge::worker_runtime::tests::phase3_phase5_parity_tools_and_canvas_json_payloads_work`: Verifies Flutter `CanvasEditorScreen` JSON payloads (`Annotate` freehand/highlight/note, `Redact`) plus extended exports (`Word .docx`, `Markdown .md`, `HTML .html`, `Text .txt`).
- `apps/mobile/test/widget_test.dart`: Verifies `InkPaperTheme` styling constants, `InspectReport` parsing/formatting, onboarding -> offline workspace flow, MIME type mappings, multi-step Recipes Studio execution, and Android `html-to-pdf` routing without WebView2 desktop failure.

---

## 3. Live Emulator Verification (`Pixel_10`, `sdk_gphone16k_x86_64`, API 36, 16 KB Page Size)

Tested live on `emulator-5554` (`getconf PAGE_SIZE` = `16384`) using signed-config R8-minified **`app-release.apk`**:

1. **Cold Start & Navigation**:
   - `am start -S -W in.struzon.quirewise/com.quirewise.mobile.MainActivity`: `Status: ok`, `LaunchState: COLD`, `TotalTime: 6020` ms (`WaitTime: 6060` ms) on warm cache post-install (`11077`-`13376` ms on fresh install cold launches).
   - Tools screen displayed `Ready on Android (57)` out of `68` capabilities.
2. **HTML to PDF (Offline WebView + Isolated Worker Verify)**:
   - Selected `invoice.html` (`137 B`) via DocumentsUI SAF (`ACTION_OPEN_DOCUMENT`).
   - Rendered offline in attached JS-disabled/network-blocked WebView (`SafBridgePlugin.kt`), verified via `PdfWorkerService` (`u0_i9001`), staged as `invoice (pdf) (2).pdf` (`18.3 KB | 1 page`).
   - Saved non-destructively to `/sdcard/Download/Quirewise/invoice (pdf) (2).pdf` (`18,742 B`).
   - Opened in PDFium Viewer: confirmed `"Quirewise Offline HTML Test / Rendered safely without JavaScript or network access."` rendered on page 1 of 1.
3. **Compress PDF (`IsolatedVfs` + `RasterConverter` + `LopdfPackager`)**:
   - Pre-fix run on `invoice (pdf) (2).pdf` exposed `QW-PDF-DAMAGED` due to non-VFS `Document::load_with_options` in `crates/engines/raster/src/compress.rs`.
   - Post-fix Release APK run produced `invoice (pdf) (2) (compressed).pdf` (`18.2 KB | 1 page`), saved to `/sdcard/Download/Quirewise/invoice (pdf) (2) (compressed).pdf` (`18,605 B`).
4. **Merge & Rotate (End-to-End Prior Slice)**:
   - Merged `sample_a.pdf` (2 pages) + `sample_b.pdf` (3 pages) into `sample_a (merged) (2).pdf` (`2,364 B`, 5 pages), rotated into `sample_a (merged) (2) (rotated).pdf` (`2,523 B`, 5 pages, `792 x 612 pt (90 deg)`).
5. **Process Isolation & Crash Check**:
   - `ps -A` confirmed separate UID boundaries: UI process `u0_a232` (`in.struzon.quirewise`) vs isolated worker `u0_i9002` (`in.struzon.quirewise:com.quirewise.mobile.worker.PdfWorkerService`) vs WebView sandbox `u0_i9000`.
   - `logcat` audit showed **0** `FATAL EXCEPTION`, **0** `SIGSEGV`, and **0** `dlopen failed` errors.
