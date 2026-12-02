# Quirewise Comprehensive Security Audit Report

**Audit Date:** 2026-12-02
**Baseline vs Post-Fix Workspace Tests:** 1,314 Rust baseline -> **1,323 Rust + 182 UI = 1,505 passing tests** after remediation.

---

## 1. Classification Legend

- **Confirmed Vulnerability**: Proven exploitable path verified directly in source code and reproduced by negative test/POC.
- **Confirmed Security/Privacy Defect**: Verified violation of stated invariant or unsafe default without remote exploitability alone.
- **Suspected / Design Weakness**: Defense-in-depth gap requiring larger architectural refactor.
- **False Positive**: Claim or concern checked and refuted with code/tool evidence.

---

## 2. Detailed Findings Register

### SEC-01: Delegated OCSP Responder Authorization and Validity Bypass (HIGH - CONFIRMED - FIXED)
- **Classification**: Confirmed Vulnerability (CWE-295, CWE-347, RFC 6960 Section 4.2.2.2)
- **Location**: `crates/engines/sign-cms/src/revocation.rs:169-180`, `crates/engines/sign-cms/src/certs.rs`
- **Reachability & Attack Scenario**: When verifying an embedded LTV revocation response or live HTTP OCSP answer inside an untrusted PDF, `from_ocsp` iterated `basic.certs` and accepted ANY certificate satisfying `candidate.check_issued_by(issuer).is_ok()`. Neither RFC 6960 Section 4.2.2.2 `id-kp-OCSPSigning` Extended Key Usage (`1.3.6.1.5.5.7.3.9`), non-CA status, nor responder certificate validity (`not_before`..`not_after` at `produced_at`) were verified. Any CA-issued end-entity certificate (e.g., an unrelated TLS or user leaf cert signed by the same CA) could sign a forged `Good` OCSP response for a revoked certificate.
- **Remediation Applied**: Added `OCSP_SIGNING` (`1.3.6.1.5.5.7.3.9`) and `Cert::may_sign_ocsp()` in `crates/engines/sign-cms/src/certs.rs`, and enforced `!candidate.is_ca() && candidate.may_sign_ocsp() && (candidate.not_before() <= produced && produced <= candidate.not_after())` in `revocation.rs`.
- **Verification**: Regression test `revocation::tests::regression_ocsp_requires_ocspsigning_eku` passes cleanly (`cargo test --workspace --locked`).

### SEC-02: Local File Inclusion (`file:///`) & Link-Local Metadata SSRF in HTML-to-PDF (HIGH - CONFIRMED - FIXED)
- **Classification**: Confirmed Vulnerability (CWE-200, CWE-829, CWE-918)
- **Location**: `crates/engines/html-webview2/src/cdp.rs:24, 126-138`, `crates/engines/html-webview2/src/lib.rs:132-148`, `proc.rs:75`
- **Reachability & Attack Scenario**: Chromium CDP `Fetch.requestPaused` approved any URL matching `LOCAL_SCHEMES = ["file:", "data:", "blob:", "about:"]` regardless of whether `HtmlSource::File` or `HtmlSource::Url` ran, and without constraining `file:///` targets. Any untrusted HTML file (e.g., `<iframe src="file:///C:/Users/<user>/AppData/Roaming/Quirewise/recipes.json">`) or remote webpage (when `allow_network: true`) could load arbitrary host files readable by the user and render their contents into the output PDF. Additionally, `http://169.254.169.254/` could be fetched when `allow_network: true`.
- **Remediation Applied**:
  - Replaced `LOCAL_SCHEMES` with `MEMORY_SCHEMES` (`data:`, `blob:`, `about:`).
  - Passed `allowed_root: Option<&Path>` (canonical parent folder for `HtmlSource::File`; `None` for `HtmlSource::Url`).
  - Added strict `is_allowed_file_url`: requires case-insensitive `file:///` prefix (rejects UNC `file://host/...`), strips query/fragment, percent-decodes UTF-8 safely (rejecting `%00`), resolves canonical real path, and verifies `canonical_target.starts_with(&canonical_root)`.
  - Blocked `169.254.0.0/16` and IPv6 `fe80::/10` link-local metadata endpoints even when `allow_network: true`.
  - Added `--disable-domain-reliability` and `--no-pings` flags in `proc.rs`.
- **Verification**: Both `cdp::tests::regression_file_url_policy_enforces_root_and_mode` and live headless Edge test `tests::regression_local_html_cannot_include_unrelated_file` pass cleanly.

### SEC-03: Component Version Path Traversal, Partial Staging Collision & Windows Extraction Hazards (HIGH - CONFIRMED - FIXED)
- **Classification**: Confirmed Vulnerability (CWE-22, CWE-362, CWE-494)
- **Location**: `crates/domain/src/components.rs:71-76`, `crates/infrastructure/src/components.rs:211-235, 259-289`
- **Reachability & Attack Scenario**: `ComponentEntry.version` allowed `/`, `\`, `..`, and `:` characters. A malicious or compromised manifest / `.qwpkg` specifying `version: "../../target"` would join `components/<id>/../../target` and invoke `remove_dir_all`. Furthermore, `target.with_extension("partial")` mutated dotted versions (`1.0` -> `1.partial`, `1.2` -> `1.partial`), colliding across installs, while `extract_zip` lacked ADS (`:`), trailing space/dot, and Windows reserved device name checks, and `ComponentManager` had no concurrency lock.
- **Remediation Applied**: Enforced `is_safe_version` in `domain/src/components.rs` (ASCII alphanumeric + `. - _ +`, no `..`, no leading/trailing `.`); enforced `entry.validate()` inside `unpack()`; fixed `.partial` staging path via `OsString::push(".partial")`; added `has_unsafe_windows_component` in `extract_zip`; and serialized `install`, `import`, and `remove` with `Mutex<()>`.
- **Verification**: Regression tests `domain::components::tests::regression_version_rejects_traversal_and_separators` and `infrastructure::components::tests::regression_component_version_cannot_escape_or_collide_partial` pass cleanly. Note: production signing key `trust/components.pub` remains empty and manifest URL points to `components.invalid`.

### SEC-04: Clear-Text Passwords Stored in Saved and Exported Recipes (HIGH - CONFIRMED - OPEN)
- **Classification**: Confirmed Privacy/Security Defect (CWE-312, CWE-256)
- **Location**: `crates/domain/src/recipe.rs`, `crates/infrastructure/src/recipes.rs`, documented in `docs/project/open-questions.md` (#100)
- **Evidence**: `ToolOptions::Protect` (`user_password`, `owner_password`) and `ToolOptions::DigitalSign` (`pfx_password`) wrap `Secret`, whose `Serialize` implementation writes plaintext JSON into `%APPDATA%\Quirewise\recipes.json` and exported `.json` files, directly contradicting `docs/legal/PRIVACY.md:8` ("Passphrases and private keys stay in memory only and are never saved").
- **Recommendation (Requires Product Decision)**: Encrypt on-disk `recipes.json` entries via `SecretVault` (DPAPI, matching `signatures.rs`) and strip `Secret` fields during `export()`, re-prompting on `import()`. Not auto-patched here because changing JSON schema or stripping passwords affects persisted user UX and requires owner approval.

### SEC-05: Worker Process Lacks OS Token / AppContainer Sandboxing (MEDIUM/HIGH ARCHITECTURE RISK - CONFIRMED - OPEN)
- **Classification**: Design Weakness (CWE-250, CWE-265)
- **Location**: `crates/worker/src/job_object.rs`, `crates/infrastructure/src/supervisor.rs`, `crates/infrastructure/src/session.rs`
- **Evidence**: `confine_current_process` places `quirewise-worker.exe` inside a Windows Job Object with memory limit (`2 GiB`), CPU limit (`120 s`), UI restrictions (blocking desktop/clipboard/display changes), `KILL_ON_JOB_CLOSE`, and `DIE_ON_UNHANDLED_EXCEPTION`. While verified (`worker_confines_itself_in_a_job_object_before_doing_anything_else`), a Job Object is **resource containment, not a security boundary**: the worker retains the user's full Windows access token. Memory corruption in C++ `pdfium.dll` (`7.5 MB`) would allow reading `%LOCALAPPDATA%\Quirewise\signatures\` + decrypting via DPAPI `CryptUnprotectData`, reading `recipes.json`, spawning child processes (no `ActiveProcessLimit` set because `qpdf`/`tesseract`/`soffice`/`verapdf` spawn below worker), or initiating outbound sockets. Also `supervisor.rs` spawns workers with standard `Stdio` without `PROC_THREAD_ATTRIBUTE_HANDLE_LIST`.
- **Feasibility Assessment**: Moving `quirewise-worker.exe` to Low Integrity / Restricted Token (`CreateRestrictedToken`) + dedicated per-job staging ACLs is viable for pure-Rust / PDFium / qpdf workers, whereas Microsoft Office COM automation (`office-msoffice`) and WebView2 Edge (`html-webview2`) fail under AppContainer or strict Low Integrity and would need to stay isolated in a separate brokered helper.

### SEC-06: HTTP SSRF & Redirect Following in Certificate Revocation / TSA / LLM Clients (MEDIUM - CONFIRMED - FIXED)
- **Classification**: Confirmed Vulnerability (CWE-918)
- **Location**: `crates/infrastructure/src/web.rs`, `crates/engines/ai-llamacpp/src/http.rs`
- **Evidence**: `HttpWeb::new()` previously allowed HTTP redirects and connected to any `http://` or `https://` URL extracted from untrusted PDF AIA (`OCSP`) or `CRLDP` certificate extensions, including `http://127.0.0.1:11434/...`, `169.254.169.254`, and RFC1918 addresses. `ureq` v3 `.max_redirects(0)` also returned `3xx` responses as `Ok(body)` rather than failing unless explicitly checked (`status >= 300`).
- **Remediation Applied**: Disabled redirects (`max_redirects(0)`) in both `HttpWeb` and `ai-llamacpp::http::agent()`; rejected `status >= 300` in `HttpWeb`; blocked loopback (`127.0.0.0/8`, `::1`, `localhost`), RFC1918 (`10/8`, `172.16/12`, `192.168/16`, `fc00::/7`), CGNAT (`100.64/10`), link-local metadata (`169.254/16`, `fe80::/10`), `.local`, userinfo (`@`), and IPv4-mapped IPv6 (`::ffff:...`) literals and resolved DNS addresses before connecting in `HttpWeb::new()`. Added feature-gated `HttpWeb::with_loopback_for_test()` solely in `dev-dependencies` for `worker/tests/signing.rs` local server tests.
- **Verification**: `regression_web_blocks_private_and_metadata_ssrf` and `regression_web_rejects_redirects` pass cleanly.
- **Residual Limitation**: Time-of-check/time-of-use DNS rebinding remains theoretically possible because `ureq` resolves DNS a second time during TCP connect unless a custom `ureq` resolver connector is wired.

### SEC-07: Bare `reg.exe` / `taskkill.exe` Invocations Vulnerable to PATH Hijacking (MEDIUM - CONFIRMED - FIXED)
- **Classification**: Confirmed Vulnerability (CWE-426, CWE-427)
- **Location**: 7 sites: `crates/infrastructure/src/explorer.rs:173`, `crates/engines/office-msoffice/src/lib.rs:59`, `proc.rs:35`, `crates/engines/html-webview2/src/proc.rs:24`, `crates/engines/pdfa-verapdf/src/proc.rs:36`, `crates/engines/ocr-tesseract/src/proc.rs:33`, `crates/engines/office-libreoffice/src/proc.rs:35`.
- **Remediation Applied**: All 7 call sites now resolve `%SystemRoot%\System32\reg.exe` or `%SystemRoot%\System32\taskkill.exe` with `C:\Windows\System32` fallback.

### SEC-08: Unpropagated Worker `SafetyLimits`, Unchecked `max_objects`, & Hardcoded Worker Temp Dir (MEDIUM - CONFIRMED - PARTIALLY FIXED)
- **Classification**: Confirmed Integrity / DoS Bug (CWE-770, CWE-400)
- **Location**: `crates/worker/src/main.rs:23-58`, `crates/domain/src/limits.rs`, `crates/engines/lopdf-ops/src/lib.rs`, `crates/engines/raster/src/compress.rs:104`
- **Evidence**:
  1. **Fixed**: `worker/src/main.rs:57` previously passed `std::env::temp_dir().join("Quirewise")` instead of `AppPaths::from_environment()?.temp_root`, leaking temporary files to `%LOCALAPPDATA%\Temp` in portable mode (`portable.flag`).
  2. **Fixed**: Added `MAX_OBJECTS` (`5_000_000`) enforcement in `LopdfStructure::load` with `regression_object_limit_rejects_excessive_objects` and `regression_malformed_and_cyclic_pdf_fail_cleanly`.
  3. **Still Open**: `SafetyLimits` fields `max_pages` and `max_input_size` customized in `settings.toml` are not passed over CLI args to `quirewise-worker.exe` (`worker/src/main.rs` reads only `--max-memory-bytes` and `--max-cpu-seconds`), `max_decompression_ratio` (`200`) is never enforced anywhere, and `raster/src/compress.rs:104` still calls `doc.get_page_content(...)` without `_with_limit`. Also `EdgePrinter` (`html-webview2/src/lib.rs:137`) still creates `qw-edge-*` profile directories in `std::env::temp_dir()` rather than `AppPaths::temp_root`.

### SEC-09: Tauri IPC `output_dir` Not Bound to Dialog Picker & `NativePaths` Environment Override (MEDIUM - CONFIRMED - OPEN)
- **Classification**: Design Weakness (CWE-284, CWE-426)
- **Location**: `apps/desktop/src-tauri/src/commands/jobs.rs`, `recipes.rs`, `crates/infrastructure/src/native.rs:62-66`, `crates/infrastructure/src/file_store.rs:146-153`
- **Evidence**:
  - `run_batch` and `run_recipe` accept arbitrary `output_dir: Option<PathBuf>` from the WebView without checking whether that folder was actually chosen via native `dialog:allow-open` in Rust state (mitigated partly because writes never overwrite existing files via `create_new` collision avoidance).
  - `NativePaths::from_environment()` reads `QW_NATIVE_DIR` and walks up to 7 ancestor directories even in release builds (`native.rs`), enabling binary substitution if an attacker sets `QW_NATIVE_DIR` or writes a `native/` sibling near an installation in a writable path. Should restrict ancestor walking and `QW_NATIVE_DIR` to debug/test builds (`cfg(debug_assertions)`).
  - `AtomicFileStore::publish` (`file_store.rs`) uses atomic hardlink (`hard_link`), but its cross-volume fallback uses `fs::rename` (`MoveFileExW`), creating a microsecond TOCTOU race if targeting a shared folder on another volume.

### SEC-10: Minor Hardening Findings (LOW/INFO)
- **Signature Temp Write Durability (`crates/infrastructure/src/signatures.rs:117`)**: **Fixed** with `File::sync_all()` before `fs::rename`.
- **GitHub Release Workflow Permissions (`.github/workflows/release.yml:7-8`)**: **Fixed** by scoping top-level `permissions` to `contents: read` and moving `contents: write` strictly onto `publish`.
- **`Secret` Not Zeroized (`crates/domain/src/secret.rs`)**: `Secret(String)` redacts `Debug` cleanly, but does not implement `ZeroizeOnDrop` so plain passwords remain in freed heap pages inside worker/desktop processes until overwritten.
- **Unbounded `JobManager` Map (`crates/infrastructure/src/jobs.rs`)**: Completed jobs are never evicted from memory across a multi-day desktop session.
- **PDFium / Native C/C++ Memory Safety Surface**: `pdfium.dll` (`7.5 MB`), `qpdf30.dll` (`7.4 MB`), and optional `tesseract55.dll` execute unsafe native parsers; mitigated at process boundary via out-of-proc `quirewise-worker.exe` Job Object.

---

## 3. Tauri & WebView2 Security Verification

Verified in `apps/desktop/src-tauri/tauri.conf.json`, `capabilities/default.json`, `src/commands/*.rs`, `apps/desktop/ui/src/`:
- **CSP (`tauri.conf.json`)**: `default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data: blob:; font-src 'self'; connect-src 'none'; object-src 'none'; base-uri 'self'; form-action 'none'; frame-src 'none'`. Enforced at UI build/lint (`visual-lint` bans inline styles/raw assets).
- **Capabilities (`capabilities/default.json`)**: Scoped solely to `"windows": ["main"]` with `"core:default"`, `"dialog:allow-open"`, `"dialog:allow-save"`. `tauri-plugin-shell`, `tauri-plugin-fs`, `tauri-plugin-http`, and `assetProtocol` are all **absent**.
- **WebView2 & Mocks**: `withGlobalTauri: false`; `mockTauri.ts` is strictly guarded by `if (import.meta.env.DEV && !('__TAURI_INTERNALS__' in window))` (`apps/desktop/ui/src/main.ts:9`).
- **Frontend XSS Scan**: Zero hits for `{@html`, `innerHTML`, `outerHTML`, `insertAdjacentHTML`, `eval(`, `new Function`, `fetch(`, `XMLHttpRequest`, or `WebSocket` across `apps/desktop/ui/src/`. All dynamic HTML strings (like `PdfToHtml` export) escape entities and attribute quotes in `domain/src/layout/render.rs`.
- **IPC Input Validation**: All Rust commands independently validate via `domain` rules (`path_rules`, `ToolOptions::validate`), never relying on TypeScript forms (`SchemaForm`) for security. Negative IPC tests exist cleanly across `application` (`ipc::tests`, `query::tests`, `input::tests`), though live Tauri WebView2 runtime `invoke()` fuzzing was `NOT TESTED` automatically.

---

## 4. Refuted Concerns / False Positives

- **"Svelte frontend renders unescaped HTML / connects to external telemetry"**: **Refuted** (`connect-src 'none'`, zero `{@html` or network calls found across UI codebase).
- **"Arbitrary Rust `unsafe` memory corruption across workspace"**: **Refuted** (`#![forbid(unsafe_code)]` enforced on 17+ crates; `Select-String "unsafe\b"` confirmed production `unsafe` blocks exist ONLY in 3 Windows OS FFI adapters: `infrastructure/src/dpapi.rs`, `worker/src/job_object.rs`, and `engines/sign-cms/src/store.rs`, each documented with `// SAFETY:` comments).
- **"Ghostscript AGPL contaminates default distribution"**: **Refuted** (`agpl-ghostscript` feature is off by default; `gs-plugin` is optional and runs out-of-proc if explicitly enabled by a user-installed Ghostscript).
- **"Production npm dependencies contain critical `cross-spawn` RCE"**: **Refuted** (`pnpm -C apps/desktop/ui audit --prod` reports `No known vulnerabilities found`; `cross-spawn` and `minimatch` exist only in ESLint dev dependencies).
