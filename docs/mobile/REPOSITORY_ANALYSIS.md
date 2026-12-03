# Quirewise Repository Analysis for Android Portability

**Baseline Desktop Check Prior to Android Changes:**
- `cargo test --workspace --locked`: 1,323 passed, 0 failed across 60 suites
- `cargo clippy --workspace --all-targets -- -D warnings`: 0 warnings
- `pnpm -C apps/desktop/ui test`: 182 passed across 25 files
- `scripts/checks/check-deps.ps1`: layer boundaries OK

---

## 1. Crate-by-Crate Cross-Compilation Audit (`aarch64-linux-android`)

Empirical `cargo check --locked --target aarch64-linux-android` verified every workspace crate:

| Crate | Android Build Result | Windows Dependencies Found | Classification |
| --- | --- | --- | --- |
| `crates/domain` | **PASS** (0 errors) | None (`serde`, `schemars`, `thiserror`) | **1. Directly Reusable** |
| `crates/application` | **PASS** (0 errors) | Uses `std::path::Path`; OS-neutral traits | **1. Directly Reusable** (adapt SAF/FD copy path in Android host) |
| `crates/engines/lopdf-ops` | **PASS** (0 errors) | None | **1. Directly Reusable** |
| `crates/engines/raster` | **PASS** (0 errors) | Optional WIC HEIC shell fallback (`cfg(windows)` gated cleanly) | **1. Directly Reusable** (Android HEIC handled via Android `ImageDecoder`/Bitmap in Kotlin/bridge) |
| `crates/engines/export` | **PASS** (0 errors) | None (`image`, `zip`) | **1. Directly Reusable** |
| `crates/engines/sign-cms` | **PASS** (1 `#[cfg(not(windows))]` unused method warning on `Cert::thumbprint`) | `store.rs` already has `#[cfg(not(windows))]` stub for Windows CNG store; PFX/PKCS#12, CMS, CRL, OCSP, TSA are pure Rust | **2. Reusable with Minor Adaptation** (wire Android CA trust/PFX) |
| `crates/engines/pdfium` | **PASS** (0 errors) | None (`pdfium-render` dynamically binds `libpdfium.so`) | **2. Reusable with Minor Adaptation** (add `PdfWriter` support via `pdfium-render` for Android when `qpdf.exe` sidecar absent + bundle Android `libpdfium.so`) |
| `crates/engines/qpdf` | Compiles cleanly, **runtime CLI incompatible** | Shells out to desktop `qpdf.exe` CLI binary (`process.rs` uses `CREATE_NO_WINDOW` under `cfg(windows)`) | **5. Replacement / Adaptation Required** (Android W^X forbids spawning downloaded sidecars; replace with `PdfiumWriter` + `LopdfSecurity` / future `libqpdf.so` NDK C-API) |
| `crates/engines/ocr-tesseract` | Compiles cleanly, **runtime CLI incompatible** | Shells out to `tesseract.exe` + reads registry/folders | **5. Replacement / Adaptation Required** (requires NDK-compiled `libtesseract.so` JNI/C API + verified `.traineddata` downloads) |
| `crates/engines/ai-llamacpp` | Compiles cleanly, **runtime sidecar impractical** | Spawns `llama-server.exe` HTTP daemon on `127.0.0.1` | **5. Replacement / Adaptation Required** (Android needs in-process `libllama.so` FFI or dedicated service + resource gates) |
| `crates/infrastructure` | **FAILED on Android** (`openssl-sys`) | `ureq` uses `native-tls-no-default` (fails without system OpenSSL on Android), DPAPI (`win32`), Windows Job Objects assumptions, HKCU `reg.exe` | **4. Replace via `crates/platform-android`** |
| `crates/worker` | Desktop Job Object & Win32 binary | `job_object.rs` (`Win32_System_JobObjects`), `sidecar` discovery | **4. Replace via Android `isolatedProcess` Binder Service** |
| `crates/engines/html-webview2` | Compiles cleanly, **runtime unavailable** | Launches `msedge.exe` CDP WebSocket | **4. Replace via Android `WebView` + `PrintDocumentAdapter`** |
| `crates/engines/office-msoffice` | Compiles cleanly, **Windows-only** | `reg.exe` + PowerShell COM (`Word.Application`, etc.) | **6. Incompatible with Android** |
| `crates/engines/office-libreoffice` | Desktop CLI binary wrapper | Spawns desktop `soffice.exe` | **6. Currently Incompatible with Android** (no practical mobile `soffice` binary under Play size/exec constraints) |
| `crates/engines/pdfa-verapdf` | Desktop JVM `.bat` CLI wrapper | Spawns `verapdf.bat` JVM | **6. Incompatible without JVM / native validator** |
| `crates/engines/gs-plugin` | Optional desktop AGPL CLI | Spawns `gswin64c.exe`; AGPL-3.0 | **7. Licensing Blocked for Android Play Store** |
| `crates/cli`, `apps/desktop/src-tauri` | Desktop targets | Preserved untouched | **Desktop Only** |

---

## 2. Key Architectural Findings

1. **Zero Rewrite Needed for Core PDF Business Logic**: `domain`, `application`, `ToolRegistry` (68 tools), JSON Schema option generation, naming collision policies, redaction planning, sanitization, comparison layout, OOXML export, and CMS digital signatures already cross-compile to `aarch64-linux-android` immediately.
2. **`lopdf 0.45.0` Unlocks Pure-Rust Protect/Unlock**: `lopdf 0.45.0` natively implements PDF 1.6 AES-128 (`V4`) and PDF 2.0 AES-256 (`V5`/`R6`) `Document::encrypt` and `Document::decrypt`, enabling true encryption/decryption on Android without spawning external `qpdf.exe`.
3. **`pdfium-render 0.9.4` Unlocks Native Merge/Split/Rotate/Organize**: `PdfPages::copy_page_from_document`, `copy_pages_from_document`, `create_page_at_index`, page rotation, form flattening, and xref repair run natively inside `libpdfium.so`. Official `pdfium-binaries` (`chromium/8100`) publishes signed/checksummed Android `arm64` (3.4 MB) and `x64` (3.5 MB) tarballs cleanly matching desktop's `chromium/8100` pin.
4. **16 KB Android Alignment**: Host test emulator `Pixel_10` runs Android 16 KB page-size system image (`google_apis_playstore_ps16k`), enabling direct validation of Google Play's 16 KB ELF alignment requirement (`useLegacyPackaging = false` + NDK 28.2 defaults + `-C link-arg=-Wl,-z,max-page-size=16384`).
