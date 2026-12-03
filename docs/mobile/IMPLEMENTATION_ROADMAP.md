# Quirewise Android - Implementation Roadmap

1. **Phase 0 - Analysis & Baseline (Done)**: Host toolchain verification, `aarch64-linux-android` workspace cross-check, full desktop regression check, `docs/mobile/` design & feature parity baseline.
2. **Phase 1 - Vertical Slice (Current)**:
   - Update `scripts/native-pins.json` & add `scripts/android/fetch-pdfium.ps1`, `build-rust.ps1`, `gen-bridge.ps1`.
   - Implement portable `PdfiumWriter` (in `crates/engines/pdfium`), `LopdfSecurity` / `LopdfPackager` (in `crates/engines/lopdf-ops`).
   - Create `crates/platform-android` (`AndroidPaths`, `AndroidFileStore`, `AndroidKeystoreVault`, `AndroidComponentManager`, `AndroidHttpClient`) + `crates/mobile-bridge` (FRB 2.13.0 + isolated worker JNI entrypoints).
   - Update `scripts/checks/check-deps.ps1` and root `Cargo.toml` cleanly without breaking desktop.
   - Scaffold `apps/mobile` (Material 3 Ink and Paper design system, Riverpod, GoRouter, Drift DB, Kotlin `PdfWorkerService` with `android:isolatedProcess="true"` + AIDL + SAF + Keystore).
   - Verify end-to-end vertical slice on `Pixel_10` 16 KB AVD: pick PDF -> inspect -> render pages -> Merge / Rotate -> verify output -> Save to Downloads / Share -> verify desktop regression suite still 100% green.
3. **Phase 2 - Core PDF Toolkit**: Wire all 15+ core PDFium + lopdf + raster tools (`Split*`, `Organize`, `Extract`, `Remove`, `Compress`, `Repair`, `ImagesToPdf`, `PdfToImages`, `Watermark`, `PageNumbers`, `EditMetadata`, `Protect`, `Unlock`, `Flatten`), dedicated PDF Viewer (zoom, search, bookmarks, virtualized thumbnails), Document Library, Jobs queue/recovery, Settings.
4. **Phase 3 - Advanced Productivity**: CameraX Document Scanner + local deskew/perspective, NDK `libtesseract.so` OCR + component pack downloads, Touch PDF Editor (page rearrange, crop, annotate, signature draw/place, form fill, permanent redaction canvas), `Compare`, `Sanitize`, Recipe builder & runner.
5. **Phase 4 - Local AI & Advanced Security**: NDK `libllama.so` + GGUF model download manager (`SmartSplit`, `AiSummarizer`, `TranslatePdf` with RAM guard), Digital Signing CMS (`PFX/P12`) + Signature Verification UI, optional BiometricPrompt lock.
6. **Phase 5 - Extended Parity**: Pure-Rust `PdfToWord` / `PdfToPowerpoint` / `PdfToExcel` / `PdfToMarkdown` / `PdfToHtml`, Android `WebView` `HtmlToPdf` with network/LFI blocks, explicit honest UI availability gates for blocked desktop-only tools.
7. **Phase 6 - Production Hardening**: End-to-end Android security audit verification, Airplane-mode tests, 16 KB ELF alignment check, stress/leak testing, signed/unsigned APK + AAB release pipeline, GitHub Actions CI, Play Store Data Safety & compliance review.
