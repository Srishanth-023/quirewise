# Quirewise Android - Known Limitations

1. **Blocked Desktop-Only Engines**:
   - `word-to-pdf`, `powerpoint-to-pdf`, `excel-to-pdf`: Require Windows COM (`MsOffice`) or Desktop `LibreOffice` (`soffice.exe`). Disabled cleanly in Android UI rather than simulating lossy conversions.
   - `pdf-to-pdfa`, `validate-pdfa`, `check-pdfua`: Require desktop `veraPDF` JVM validation. Disabled cleanly until an Android-compatible standards validator is available.
   - `linearize`: Requires `qpdf --linearize` (`libqpdf.so`). Disabled cleanly until `libqpdf.so` NDK C-API compilation is integrated; other core `PdfWriter`/`PdfSecurity` ops use `PdfiumEngine` + `lopdf`.
   - `agpl-ghostscript`: Permanently excluded for Play Store licensing compliance.
2. **Storage Provider Semantics**:
   - Android SAF cloud-backed providers (Google Drive, OneDrive) may sync data remotely when a user saves back to a cloud folder. Local-only processing guarantees apply cleanly to Quirewise's computation; output destination reflects user choice.
3. **Architecture Coverage**:
   - Production builds target 64-bit `arm64-v8a` (plus `x86_64` for emulators/Chromebooks). Legacy 32-bit `armeabi-v7a` is excluded initially until runtime memory testing confirms heavy PDFium + OCR stability within 32-bit virtual address caps.
