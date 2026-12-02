# Quirewise Functional Test and Coverage Report

**Audit Date:** 2026-12-02
**Final Post-Fix Verification Command:** `cargo test --workspace --locked` + `pnpm -C apps/desktop/ui test` + `pnpm -C apps/desktop/ui check` + `pnpm -C apps/desktop/ui lint` + `pnpm -C apps/desktop/ui build`

---

## 1. Execution Summary

| Layer / Runner | Suites | Passed | Failed | Ignored | Outcome |
| --- | --- | --- | --- | --- | --- |
| Rust Workspace (`cargo test --workspace --locked`) | 60 (38 non-empty + 22 empty doc-test/bin suites) | **1,323** | **0** | **0** | **PASS** |
| Frontend Unit & UI Tests (`vitest run`) | 25 files | **182** | **0** | **0** | **PASS** |
| **Total Verified Automated Tests** | **85** | **1,505** | **0** | **0** | **PASS** |

*Note on Baseline Delta*: Baseline workspace test run before fixes passed **1,314** Rust tests (0 failed, 0 ignored) + **182** UI tests. Nine new security and resilience regression tests were added and passed in the final post-fix run, bringing Rust tests to **1,323**.

---

## 2. Per-Crate / Per-Suite Breakdown (Observed from Final `cargo test --workspace --locked`)

| Crate / Integration Suite | Passed | Key Coverage Focus |
| --- | --- | --- |
| `quirewise-domain` (unit) | 263 | Page ranges, naming patterns, layouts, options validation, errors, **component version traversal (`regression_*`)** |
| `quirewise-application` (unit) | 218 | ToolRegistry (68/68 tools + JSON schemas), batch runner, recipes, IPC framing, DTOs, inspection |
| `quirewise-engine-lopdf-ops` (unit) | 167 | Structure, encryption, sanitization, redaction, forms, **object-limit & cyclic PDF (`regression_*`)** |
| `quirewise-engine-sign-cms` (unit) | 109 | X.509 parsing, PFX/CMS signing, timestamps, CRL, **OCSP delegated EKU validation (`regression_*`)** |
| `quirewise-infrastructure` (unit) | 90 | Atomic file store, DPAPI, explorer menu (`reg.exe`), **SSRF & redirect blocking, zip ADS/partial (`regression_*`)** |
| `quirewise-engine-raster` (unit) | 47 | Render-to-image, optimization, deskew, HEIC container checks, scan clean |
| `quirewise-engine-pdfium` (unit) | 38 | PDFium native page counts, geometry, thumbnails, rotated text extraction |
| `quirewise-worker` `edit.rs` | 42 | Stamp, watermark, headers/footers, Bates, crop, resize, flip, n-up, grayscale, attachments, bookmarks, labels |
| `quirewise-worker` `optimize.rs` | 29 | Compress presets, repair, linearize, metadata, flatten, protect/unlock, sanitize |
| `quirewise-engine-qpdf` (unit) | 28 | Encryption flags, linearization, repair via `qpdf.exe` |
| `quirewise-worker` `organize.rs` | 25 | Merge, alternate mix, visual organize, split variants (ranges, size, bookmarks, text, half, every-N) |
| `quirewise-worker` `export.rs` | 21 | PDF to Word, PowerPoint, Excel, Markdown, HTML conversion fidelity |
| `quirewise-cli` (unit) | 17 | Argument parsing, schemas, dry-run/help/run contracts |
| `quirewise-engine-export` & `office-libreoffice` (unit) | 15 each | OOXML document generation and LibreOffice CLI detection/timeout |
| `quirewise-worker` `convert.rs` & `editor.rs` | 15 each | Images/TIFF <-> PDF, extract images/text, edit/annotate/fill-sign/create-forms |
| `quirewise-worker` `scan.rs` & `signing.rs` | 14 each | OCR/deskew/scan-to-PDF, digital signing PAdES B-B/B-T/B-LT/B-LTA + HTTP revocation |
| `quirewise-worker` `pdfa.rs` | 13 | VeraPDF conformance 1b/2b/3b + PDF/UA checks (real JVM test: ~40s) |
| `quirewise-engine-ai-llamacpp` (unit) | 12 | Endpoint loopback lock, streaming JSON answers, error redaction |
| `quirewise-engine-html-webview2` (unit) | 11 | Headless Edge printing, **URL policy & live iframe `file:///` block (`regression_*`)** |
| `quirewise-worker` (unit), `ai.rs`, `redact.rs` | 11 each | Worker protocol, AI prompts/redaction, true PDF content redaction |
| `quirewise-engine-office-msoffice` (unit) | 10 | Registry ProgID probe (`System32\reg.exe`), Office COM script invocation |
| `quirewise-engine-ocr-tesseract` & `worker/office.rs` | 9 each | Tesseract OCR execution, DOCX/PPTX/XLSX/HTML -> PDF end-to-end |
| `quirewise-engine-pdfa-verapdf`, `worker/cli_run.rs`, `compare.rs` | 7 each | VeraPDF CLI wrapper, `qw` CLI E2E, visual PDF comparison |
| `quirewise-test-support` (unit) | 6 | PDF fixture generators, DPI helpers |
| `quirewise-worker` `supervisor.rs` | 4 | Job Object self-confinement verification, crash/missing-worker handling |
| `quirewise-desktop`, `worker/ai_real.rs`, `session.rs` | 3 each | Tauri command helpers, real SmolLM2 model inference, persistent worker concurrency |
| `quirewise-worker` `perf.rs` & `recipes.rs` | 2 each | First thumbnail budget, 100-PDF merge budget, chained 3-step recipe & rollback |

---

## 3. Tool Surface Coverage & Untested Paths

`ToolRegistry` dynamically registers all **68 `ToolId` variants** (`crates/application/src/tools/mod.rs:132`). Notice user documentation mentions ~70 capabilities, corresponding to the **68 `ToolId` tools** plus interactive **Batch**, **Recipes**, **PDF Viewer**, and **Download/Export** workflows (`ToolId::TiffToPdf` and `ToolId::PdfToTiff` share row 68 in Appendix A).

### Explicitly Unexercised / `NOT TESTED` Functional Paths
1. **Desktop GUI Runtime E2E (Tauri WebView2 + Real Backend IPC)**: Vitest runs against mocked IPC (`vi.mock('../lib/ipc/client')`). Live end-to-end clicking through Tauri desktop window, native Windows file dialogs (`dialog:allow-open`), and Explorer right-click shell integration on a fresh user profile were `NOT TESTED` interactively.
2. **Physical WIA Scanner & Webcam Capture (`apps/desktop/src-tauri/src/commands/scan.rs`)**: Requires physical WIA/camera hardware (`NOT TESTED`).
3. **Live Online Component Registry Download**: `trust/components.pub` is empty and `DEFAULT_MANIFEST_URL` points to `components.invalid` (`NOT TESTED` against live HTTPS CDN; tested thoroughly with signed synthetic minisign mocks in `infrastructure/src/components.rs`).
4. **ARM64 Native Binary Execution**: Compiled cleanly with `cargo check --target aarch64-pc-windows-msvc`, **NOT TESTED** at runtime on ARM64 hardware (`open-questions.md` #103).
5. **External Optional Ghostscript (`agpl-ghostscript`)**: Optional feature disabled by default (`NOT TESTED` at runtime).
