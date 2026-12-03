# Quirewise Android - Requirements

## 1. Functional Requirements

- **Shared Tool Catalog**: Dynamically populate Android tool lists and option forms from `application::ToolRegistry` without duplicating business rules or PDF logic in Dart.
- **File & Storage Access (SAF)**: Open single and multiple PDFs/images via Android Storage Access Framework (`ACTION_OPEN_DOCUMENT` / `ACTION_OPEN_DOCUMENT_MULTIPLE`) and external `ACTION_VIEW` / `ACTION_SEND` intents without requesting `MANAGE_EXTERNAL_STORAGE`.
- **Safe Output Publication**: Stage and verify outputs in private temporary storage first, check structural integrity before publishing, save via user-selected SAF destination or Android MediaStore Downloads with collision-safe naming, and offer explicit system share actions.
- **Viewer & Editor**: Smooth lazy PDFium page rendering, bounded thumbnail cache, pinch-to-zoom, search, bookmarks, page organizer (drag-reorder, rotate, crop, delete), and touch annotation/signature/redaction coordinate mapping.
- **Scanner & OCR**: Explicit-permission CameraX / gallery capture, local perspective warp/cleanup, PDF generation, and optional verified Tesseract language packs.
- **Local AI**: Hardware-aware optional GGUF model download (Ed25519 minisign + SHA-256) with in-process / isolated llama.cpp inference for summarization, smart split, and translation.
- **Automation**: Mobile recipe builder and runner compatible with desktop JSON recipes (with explicit secret handling alignment).

## 2. Non-Functional & Privacy Invariants

1. **Zero Unauthorized Network I/O**: Core PDF workflows function cleanly in Airplane Mode. Network use requires explicit user action (component data download, opt-in certificate revocation/TSA checks, opt-in HTML URL mode).
2. **Non-Blocking UI**: Heavy Rust and PDFium calls never execute synchronously on the Flutter main/UI thread.
3. **Resilience & Cancellation**: Cooperative cancellation propagates from UI through Binder/FRB to `CancellationToken`; crashes in native PDF parsing inside the isolated worker recover cleanly without killing the UI process.
4. **WCAG 2.2 AA & Accessibility**: TalkBack semantics, 48 dp touch targets, dynamic text scaling, light/dark/system themes, and reduced-motion support.
