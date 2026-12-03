# Desktop vs Android Feature Parity Matrix (`ToolId::ALL` = 69)

Authoritative sources: `crates/application/src/tools/mod.rs` (`register_all`) and `crates/mobile-bridge/src/availability.rs` (`availability_for`).

| Category / Tool Set | Count | Desktop Status | Android Status | Parity Classification |
| :--- | :--- | :--- | :--- | :--- |
| **Core Organize, Layout, Stamp, Security, Forms, Editor, Export, Raster, CMS Sign/Verify** (55 tools) | 55 | Available (`pdfium`, `qpdf`, `lopdf-ops`, `raster`, `export`, `sign-cms`) | Available (`libpdfium.so`, `lopdf-ops`, `raster`, `export`, `sign-cms` inside isolated Android process) | **FULL PARITY** |
| **HTML to PDF** (`html-to-pdf`) | 1 | Available (`html-webview2`) | Available (`AndroidWebView` / `renderHtmlToPdf`) | **FULL PARITY** (platform-native WebView engines) |
| **OCR** (`ocr`) | 1 | Component Required (`ocr-tesseract` + tessdata) | On-Demand (`tessdata-eng` data pack in Settings) | **COMPONENT REQUIRED** |
| **Local AI** (`smart-split`, `ai-summarizer`, `translate-pdf`) | 3 | Component Required (`ai-llamacpp` + GGUF model) | On-Demand (`local-llm-gguf` local model) | **COMPONENT REQUIRED** |
| **Office to PDF** (`word-to-pdf`, `powerpoint-to-pdf`, `excel-to-pdf`) | 3 | Available (Windows MS Office COM or LibreOffice component) | Desktop Only (`DesktopOnly`) | **DESKTOP ONLY** (Platform Limitation) |
| **Fast Web View** (`linearize`) | 1 | Available (`qpdf` CLI sidecar) | Desktop Only (`DesktopOnly`) | **DESKTOP ONLY** (Platform Limitation) |
| **ISO Conformance** (`pdf-to-pdfa`, `validate-pdfa`, `check-pdfua`) | 3 | Component Required / Available (`verapdf`, Ghostscript opt-in) | Desktop Only (`DesktopOnly`) | **DESKTOP ONLY** (Platform Limitation) |
| **Interactive / Scan** (`scan-to-pdf`, `redact`, `edit-pdf`, `annotate`, `fill-sign`, `sign-pdf`, `create-forms`, `compare`, `organize`) | (included in 55 above) | Available (WIA/Camera + Svelte Editor/Organizer) | Available (Android CameraX/Picker + Touch Canvas) | **FULL PARITY** (platform-adapted UI) |

> Note: Prior to this audit, Android hardcoded `'split'` instead of `'split-ranges'` across `home_screen.dart`, `tools_screen.dart`, `viewer_screen.dart`, and `tool_execution_screen.dart`, breaking Quick Tools launch and options for `SplitRanges`. Fixed in **AUD-05**.
