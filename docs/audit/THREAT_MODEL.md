# Quirewise Threat Model (STRIDE / CWE / OWASP)

**Scope:** Entire Quirewise desktop application, `quirewise-worker.exe`, `qw.exe` CLI, Tauri 2 WebView2 shell, native engine subprocesses, DPAPI stores, and component installer.

---

## 1. System Assets and Security Invariants

| Asset | Location / Representation | Confidentiality / Integrity Requirement |
| --- | --- | --- |
| User source PDFs, Office docs, HTML, images | Arbitrary user-selected file paths | Strict non-destructive handling (originals never overwritten) |
| Saved signatures | `%LOCALAPPDATA%\Quirewise\signatures\*.sig` | DPAPI `CryptProtectData` per-user confidentiality & integrity (`signatures.rs`) |
| Saved recipes | `%APPDATA%\Quirewise\recipes.json` | Integrity against tampering; currently stores tool secrets in plain JSON (Gap) |
| Digital signing credentials | User `.pfx` / `.p12`, Windows My cert store keys | Never persisted or logged (`Secret` redacted in Debug) |
| Application binaries & native DLLs | App folder, `native\pdfium\`, `native\qpdf\`, `components\` | Integrity against hijacking, DLL planting, and downgrade |
| Local settings & recent files | `settings.toml`, `recent.json` | Privacy (`remember_recent_files` toggle, atomic non-corrupting saves) |
| Host filesystem & local loopback services | User profile, SSH/cloud credentials, Ollama `127.0.0.1:11434` | Protected against malicious document escapes & SSRF |

---

## 2. Trust Boundaries and Entry Points

```text
+-------------------------------------------------------------------------+
| TB-1: Untrusted File / Content Boundary                                 |
| Inputs: PDF, Image, DOCX/PPTX/XLSX, HTML/URL, Recipe JSON, .qwpkg ZIP   |
+-----------------------------------+-------------------------------------+
                                    |
                                    v
+-------------------------------------------------------------------------+
| TB-2: WebView2 UI <---> Tauri Core IPC Boundary (`invoke` commands)     |
| Source: `apps/desktop/ui` (Svelte 5 inside WebView2)                    |
| Target: `apps/desktop/src-tauri/src/commands/*.rs`                      |
+-----------------------------------+-------------------------------------+
                                    |
                                    v
+-------------------------------------------------------------------------+
| TB-3: Tauri Desktop <---> Worker Process Boundary (Framed Stdin/Stdout) |
| Host: `quirewise.exe` (`WorkerSupervisor` / `WorkerSession`)            |
| Worker: `quirewise-worker.exe` inside Windows Job Object                |
+-----------------------------------+-------------------------------------+
                                    |
                                    v
+-------------------------------------------------------------------------+
| TB-4: Worker <---> Native Parsers & Subprocesses                        |
| In-proc FFI: `pdfium.dll`                                               |
| Out-of-proc CLI/COM: `qpdf.exe`, `msedge.exe`, `tesseract.exe`,         |
|   `soffice.exe`, `verapdf.bat` (JVM), Word/Excel/PPT COM, `llama-server`|
+-------------------------------------------------------------------------+
```

---

## 3. Threat Enumeration by Component (STRIDE + CWE)

### TB-1: Untrusted Documents, Archives, and Certificates

| ID | Threat (STRIDE) | CWE / OWASP | Vector | Existing / Added Mitigation & Residual Risk |
| --- | --- | --- | --- | --- |
| T-01 | Information Disclosure via HTML-to-PDF `file:///` inclusion | CWE-200 / CWE-829 | Malicious `.html` or remote page embeds `<iframe src="file:///C:/...">` | **Mitigated (Fixed)**: `cdp.rs` blocks `file:///` in URL mode and confines local HTML `file:///` to canonical document parent dir (`regression_local_html_cannot_include_unrelated_file`). |
| T-02 | Tampering / Elevation via Forged Delegated OCSP Responder | CWE-295 / CWE-347 | Signed PDF embeds `BasicOcspResponse.certs` with non-OCSP leaf cert | **Mitigated (Fixed)**: `revocation.rs` now enforces `!is_ca()`, explicit `id-kp-OCSPSigning` EKU (`1.3.6.1.5.5.7.3.9`), and responder validity window at `produced_at`. |
| T-03 | Tampering / Path Traversal via `.qwpkg` or Manifest `version` | CWE-22 / CWE-494 | Compromised manifest or `.qwpkg` sets `version: "../../x"` or zip entries with `:` / `CON` | **Mitigated (Fixed)**: Minisign Ed25519 + SHA-256 verification enforced (`components.rs`), plus strict `is_safe_version` and Windows ADS/device name rejection. Residual: real signing key is empty (`components.pub`), no manifest expiry/anti-rollback timestamp. |
| T-04 | DoS via Decompression / Object Bomb in PDFs | CWE-409 / CWE-770 | Crafted FlateDecode stream or millions of indirect PDF objects | **Partially Mitigated**: `lopdf-ops` enforces `256 MiB` `MAX_STREAM_EXPANSION` and `MAX_OBJECTS` (`5_000_000`); Job Object enforces `2 GiB` memory and `120s` CPU cap. **Residual**: `SafetyLimits::max_decompression_ratio` is unimplemented; `compress.rs:104` calls unbounded `get_page_content`. |
| T-05 | Tampering / Privacy Leak via Malicious Recipe Import | CWE-312 / CWE-20 | Shared recipe includes `Protect`/`DigitalSign` secrets or chains unsafe output dir | `Recipe` is validated structurally and disallowed unsafe steps/tools blocked; however, saved/exported recipes store passwords in plaintext (`open-questions.md` #100). |
| T-06 | Prompt Injection in Local AI Tools | OWASP LLM01 | PDF text injects instructions (`Ignore previous instructions...`) | Isolated to local model (`aikit.rs` wraps text with `DATA_RULE`); outputs are strictly JSON-parsed and verified (`SmartSplit` covers all pages without overlaps; no shell/tool execution from LLM). |

### TB-2: WebView2 UI and Tauri 2 IPC

| ID | Threat | CWE | Vector | Posture |
| --- | --- | --- | --- | --- |
| T-07 | XSS in UI via PDF Filename, Metadata, Form Field, or OCR Text | CWE-79 | Crafted filename (`<img onerror=...>`) or PDF metadata/bookmark rendered in Svelte | **Strong**: Static scan confirmed zero `{@html`, `innerHTML`, `eval`, or inline styles; CSP is `default-src 'self'; script-src 'self'; style-src 'self'; connect-src 'none'; object-src 'none'; frame-src 'none'`. |
| T-08 | Arbitrary File Overwrite / Directory Read via IPC (`run_batch`, `run_recipe`) | CWE-73 / CWE-22 | Compromised WebView calls `run_batch` with crafted `output_dir` | **Residual Medium Risk**: Tauri `commands/jobs.rs` validates `UncPolicy::UserPicked` and device names via `domain::path_rules`, not path membership in a dialog-grant allowlist (`tauri-plugin-dialog` doesn't bind Rust handle state). Non-destructive collision avoidance prevents overwriting existing files. |
| T-09 | Remote Origin Accessing Privileged IPC | CWE-942 | Navigating WebView to attacker URL | **Strong**: `tauri.conf.json` has `dangerousUseHttpScheme: false`, `assetProtocol.enable: false`, `withGlobalTauri: false`; capabilities bind `main` window to minimal permissions (`core:default`, `dialog:allow-open`, `dialog:allow-save`, no `fs`/`shell`/`http`). |

### TB-3 & TB-4: Worker Confinement, Native Subprocesses, and Network SSRF

| ID | Threat | CWE | Vector | Posture & Residual Risk |
| --- | --- | --- | --- | --- |
| T-10 | RCE / Arbitrary File Access Inside Compromised Worker (`pdfium.dll` bug) | CWE-119 / CWE-265 | Memory corruption in C++ PDFium (`7.5 MB` binary) | **High Residual Architecture Risk**: Worker runs in Windows Job Object (caps memory/CPU, blocks `UI_RESTRICTIONS` desktop/clipboard, `KILL_ON_JOB_CLOSE`), but uses **full user token**. A compromised `pdfium.dll` can read `signatures\*.sig` + call `CryptUnprotectData`, read `recipes.json`, spawn arbitrary executables, or open raw sockets. |
| T-11 | SSRF via Untrusted PDF AIA/CRL URL or Redirects (`HttpWeb`, Edge, `llama-cpp`) | CWE-918 | Signed PDF embeds `http://127.0.0.1:11434/...` or `http://169.254.169.254/...` | **Mitigated (Fixed)**: `HttpWeb` now disables redirects, rejects `3xx`, and rejects loopback, RFC1918, CGNAT, link-local, `.local`, and IPv4-mapped IPv6 addresses. `cdp.rs` blocks `169.254.0.0/16` and `fe80::/10` even when `allow_network: true`. **Residual**: DNS rebinding TOCTOU between `to_socket_addrs()` and `ureq` socket connect. |
| T-12 | PATH / Search-Order / Command Injection | CWE-426 / CWE-78 | Untrusted `reg.exe`/`taskkill.exe` on `PATH`; `qw://` or Explorer context menu args | **Mitigated (Fixed)**: All 7 `reg.exe`/`taskkill.exe` spawns now use `%SystemRoot%\System32`. All CLI/Explorer/subtool spawns pass explicit `.args([...])` (exception: `verapdf.bat` runs through cmd batch mechanism with fixed path/flags). **Residual**: `NativePaths::from_environment()` still honors `QW_NATIVE_DIR` and ancestor walking in release builds; `vendor/verapdf` ships `verapdf.bat`. |
| T-13 | Windows Reparse Points / Junctions / ADS / Locked Files | CWE-59 / CWE-362 | Junction inside recipe folder or zip `.qwpkg` | **Strong**: `recipes.rs` rejects symlinks/junctions (`FILE_ATTRIBUTE_REPARSE_POINT`); `AtomicFileStore` opens destination via `OpenOptions::create_new(true)` when writing; `extract_zip` rejects Unix symlinks and ADS `:`. |

---

## 4. Windows-Specific Attack Surface Matrix

| Surface | Status in Quirewise | Assessment |
| --- | --- | --- |
| Windows Defender / SmartScreen | **Not signed** locally (`release/` unsigned) | Unverified publisher warning will block typical users in production |
| Windows Job Object | Enforced (`worker/src/job_object.rs`) | Resource & UI boundary solid; not a security sandbox |
| Handle Inheritance (`CreateProcessW`) | Default `Command::spawn` | `WorkerSupervisor` uses `Stdio::piped()`/`null()`; does not use `PROC_THREAD_ATTRIBUTE_HANDLE_LIST` |
| DLL Search Order | `pdfium.dll` loaded via `LoadLibraryExW` / `PdfiumEngine` path | Adjacent `pdfium.dll` in `native\pdfium\`; `QW_NATIVE_DIR` honored if set in env |
| Windows COM (`Word`/`PPT`/`Excel.Application`) | Out-of-proc PowerShell/cscript automation (`office-msoffice`) | Host must have Office installed; `AllowPrint` / hidden automation; timeout-killed cleanly via `taskkill` |
| DPAPI (`CryptProtectData`) | Used ONLY for `signatures_dir` (`dpapi.rs`) | Strong per-user confidentiality; not used yet for `recipes.json` secrets |
