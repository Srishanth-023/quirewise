# Quirewise Privacy and Offline Guarantees Audit

**Audit Date:** 2026-12-02
**Invariant Under Test:** "Offline-first processing. Zero telemetry. No unauthorized network communication. No cloud uploads. Preservation of user privacy." (`docs/legal/PRIVACY.md`)

---

## 1. Outbound Network Surface Inventory

Static inspection across all 20 Rust crates and `apps/desktop/ui/src/` verified every component capable of initiating network I/O or loading remote URLs:

| Component | Module | Trigger / Consent Gate | Guardrails & Findings |
| --- | --- | --- | --- |
| Tauri UI WebView2 | `apps/desktop/src-tauri/tauri.conf.json` | Always loaded | CSP `connect-src 'none'`, `frame-src 'none'`, zero `fetch`/`XHR`/`WebSocket` calls in Svelte/TS. |
| PDF Revocation & TSA (`HttpWeb`) | `crates/infrastructure/src/web.rs` | Opt-in only (`allow_network: true` / TSA URLs) | Tested `the_internet_is_not_used_without_consent`; **hardened** to block redirects (`max_redirects(0)`), `3xx`, and non-public/SSRF IPs (`127.0.0.0/8`, RFC1918, `169.254.0.0/16`, `fe80::/10`, `fc00::/7`). |
| Component Downloader (`HttpsDownloader`) | `crates/infrastructure/src/download.rs` | User-initiated in Settings -> Components | Strictly enforces `https://` (`https_only(true)`), `1 GiB` cap, and Ed25519 minisign + SHA-256 verification. Currently non-functional (`components.pub` blank; URL `components.invalid`). |
| HTML-to-PDF (`EdgePrinter`) | `crates/engines/html-webview2/` | Opt-in `allow_network: true` for subresources/URLs | `Fetch.enable` fails all external URLs with `BlockedByClient` when `allow_network: false`; **hardened** to block cross-dir `file:///`, URL-mode `file:///`, and `169.254.0.0/16` metadata even when `allow_network: true`; Chromium background networking, sync, pings, and domain reliability disabled. |
| Local AI (`AiClient` / Ollama / `llama-server`) | `crates/engines/ai-llamacpp/src/http.rs` | Opt-in AI tools (`SmartSplit`, `AiSummarizer`, `TranslatePdf`) | Explicitly rejects non-loopback Ollama endpoints (`another_computer_is_refused_before_anything_is_sent`), clears env `proxy(None)`, and **hardened** with `max_redirects(0)`. |
| Bundled Unused Native Binaries | `vendor/tesseract/x64/libcurl.dll`, `libssl-3-x64.dll`, `vendor/llama-cpp/x64/ggml-rpc-server.exe` | Not shipped in default portable zip; optional vendor tree | `tesseract.exe` ships with `libcurl.dll`/`archive.dll`/`openssl` in `vendor/tesseract/x64` from upstream UB-Mannheim build; `ggml-rpc-server.exe` exists in `vendor/llama-cpp/x64`. Quirewise only invokes `tesseract.exe` / `llama-server.exe --host 127.0.0.1`, never `ggml-rpc-server.exe`. Recommend stripping unused DLLs/EXEs from signed component `.qwpkg` bundles. |

---

## 2. Privacy Policy Consistency & Data Persistence Audit

### 2.1 Telemetry, Crash Reporting, and Logging
- **Telemetry / Analytics SDKs**: Zero telemetry dependencies found in `Cargo.lock` (695 crates) or `package.json`.
- **Logs (`crates/infrastructure/src/logging.rs`)**: JSON logs rotate daily under `logs_dir` with 14-day retention. Filenames passed into structured logs are hashed/truncated via short stable hashes (`path_hashes_are_short_stable_and_case_insensitive`), avoiding full-path disclosure in local diagnostics. `AppError::from_io` avoids leaking raw OS error strings over IPC when appropriate, though local panic/crash dumps remain purely on disk in `crashes_dir` (`Crash reports stay local`).

### 2.2 Recent Files and Portable Isolation
- **Recent Files (`crates/infrastructure/src/recent.rs`)**: Controlled cleanly by `settings.remember_recent_files` (`respects_the_privacy_setting` passes). Clearing recent history truncates the list cleanly.
- **Portable Mode (`portable.flag` in `crates/infrastructure/src/paths.rs`)**: Confirmed `portable_mode_keeps_everything_under_data` places settings, logs, components, crashes, recent DB, recipes, and DPAPI signatures inside `.\data\`.
- **Bug Fixed in Worker Temp Path**: `crates/worker/src/main.rs` previously ignored `AppPaths` and wrote worker scratch outputs to `std::env::temp_dir().join("Quirewise")`, leaking processed PDF fragments outside portable `.\data\`! **Fixed** to use `AppPaths::from_environment()?.temp_root`. **Remaining Gap**: `EdgePrinter` (`html-webview2/src/lib.rs:137`) still places ephemeral Chromium profile folders `qw-edge-<pid>-<n>` inside `std::env::temp_dir()`, though it deletes them immediately in cleanup.

### 2.3 Critical Contradiction: Plaintext Passwords in Recipes
- `docs/legal/PRIVACY.md` line 8 guarantees: *"Passphrases and private keys stay in memory only and are never saved."*
- **Reality (`crates/domain/src/recipe.rs`, `crates/infrastructure/src/recipes.rs`)**: `ProtectOptions` (`user_password`, `owner_password`) and `DigitalSignOptions` (`pfx_password`) can be stored inside a saved `Recipe` and serialized unencrypted into `%APPDATA%\Quirewise\recipes.json` as well as user-exported JSON files (`Export` / `Import`).
- **Disposition**: Logged as **HIGH Privacy Defect** (`REMEDIATION_TRACKER.md`, item `REM-08`, cross-referenced with `docs/project/open-questions.md` #100). Remediating without data loss requires DPAPI sealing of local recipes and explicit secret redaction on recipe export with user approval.

---

## 3. Verifiable Privacy Checks

| Privacy Invariant | Verified Evidence | Status |
| --- | --- | --- |
| Zero background calls on app launch / offline PDF work | `the_internet_is_not_used_without_consent`, CSP `connect-src 'none'`, static `fetch`/`XHR` scan | **PASS** |
| Local AI rejects remote URLs | `crates/engines/ai-llamacpp/src/http.rs` + `another_computer_is_refused_before_anything_is_sent` | **PASS** |
| Saved signatures encrypted per-user | `crates/infrastructure/src/signatures.rs` + `dpapi.rs` (`CryptProtectData` + `sync_all`) | **PASS** |
| Debug logs never print passwords | `Secret` (`domain/src/secret.rs`) & `Password` (`application/src/runtime.rs`) redact `Debug` | **PASS** |
| HTML-to-PDF defaults offline and rejects arbitrary `file:///` | `pictures_from_the_internet_load_only_with_permission` + `regression_local_html_cannot_include_unrelated_file` | **PASS** |
| Passphrases never written to disk | `recipes.json` writes `Protect`/`DigitalSign` secrets in clear JSON | **FAIL (Open)** |
| Heap zeroization of passwords | `Secret(String)` lacks `ZeroizeOnDrop` | **PARTIAL** |
