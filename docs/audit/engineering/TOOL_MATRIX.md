# Complete 68-Tool Correctness & Cross-Platform Parity Matrix

Generated directly from `ToolId::ALL` (`crates/domain/src/tools/mod.rs`) and `availability_for` (`crates/mobile-bridge/src/availability.rs`).

| # | ToolId | Desktop Status | Android Status | Parity Classification | Verification Coverage |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | `Merge` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 2 | `AlternateMix` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 3 | `Organize` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 4 | `SplitRanges` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 5 | `SplitEveryN` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 6 | `ExtractPages` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 7 | `RemovePages` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 8 | `SplitByBookmarks` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 9 | `SplitInHalf` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 10 | `SplitBySize` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 11 | `SplitByText` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 12 | `Rotate` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 13 | `InsertPages` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 14 | `Compress` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 15 | `Repair` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 16 | `RemoveAnnotations` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 17 | `Flatten` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 18 | `EditMetadata` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 19 | `Protect` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 20 | `Unlock` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 21 | `Sanitize` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 22 | `Linearize` | Available / Component | Desktop Only | **DESKTOP ONLY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 23 | `PageNumbers` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 24 | `HeaderFooter` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 25 | `Bates` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 26 | `Watermark` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 27 | `Crop` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 28 | `Resize` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 29 | `Flip` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 30 | `NUp` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 31 | `Grayscale` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 32 | `Bookmarks` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 33 | `RenameByContent` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 34 | `Attachments` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 35 | `PageLabels` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 36 | `SmartSplit` | Component Required | On-Demand Data/Model | **COMPONENT REQUIRED** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 37 | `AiSummarizer` | Component Required | On-Demand Data/Model | **COMPONENT REQUIRED** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 38 | `TranslatePdf` | Component Required | On-Demand Data/Model | **COMPONENT REQUIRED** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 39 | `PdfToPdfa` | Available / Component | Desktop Only | **DESKTOP ONLY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 40 | `ValidatePdfa` | Available / Component | Desktop Only | **DESKTOP ONLY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 41 | `CheckPdfua` | Available / Component | Desktop Only | **DESKTOP ONLY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 42 | `DigitalSign` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 43 | `VerifySignatures` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 44 | `Compare` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 45 | `Redact` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 46 | `EditPdf` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 47 | `Annotate` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 48 | `FillSign` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 49 | `SignPdf` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 50 | `CreateForms` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 51 | `PdfToWord` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 52 | `PdfToPowerpoint` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 53 | `PdfToExcel` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 54 | `PdfToMarkdown` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 55 | `PdfToHtml` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 56 | `Ocr` | Component Required | On-Demand Data/Model | **COMPONENT REQUIRED** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 57 | `Deskew` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 58 | `ScanToPdf` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 59 | `WordToPdf` | Available / Component | Desktop Only | **DESKTOP ONLY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 60 | `PowerpointToPdf` | Available / Component | Desktop Only | **DESKTOP ONLY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 61 | `ExcelToPdf` | Available / Component | Desktop Only | **DESKTOP ONLY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 62 | `HtmlToPdf` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 63 | `ImagesToPdf` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 64 | `PdfToImages` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 65 | `ExtractImages` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 66 | `PdfToText` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 67 | `TiffToPdf` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
| 68 | `PdfToTiff` | Available | Available | **FULL PARITY** | Schema round-trip + Registry + Worker/Bridge unit/integration suites |
