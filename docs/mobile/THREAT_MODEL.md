# Quirewise Android - Threat Model (STRIDE / OWASP MASVS)

## 1. Trust Boundaries

| Boundary | Components | Untrusted Inputs Crossing |
| --- | --- | --- |
| TB-A1 | External Apps / SAF Content Providers -> Main App (`apps/mobile`) | Document URIs, display filenames, intent MIME types, external `ACTION_VIEW` / `ACTION_SEND` payloads |
| TB-A2 | Flutter Dart UI <-> `crates/mobile-bridge` (FRB FFI) | Option JSON / tool parameters, passwords, page ranges, editor actions |
| TB-A3 | Main App (`filesDir`, Keystore, Network) -> `PdfWorkerService` (`android:isolatedProcess="true"`) over Binder AIDL | `ParcelFileDescriptor` handles (read-only source FD, staged scratch output FD), serialized `RunTool` / `Query` request bytes |
| TB-A4 | `PdfWorkerService` <-> Native C/C++ Parsers (`libpdfium.so`) & Pure-Rust (`lopdf`) | Malicious PDF cross-reference tables, decompression bombs, JavaScript actions, embedded files, malformed images |
| TB-A5 | Main App -> Verified Network Endpoints (`HttpsDownloader`, User-consented OCSP/CRL/TSA, `WebView` URL mode) | `.traineddata`, `.gguf` payloads, signed manifests, certificate endpoints |

## 2. STRIDE Matrix (MASVS / MASTG Aligned)

| ID | Threat (STRIDE) | CWE / MASVS | Vector & Impact | Primary Mitigation | Residual Risk |
| --- | --- | --- | --- | --- | --- |
| M-01 | Arbitrary Code Execution / Info Disclosure in `libpdfium.so` | CWE-119 / MASVS-RESILIENCE | Crafted PDF exploits memory bug in C++ PDFium to read Keystore secrets or user files | Execute PDF parsing, inspection, rendering, and tool processing inside `android:isolatedProcess="true"` `PdfWorkerService` receiving only authorized `ParcelFileDescriptor`s (`android.os.Process` isolated UID `u0_i*`) | Side-channel / DoS inside isolated process; mitigated by Binder timeouts, watchdogs, and OS process kill recovery |
| M-02 | Path Traversal / URI Spoofing via SAF Display Name | CWE-22 / MASVS-STORAGE | Malicious cloud provider returns display filename `../../shared_prefs/auth.xml` | Sanitize stems via `domain::naming::sanitize_stem`; stage only inside UUID scratch paths; write final output strictly through `ContentResolver` `DocumentFile` / `MediaStore` | Provider-side bugs; app storage stays isolated |
| M-03 | Dynamic Native Code / Play Policy Violation | Play Policy / MASVS-CODE | Downloading `.so` / `.dex` engines at runtime | Bundle executable code (`libpdfium.so`, `libquirewise_mobile_bridge.so`, NDK libs) strictly inside AAB/APK `jniLibs`; allow downloadable components only for verified non-executable data (`.traineddata`, `.gguf`) | None when package extension/magic checks reject executables in `unpack` |
| M-04 | Cleartext Secret Exposure in SharedPrefs / Backups / Logs | CWE-312 / MASVS-STORAGE | PDF passwords, recipe secrets, or PFX passwords leaked via `adb backup`, Cloud Backup, or Logcat | Set `android:allowBackup="false"` (and strict `data_extraction_rules`), protect saved secrets with Android Keystore `AES-256-GCM`, redact `Secret`/`Password` in Rust & Dart logs, disable release `debuggable` | In-memory passwords cleared on drop; avoid screenshot caching (`FLAG_SECURE` option for sensitive views) |
| M-05 | Intent Spoofing & FileProvider Exposure | CWE-926 / MASVS-PLATFORM | Unintended external app reads staged private scratch files via `FileProvider` | Export only main launcher activity (`android:exported="true"` for `MAIN`/`VIEW`/`SEND`); restrict `<provider>` strictly to `share_cache/` subdir with `grantUriPermissions="true"` and ephemeral Share grants | Intent input validated via magic bytes before processing |
| M-06 | Android WebView `file:///` & XSS in `HtmlToPdf` | CWE-79 / CWE-200 | Untrusted HTML loads `file:///data/data/...` or external trackers | Configure WebView `allowFileAccess=false`, `allowContentAccess=false`, strict `shouldInterceptRequest` blocking external URLs unless explicitly allowed (`allow_network: true`), blocking `169.254.0.0/16` metadata | Phase 5 adapter enforcement |
| M-07 | SSRF & Cleartext Network Traffic | CWE-918 / MASVS-NETWORK | Untrusted PDF AIA/CRL extensions target local loopback or LAN devices | `network_security_config.xml` sets `cleartextTrafficPermitted="false"` globally (opt-in explicit OCSP/CRL `http://` handled carefully or documented); `HttpWeb`-equivalent SSRF checks block `127.0.0.0/8`, RFC1918, `169.254/16`, `fe80::/10`, redirects | Check `http://` OCSP allowance policy vs `cleartextTrafficPermitted` cleanly |
