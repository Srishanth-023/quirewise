# Quirewise Android - Mobile UI/UX Architecture

## 1. Navigation Topology

Instead of stuffing 68 tools into tabs, Quirewise Mobile organizes workflows cleanly across **4 Primary Destinations** (Bottom Navigation Bar on phones `< 600 dp`, Navigation Rail on tablets/foldables `>= 600 dp`):

1. **Home (`/home`)**: Hero editorial import strip ("Open PDF from Device", "Scan Document"), quick-action strip (Merge, Split, Rotate, Compress), recent documents (only when enabled in Privacy settings), active job card.
2. **Tools (`/tools`)**: Searchable `ToolRegistry` catalog grouped into the 9 desktop categories (`Organize`, `Optimize`, `ConvertToPdf`, `ConvertFromPdf`, `Edit`, `Forms`, `Security`, `Intelligence`, `Validation`), availability badges (`Ready`, `Needs Data`, `Blocked on Mobile`), category filter chips, favorites.
3. **Documents (`/documents`)**: Privacy-conscious managed history of recently opened/generated documents (never scans whole device), search/sort, quick preview, save-to-Downloads/SAF, and open-with-tool chaining.
4. **Jobs (`/jobs`)**: Live progress queue, active cancellations, retryable errors, staged results awaiting download/save/share.

Secondary Push / Modal Screens (accessible from Top App Bar or contextual actions):
- `/tool/:id`: Dedicated execution workspace (`ToolExecutionScreen`) supporting multi-file drag-to-reorder, thumbnail strip, schema-driven options form + specialized touch screens (`PdfEditorScreen`, `DocumentScannerScreen`), naming pattern, run/cancel, live determinate progress, staged result card with Save / Share / Chain actions.
- `/viewer`: Full-screen lazy PDFium viewer with continuous vertical scroll, pinch-to-zoom, page scrub bar, text search, outline/bookmarks drawer, document inspection sheet.
- `/editor`: Touch page organizer & PDF annotation/redaction canvas with undo/redo stack.
- `/recipes`: Automation chain builder compatible with desktop JSON recipes.
- `/components`: Verified optional data downloads (`tessdata`, GGUF AI models) showing storage size, license, SHA-256 verification status, cancel/remove controls.
- `/settings`: Theme (Light/Dark/System), Privacy (`remember_recent_files`, cache clear), Optional Biometric App Lock, Engine Diagnostics, Licenses, About.
- `/onboarding`: Skippable 3-step offline-first / privacy / core-tools tour (no account prompts).
