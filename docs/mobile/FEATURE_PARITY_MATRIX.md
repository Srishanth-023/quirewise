# Quirewise Android - Complete Feature Parity Matrix

> **Status note (2026-12-10):** the per-tool "Status" and "Phase" columns below are the original plan and are mostly out of date. The authoritative per-tool Android availability is `crates/mobile-bridge/src/availability.rs`. Only the `ocr` row has been corrected so far.

Every `ToolId` registered in `crates/application/src/tools/mod.rs` (68 tools) plus Inspection, Viewer, Editor, Scanner, Batch, and Recipes is tracked here honestly. No capability may be shown as usable in the UI unless its underlying Rust/native engine is compiled and functional.

**Status Legend:**
- `PHASE-1`: Target for initial end-to-end Android vertical slice (`Merge`, `Rotate`, `Inspect`, `Viewer` / render).
- `PHASE-2`: Core PDF toolkit enabled cleanly by `PdfiumWriter` + `LopdfOps` + `RasterConverter` + `LopdfSecurity`.
- `PHASE-3`: Advanced editing, scanning, OCR (bundled ML Kit, Latin script), comparison, redaction, recipes.
- `PHASE-4`: On-device AI (`libllama.so` + GGUF) and digital signing / verification UI workflows (`sign-cms`).
- `PHASE-5`: Pure-Rust OOXML/Markdown/HTML exports & Android WebView HTML printing.
- `REQUIRES-DATA`: Functional engine requires locally imported verified optional data (GGUF models). The app has no network permission.
- `BLOCKED-ENGINE`: Technically blocked on Android without desktop external engines (`libqpdf.so` for linearization, `LibreOffice`/`COM` for Office->PDF, `veraPDF` JVM for PDF/A validation).

## 1. Full 68-Tool Parity Matrix

| # | `ToolId` | Group | Desktop Engine | Android Engine / Adaptation | Current Impl Status | Target Phase | Priority |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | `merge` | Organize | PDFium + qpdf | PDFium (`PdfiumWriter`) + `RasterConverter` | Planned (Engine porting) | Phase 1 | P0 |
| 2 | `alternate-mix` | Organize | qpdf | `PdfiumWriter` | Planned | Phase 2 | P1 |
| 3 | `organize` | Organize | qpdf | `PdfiumWriter` | Planned | Phase 2 | P0 |
| 4 | `split-ranges` | Organize | qpdf | `PdfiumWriter` | Planned | Phase 2 | P0 |
| 5 | `split-every-n` | Organize | qpdf | `PdfiumWriter` | Planned | Phase 2 | P1 |
| 6 | `extract-pages` | Organize | qpdf | `PdfiumWriter` | Planned | Phase 2 | P0 |
| 7 | `remove-pages` | Organize | qpdf | `PdfiumWriter` | Planned | Phase 2 | P0 |
| 8 | `split-by-bookmarks` | Organize | PDFium + qpdf | `PdfiumEngine` + `PdfiumWriter` | Planned | Phase 2 | P2 |
| 9 | `split-in-half` | Organize | PDFium + qpdf + lopdf | `PdfiumEngine` + `LopdfEditor` | Planned | Phase 2 | P2 |
| 10 | `split-by-size` | Organize | qpdf | `PdfiumWriter` | Planned | Phase 2 | P2 |
| 11 | `split-by-text` | Organize | PDFium + qpdf | `PdfiumEngine` + `PdfiumWriter` | Planned | Phase 2 | P2 |
| 12 | `insert-pages` | Organize | PDFium + qpdf | `PdfiumEngine` + `PdfiumWriter` | Planned | Phase 2 | P1 |
| 13 | `compress` | Optimize | Raster + qpdf + lopdf | `RasterConverter` + `LopdfPackager` (`LopdfSecurity` unlock) | Planned (No linearization without `libqpdf`) | Phase 2 | P0 |
| 14 | `repair` | Optimize | qpdf + PDFium | `PdfiumEngine::repair` | Planned | Phase 2 | P1 |
| 15 | `linearize` | Optimize | qpdf (`--linearize`) | Technically Blocked (requires NDK `libqpdf.so`) | Blocked (Honest gap) | Phase 5+ | P2 |
| 16 | `ocr` | Optimize | Tesseract CLI + PDFium + lopdf | Bundled ML Kit recognizer (Latin script) + PDFium + lopdf; images accepted | Implemented (confidence unknown) | Done | P1 |
| 17 | `deskew` | Optimize | Raster + PDFium + lopdf | Pure-Rust `RasterConverter` + `PdfiumEngine` + `LopdfEditor` | Planned | Phase 3 | P1 |
| 18 | `images-to-pdf` | ConvertToPdf | Raster | `RasterConverter` (HEIC via Android decoder) | Planned | Phase 2 | P0 |
| 19 | `tiff-to-pdf` | ConvertToPdf | Raster | `RasterConverter` | Planned | Phase 2 | P2 |
| 20 | `word-to-pdf` | ConvertToPdf | MS Office COM / LibreOffice | Technically Blocked (no Android Word/LibreOffice runtime) | Blocked (Honest gap) | N/A | P3 |
| 21 | `powerpoint-to-pdf` | ConvertToPdf | MS Office COM / LibreOffice | Technically Blocked | Blocked (Honest gap) | N/A | P3 |
| 22 | `excel-to-pdf` | ConvertToPdf | MS Office COM / LibreOffice | Technically Blocked | Blocked (Honest gap) | N/A | P3 |
| 23 | `html-to-pdf` | ConvertToPdf | Edge WebView2 CDP | Android `WebView` + `PrintDocumentAdapter` | Planned | Phase 5 | P2 |
| 24 | `scan-to-pdf` | ConvertToPdf | Raster (+ optional OCR) | CameraX capture + `RasterConverter` (OCR optional) | Planned | Phase 3 | P0 |
| 25 | `pdf-to-images` | ConvertFromPdf | PDFium + Raster | `PdfiumEngine` + `RasterConverter` | Planned | Phase 2 | P0 |
| 26 | `extract-images` | ConvertFromPdf | lopdf-ops + Raster | `LopdfImages` + `RasterConverter` | Planned | Phase 2 | P1 |
| 27 | `pdf-to-text` | ConvertFromPdf | PDFium | `PdfiumEngine` | Planned | Phase 2 | P1 |
| 28 | `pdf-to-tiff` | ConvertFromPdf | PDFium + Raster | `PdfiumEngine` + `RasterConverter` | Planned | Phase 5 | P2 |
| 29 | `pdf-to-word` | ConvertFromPdf | PDFium + Export | `PdfiumEngine` + `OfficeWriter` | Planned | Phase 5 | P1 |
| 30 | `pdf-to-powerpoint` | ConvertFromPdf | PDFium + Export | `PdfiumEngine` + `OfficeWriter` | Planned | Phase 5 | P2 |
| 31 | `pdf-to-excel` | ConvertFromPdf | PDFium + Export | `PdfiumEngine` + `OfficeWriter` | Planned | Phase 5 | P1 |
| 32 | `pdf-to-markdown` | ConvertFromPdf | PDFium + lopdf + Raster | `PdfiumEngine` + Pure Rust | Planned | Phase 5 | P1 |
| 33 | `pdf-to-html` | ConvertFromPdf | PDFium + lopdf + Raster | `PdfiumEngine` + Pure Rust | Planned | Phase 5 | P1 |
| 34 | `pdf-to-pdfa` | ConvertFromPdf | `LopdfPdfa` + `veraPDF` (JVM) | Technically Blocked (requires `veraPDF` conformance check) | Blocked (Honest gap) | Phase 5+ | P3 |
| 35 | `rotate` | Edit | qpdf | `PdfiumWriter::rotate` | Planned | Phase 1 | P0 |
| 36 | `crop` | Edit | PDFium + lopdf | `LopdfEditor` + `PdfiumEngine` | Planned | Phase 2 | P0 |
| 37 | `resize` | Edit | PDFium + lopdf | `LopdfEditor` | Planned | Phase 2 | P1 |
| 38 | `flip` | Edit | lopdf | `LopdfEditor` | Planned | Phase 2 | P2 |
| 39 | `n-up` | Edit | lopdf | `LopdfEditor` | Planned | Phase 2 | P2 |
| 40 | `grayscale` | Edit | Raster + lopdf | `RasterConverter` + `LopdfEditor` | Planned | Phase 2 | P1 |
| 41 | `page-numbers` | Edit | lopdf | `LopdfEditor` | Planned | Phase 2 | P1 |
| 42 | `header-footer` | Edit | lopdf | `LopdfEditor` | Planned | Phase 2 | P2 |
| 43 | `bates` | Edit | lopdf | `LopdfEditor` | Planned | Phase 2 | P2 |
| 44 | `watermark` | Edit | lopdf | `LopdfEditor` | Planned | Phase 2 | P0 |
| 45 | `bookmarks` | Edit | PDFium + lopdf | `PdfiumEngine` + `LopdfEditor` | Planned | Phase 2 | P1 |
| 46 | `rename-by-content` | Edit | PDFium | `PdfiumEngine` | Planned | Phase 5 | P2 |
| 47 | `attachments` | Edit | lopdf | `LopdfAttachments` + `LopdfEditor` | Planned | Phase 5 | P2 |
| 48 | `page-labels` | Edit | lopdf | `LopdfEditor` | Planned | Phase 5 | P2 |
| 49 | `edit-metadata` | Edit | lopdf | `LopdfEditor` | Planned | Phase 2 | P0 |
| 50 | `remove-annotations` | Edit | lopdf | `LopdfEditor` | Planned | Phase 2 | P1 |
| 51 | `edit-pdf` | Edit | PDFium + lopdf + System fonts | `PdfiumEngine` + `LopdfEditor` + Android `/system/fonts` | Planned | Phase 3 | P0 |
| 52 | `annotate` | Edit | lopdf | `LopdfEditor` | Planned | Phase 3 | P0 |
| 53 | `fill-sign` | Forms | PDFium + lopdf | `PdfiumEngine` + `LopdfForms` + `LopdfEditor` | Planned | Phase 3 | P0 |
| 54 | `sign-pdf` | Forms | lopdf | `LopdfEditor` | Planned | Phase 3 | P0 |
| 55 | `create-forms` | Forms | PDFium + lopdf | `PdfiumEngine` + `LopdfEditor` | Planned | Phase 3 | P1 |
| 56 | `flatten` | Forms | PDFium | `PdfiumEngine` (`FormFlattener`) | Planned | Phase 2 | P1 |
| 57 | `protect` | Security | qpdf (`--encrypt`) | `LopdfSecurity` (`lopdf` V5/R6 AES-256) | Planned | Phase 2 | P0 |
| 58 | `unlock` | Security | qpdf (`--decrypt`) | `LopdfSecurity` (`lopdf::Document::decrypt`) | Planned | Phase 2 | P0 |
| 59 | `sanitize` | Security | lopdf + qpdf | `LopdfEditor` + `LopdfPackager` | Planned | Phase 3 | P0 |
| 60 | `redact` | Security | PDFium + lopdf + Raster | `LopdfEditor` + `PdfiumEngine` + `RasterConverter` | Planned | Phase 3 | P0 |
| 61 | `compare` | Security | PDFium + Raster | `PdfiumEngine` + `RasterConverter` | Planned | Phase 3 | P1 |
| 62 | `digital-sign` | Security | `sign-cms` + PFX (+ Win CNG) | `sign-cms` PFX/PKCS#12 + Android CA / optional network TSA | Planned | Phase 4 | P1 |
| 63 | `verify-signatures` | Security | `sign-cms` + Win/TLS certs | `sign-cms` + Android trust + consent OCSP/CRL | Planned | Phase 4 | P1 |
| 64 | `smart-split` | Intelligence | PDFium + `ai-llamacpp` | `PdfiumEngine` + NDK `libllama.so` + GGUF | Planned (`REQUIRES-DATA`) | Phase 4 | P1 |
| 65 | `ai-summarizer` | Intelligence | PDFium + `ai-llamacpp` | `PdfiumEngine` + NDK `libllama.so` + GGUF | Planned (`REQUIRES-DATA`) | Phase 4 | P1 |
| 66 | `translate-pdf` | Intelligence | PDFium + `ai-llamacpp` | `PdfiumEngine` + NDK `libllama.so` + GGUF | Planned (`REQUIRES-DATA`) | Phase 4 | P1 |
| 67 | `validate-pdfa` | Validation | `veraPDF` (JVM) | Technically Blocked (requires `veraPDF` engine) | Blocked (Honest gap) | N/A | P3 |
| 68 | `check-pdfua` | Validation | `veraPDF` (JVM) | Technically Blocked (requires `veraPDF` engine) | Blocked (Honest gap) | N/A | P3 |
