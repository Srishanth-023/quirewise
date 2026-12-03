# Quirewise Android - Security Audit & Hardening Report

**Audit Date:** 2026-12-03
**Target Artifact:** `apps/mobile/build/app/outputs/flutter-apk/app-release.apk` (`in.struzon.quirewise`, `targetSdk = 36`, `minSdk = 26`)

---

## 1. Security Invariants Verification Matrix

| Security Invariant | Mechanism Verified | Evidence |
| --- | --- | --- |
| **Untrusted PDF Process Isolation** | All PDF parsing, rasterization, rendering, encryption, redaction, and signing execute inside `PdfWorkerService` with `android:isolatedProcess="true"` and `android:exported="false"` | Live `ps -A` on Android 16 observed UI app as `u0_a232` and worker as separate ephemeral isolated UID `u0_i9001` / `u0_i9002`; main UI `ToolRegistry` uses `ToolDeps::unavailable()` without loading `libpdfium.so` |
| **Zero Direct Path Exposure to Worker** | Host inputs/outputs travel over Binder `ParcelFileDescriptor` (`AIDL` + `dup_raw_fd`) mounted inside `IsolatedVfs` (`/__qw_isolated__`) with position-independent `pread` and bounded memory streams (`MAX_VIRTUAL_MEMORY_BYTES = 512 MiB`) | Verified across `SafBridgePlugin`, `WorkerClient.kt`, `PdfWorkerService.kt`, `jni_worker.rs`, and `IsolatedVfs` unit tests (`9/9` passed) |
| **Network & Telemetry Elimination** | Zero analytics/ad SDKs; `AndroidManifest.xml` omits `INTERNET`; `AD_ID` stripped cleanly | `aapt2 dump permissions app-release.apk` lists ONLY `USE_BIOMETRIC`, `USE_FINGERPRINT`, and `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` |
| **Scoped Storage Least Privilege** | Zero `READ_EXTERNAL_STORAGE`, `WRITE_EXTERNAL_STORAGE`, or `MANAGE_EXTERNAL_STORAGE`; all user I/O flows through SAF (`ACTION_OPEN_DOCUMENT`, `ACTION_CREATE_DOCUMENT`) and `MediaStore.Downloads` | Verified in manifest & live Downloads/Quirewise outputs |
| **Offline HTML-to-PDF Confinement** | `SafBridgePlugin.renderHtmlOfflineToPdf` configures `javaScriptEnabled = false`, `allowFileAccess = false`, `allowContentAccess = false`, `domStorageEnabled = false`, `loadsImagesAutomatically = false`, overrides URL navigation (`shouldOverrideUrlLoading = true`), and stubs non-`about`/`data` subresources to empty `ByteArrayInputStream` before verifying output inside `PdfWorkerService` | Audited `SafBridgePlugin.kt` lines 622-657 and verified live on Release APK (`invoice.html` -> `18,742 B` PDF) |
| **Hardware Keystore Secret Sealing** | Sensitive config/secrets use Android Keystore `AES/GCM/NoPadding` (`256-bit`, random per-encryption IV prepended) via `SafBridgePlugin.sealWithKeystore` / `unsealWithKeystore` | Audited `SafBridgePlugin.kt` lines 516-553 |
| **FileProvider & Exported Surface Lock-down** | `PdfWorkerService` non-exported; `FileProvider` grants temporary `FLAG_GRANT_READ_URI_PERMISSION` / `FLAG_GRANT_WRITE_URI_PERMISSION` only on explicit Share, View, or Camera capture intents | Audited `AndroidManifest.xml` and `SafBridgePlugin.kt` lines 207-295 |
| **Static Pinning of Native PDFium** | `scripts/android/fetch-pdfium.ps1` verifies pinned SHA-256 digests (`chromium/8100`) and `build-rust.ps1` strips transitive `libpdfium_render-*.so` | Verified in `build-rust.ps1` and APK `.so` inventory (`12` `.so` entries total, 1 `libpdfium.so` per ABI) |

---

## 2. Hardening Defects Discovered & Remediated in Phase 5-6 Audit

1. **VFS Isolation Bypass in `crates/engines/raster` & `conformance.rs` (Severity: Functional / Sandbox Consistency High)**:
   - **Finding**: While `LopdfEditor`, `LopdfSecurity`, `LopdfPackager`, `PdfiumEngine`, and `CmsEngine` routed all file reads/writes through `application::vfs`, `RasterConverter` (`compress.rs` lines 310, 373, 444, 451 and `pages.rs` lines 57, 104) called `lopdf::Document::load_with_options`, `doc.save`, and `ImageReader::open` directly on host paths. In `isolatedProcess` (where scratch lives inside `/__qw_isolated__`), `Compress` failed with `QW-PDF-DAMAGED`.
   - **Remediation**: Extracted VFS-backed `load_doc` / `save_doc` helpers in `compress.rs`, updated `pages.rs` to read via `application::vfs::open` + `BufReader` and write via `application::vfs::create`, and updated `conformance.rs` to use `crate::vfs::write`. Added `isolated_vfs_compress_grayscale_and_redact_roundtrip` regression test and verified live Release `Compress`.
2. **Detached `WebView.postDelayed` Hang in `SafBridgePlugin.kt` (Severity: Reliability High)**:
   - **Finding**: `renderHtmlOfflineToPdf` created an unattached `WebView` and scheduled PDF capture on `webView.postDelayed(...)`. On Android 16 WebView, an unattached view defers `View` handler actions until attachment, causing indefinite UI spinner (`Processing in Isolated Worker...`).
   - **Remediation**: Switched scheduling to `Handler(Looper.getMainLooper())`, attached the offscreen host cleanly during rendering (`translationX = 100_000f`), enforced deterministic `cleanupWebView()`, guarded single-shot `MethodChannel.Result` completion with `AtomicBoolean`, and added a `20_000L` ms timeout fallback (`HTML_PDF_TIMEOUT`).
3. **Binder Monitor Lock Contention in `WorkerClient.kt` (Severity: Stability Medium)**:
   - **Finding**: Previously holding `synchronized(lock)` while awaiting Binder connection risked blocking concurrent callers.
   - **Remediation**: `WorkerClient.kt` now awaits `futureToWait.get(15, TimeUnit.SECONDS)` outside `synchronized(lock)` and clears `pendingBind` cleanly on failure; `PdfWorkerService.ensureInitialized` is `@Synchronized`.
4. **R8 Stripping & JNI ProGuard Coverage (`proguard-rules.pro`)**:
   - Kept `com.quirewise.mobile.MainActivity`, worker classes, SAF plugin classes, and Flutter Rust Bridge JNI entry points intact under `minifyEnabled = true` and `shrinkResources = true`.

---

## 3. Residual Security Risks & Operational Notes

- **SAF Cloud Storage Providers**: Users choosing cloud-backed providers in Android's system document picker (e.g., Google Drive) delegate network sync of those selected files to the OS document provider; local Quirewise processing remains 100% offline.
- **Release Signing Keystore**: Production release uploads require supplying an external upload keystore outside the repository (`android/key.properties` is not checked in).
- **Digital Signature CRL/OCSP**: `CmsEngine::isolated()` executes strictly offline without fetching remote CRL/OCSP endpoints unless online revocation checking is explicitly introduced later with user consent.
