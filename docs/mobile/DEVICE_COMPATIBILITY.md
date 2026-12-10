# Quirewise Android - Device & Platform Compatibility Report

**Audit Date:** 2026-12-03
**Package:** `in.struzon.quirewise` (`versionCode = 1`, `versionName = 0.1.0`)

---

## 1. SDK, ABI & Kernel Page-Size Compatibility

| Requirement | Configured Value | Verification Evidence |
| --- | --- | --- |
| Minimum Android API | API 26 (Android 8.0) | `aapt2 dump badging`: `minSdkVersion:'26'` |
| Target / Compile API | API 36 (Android 16) | `aapt2 dump badging`: `targetSdkVersion:'36'`, `compileSdkVersion:'36'` |
| Supported Native ABIs | `arm64-v8a`, `x86_64` | `aapt2 dump badging`: `native-code: 'arm64-v8a' 'x86_64'` |
| 32-bit Legacy ABIs (`armeabi-v7a`, `x86`) | Excluded intentionally | Filtered via `ndk.abiFilters` and `packaging.jniLibs.excludes` in `build.gradle.kts`; confirmed 0 32-bit `.so` entries in APK and AAB |
| 16 KB ELF Page Size Alignment | Required for Android 15+/16 Play compliance | `llvm-readelf -l` verified ALL `12` `.so` entries inside `app-release.apk` (`libapp.so` & `libflutter.so`: `0x10000`; `libpdfium.so`, `libquirewise_mobile_bridge.so`, `libdartjni.so`, `libdatastore_shared_counter.so`: `0x4000`) with `stored=True` and `extractNativeLibs="false"` |

---

## 2. Devices Observed & Test Coverage Matrix

| Target | Architecture & OS | Kernel Page Size | Verification Scope & Status |
| --- | --- | --- | --- |
| Android Emulator `Pixel_10` (`emulator-5554`, `sdk_gphone16k_x86_64`) | `x86_64`, Android 16 (API 36) | `16384` bytes (`getconf PAGE_SIZE`) | **VERIFIED LIVE**: Release & Debug APK installed, cold-launched, isolated UID worker (`u0_i9001` / `u0_i9002`) spawned, live SAF pick -> `Merge` / `Rotate` / `HTML to PDF` / `Compress` -> PDFium Viewer -> `Save to Downloads` (`MediaStore`), `meminfo`, and crash-free `logcat` verified |
| Physical Device (`10BEAY0E8X00393`, `vivo V2403`) | `arm64-v8a`, Android 16 (API 36) | `4096` bytes (`getconf PAGE_SIZE`) | **DETECTED VIA ADB ONLY (NOT EXECUTED LIVE)**: `arm64-v8a` native Rust + PDFium binaries compiled in release profile and verified `0x4000` / `0x10000` ELF alignment inside `app-release.apk`; APK was not installed or executed on user's physical handset during this session |

---

## 3. Feature Compatibility Breakdown (68 Tools in Shared `ToolRegistry`)

- **Ready on Android (`57` capabilities rendered on Tools screen)**:
  - Organization (`Merge`, `Organize`, `Split*`, `ExtractPages`, `RemovePages`), Optimization (`Compress`, `Repair`, `Grayscale`, `FlattenToImages`, `Rasterize`), Security & Signatures (`Protect`, `Unlock`, `Sanitize`, `Watermark`, `PageNumbers`, `DigitalSign`, `VerifySignatures`, `Inspect`), Touch Editing & Redaction (`EditPdf`, `Annotate`, `Redact`, `Metadata`, `Bookmarks`, `Attachments`, `Crop`), Scanning & Conversion (`ImagesToPdf`, `PdfToImages`, `CleanScans`, `Deskew`, `HtmlToPdf`, `PdfToWord`, `PdfToPowerpoint`, `PdfToExcel`, `PdfToMarkdown`, `PdfToHtml`, `PdfToText`), `Compare`, and Recipes.
- **On-Demand / Optional Asset Gated (`OnDemand`)**:
  - Local AI capabilities (require locally imported GGUF models + device RAM headroom). `Ocr` is bundled (ML Kit, Latin script) and needs no extra data.
- **Desktop-Only (`DesktopOnly`)**:
  - `word-to-pdf`, `powerpoint-to-pdf`, `excel-to-pdf` (MS Office COM / LibreOffice), `pdf-to-pdfa`, `validate-pdfa`, `check-pdfua` (veraPDF JVM), and `linearize` (`libqpdf.so`).
