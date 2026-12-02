# Quirewise Executive Summary: Security Audit, QA, and Production Readiness

**Audit Date:** 2026-12-02
**Target Version:** 0.1.0 (`apps/desktop/src-tauri/tauri.conf.json`, `Cargo.toml`)
**Target Platforms:** Windows 10/11 x64 (`x86_64-pc-windows-msvc`) and Windows 11 ARM64 (`aarch64-pc-windows-msvc`)
**Production Readiness Verdict:** `READY FOR INTERNAL TESTING` (Blocked for external GA production release; see Release Blockers)

---

## 1. Scope and Methodology

This assessment audited the full Quirewise monorepo across all 20 Rust workspace crates, 14 engine/adapter modules, `apps/desktop/src-tauri` (Tauri 2 shell), `apps/desktop/ui` (Svelte 5 + TypeScript frontend), `fuzz/` targets, CI/release workflows (`.github/workflows/`), packaging scripts (`scripts/`), and `vendor/` native assets.

Both static analysis and dynamic verification were performed:
- Full workspace unit and integration test execution before and after fixes (`cargo test --workspace --locked`: **1,323 Rust tests** across 60 suites plus **182 Vitest UI tests** = **1,505 passing tests, 0 failures, 0 skipped**).
- Clean Architecture dependency validation (`scripts/checks/check-deps.ps1`), Clippy (`-D warnings`), formatting (`cargo fmt --all --check`), Svelte typechecking (`svelte-check`), ESLint + visual lint (`visual-lint.mjs`), production bundle build (`vite build`), and ARM64 cross-compilation (`cargo check --target aarch64-pc-windows-msvc`).
- Targeted negative security tests covering OCSP delegation forgery, HTML `file:///` local file inclusion, cloud metadata SSRF, HTTP redirect SSRF, zip/component version path traversal, NTFS alternate data streams, PDF object-count exhaustion, and cyclic/truncated PDF parsing.
- Where required security tools or environments were unavailable locally (`cargo-audit`, `cargo-deny`, `cargo-fuzz` libFuzzer runtime, `signtool.exe`, ARM64 Windows hardware, clean VM installer testing, physical WIA scanners), status is recorded verbatim as `NOT TESTED` or `BLOCKED`.

---

## 2. Scorecard Across Assessment Pillars

| Domain | Score | Key Strength | Primary Gap / Risk |
| --- | --- | --- | --- |
| Architecture & Modularity | 91 / 100 | Enforced 4-layer Clean Architecture; minimal `unsafe` | `SafetyLimits` not forwarded from settings to worker CLI |
| Application & WebView2 Security | 84 / 100 | 7 security fixes landed; strong CSP and strict IPC DTOs | Worker Job Object lacks Restricted Token / AppContainer |
| Privacy & Offline Integrity | 80 / 100 | Zero telemetry SDKs; network calls fail closed | Plaintext passwords stored in saved/exported recipes |
| Supply Chain & Dependencies | 76 / 100 | 695 locked crates; zero prod npm advisories | `cargo-audit`/`cargo-deny` unrun; actions pinned to tags |
| Code Quality & Concurrency | 88 / 100 | `unwrap`/`expect` denied; atomic publishes | Unbounded completed-job map in `JobManager` |
| Functional & Fuzz Testing | 85 / 100 | 1,505 automated tests pass including 9 new regressions | Continuous libFuzzer fuzzing & desktop E2E not executed |
| Performance & Resource Control | 84 / 100 | First thumbnail 23.3 ms; 100-PDF merge 364.6 ms (debug) | Release-mode profiling and long-run soak incomplete |
| Windows Compat & Packaging | 68 / 100 | Clean x64/ARM64 compile; portable/MSI/NSIS scripts | Unsigned binaries; empty `components.pub`; ARM64 runtime unrun |
| Accessibility & UX Conformance | 87 / 100 | Axe-core + WCAG 2.2 AA math contrast tests pass | Live screen-reader (NVDA/Narrator) testing not run |
| Licensing & Legal Compliance | 81 / 100 | Apache/MIT core; opt-in AGPL Ghostscript disabled | VeraPDF dual-license notice incomplete; SBOM ungenerated |
| **Composite Weighted Posture** | **82 / 100** | Solid security engineering & isolation foundations | Release trust chain, signing, and plaintext recipe secrets |

---

## 3. Top Confirmed Findings and Dispositions

### Fixed and Verified During Audit
1. **[HIGH] Delegated OCSP Responder Authorization Bypass (`crates/engines/sign-cms/src/revocation.rs`, `certs.rs`)**: `from_ocsp` accepted any certificate in `BasicOcspResponse.certs` signed by the issuer without checking RFC 6960 Section 4.2.2.2 `id-kp-OCSPSigning` EKU (`1.3.6.1.5.5.7.3.9`), non-CA status, or responder validity window. **Fixed** (`may_sign_ocsp()`, `!is_ca()`, `not_before <= produced_at <= not_after`) with regression test `regression_ocsp_requires_ocspsigning_eku`.
2. **[HIGH] Local File Inclusion & IMDS SSRF in HTML-to-PDF (`crates/engines/html-webview2/src/cdp.rs`, `lib.rs`, `proc.rs`)**: `LOCAL_SCHEMES` unconditionally permitted all `file:///` requests in both local HTML mode and remote URL mode, allowing malicious `<iframe src="file:///C:/...">` exfiltration into PDF output. **Fixed** by scoping `file:///` strictly inside the canonical parent folder of `HtmlSource::File`, banning `file:///` completely in `HtmlSource::Url`, blocking `file://host/...` UNC authority and link-local `169.254.0.0/16` / `fe80::/10` metadata endpoints even when `allow_network: true`, and disabling Chromium pings/domain reliability. Verified with `regression_file_url_policy_enforces_root_and_mode` and `regression_local_html_cannot_include_unrelated_file`.
3. **[HIGH] Component Version Path Traversal, Partial Folder Collision & Zip Windows Hazards (`crates/domain/src/components.rs`, `crates/infrastructure/src/components.rs`)**: `ComponentEntry.version` allowed `/`, `\`, `..`, and `:`; `with_extension("partial")` truncated dotted versions (`1.0` -> `1.partial`), colliding across versions; `extract_zip` lacked ADS `:` and reserved Windows device name checks; and `ComponentManager` lacked mutation locking. **Fixed** (`is_safe_version`, `OsString::push(".partial")`, `has_unsafe_windows_component`, `Mutex<()>`) with `regression_version_rejects_traversal_and_separators` and `regression_component_version_cannot_escape_or_collide_partial`.
4. **[MEDIUM] HTTP SSRF and Unbounded Redirects (`crates/infrastructure/src/web.rs`, `crates/engines/ai-llamacpp/src/http.rs`)**: `HttpWeb` followed redirects into localhost/internal services and accepted loopback/private/metadata URLs extracted from untrusted PDF AIA/CRL extensions; `ai-llamacpp` allowed HTTP redirects. **Fixed** (`max_redirects(0)`, blocking `3xx` status codes, blocking localhost/RFC1918/CGNAT/link-local/IPv4-mapped IPv6 literals and resolved IPs in `HttpWeb::new()`, isolated test opt-in via `test-loopback` dev-only feature) with `regression_web_blocks_private_and_metadata_ssrf` and `regression_web_rejects_redirects`.
5. **[MEDIUM] Bare `reg.exe` / `taskkill.exe` PATH Hijacking (7 files)**: Replaced bare `Command::new("reg.exe")` and `Command::new("taskkill.exe")` across `infrastructure/explorer.rs` and 5 native engine adapters (`html-webview2`, `pdfa-verapdf`, `ocr-tesseract`, `office-libreoffice`, `office-msoffice`) with `%SystemRoot%\System32\...` resolution.
6. **[MEDIUM] Portable Worker Temp Leakage & PDF Object Limit (`crates/worker/src/main.rs`, `crates/engines/lopdf-ops/src/lib.rs`)**: Worker now resolves `AppPaths::from_environment().temp_root` instead of hardcoding `%TEMP%\Quirewise`; `LopdfStructure::load` now enforces `MAX_OBJECTS` (`5_000_000`) matching `SafetyLimits` with `regression_object_limit_rejects_excessive_objects` and `regression_malformed_and_cyclic_pdf_fail_cleanly`.
7. **[LOW/MEDIUM] Signature Atomic Durability & CI Least Privilege (`crates/infrastructure/src/signatures.rs`, `.github/workflows/release.yml`)**: Added `File::sync_all()` before atomic signature rename; scoped `.github/workflows/release.yml` global permissions to `contents: read` (granting `contents: write` exclusively to `publish`).

### Remaining Open Risks (Not Auto-Patched / Architecture or Release Decisions)
- **[BLOCKER - Release Infrastructure] Empty Component Trust Key & `.invalid` URL (`crates/infrastructure/trust/components.pub`, `infrastructure/src/components.rs:129`)**: Component downloads fail intentionally with `QW-COMPONENT-VERIFY-FAILED` until real Ed25519 public key and HTTPS origin are provisioned.
- **[BLOCKER - Authenticode Signing] Unsigned Release Artifacts (`release/`, `scripts/release/sign.ps1`)**: Current installers on disk (`release/*.msi`, `release/unsigned/*`) are unsigned and predate this audit's fixes.
- **[HIGH - Privacy / Breaking Storage Schema] Plaintext Passwords in Recipes (`crates/domain/src/recipe.rs`, `docs/project/open-questions.md`)**: `Protect` (`user_password`, `owner_password`) and `DigitalSign` (`pfx_password`) secrets serialize unencrypted into `recipes.json` and exported JSON files, contradicting `docs/legal/PRIVACY.md`. Fixing via DPAPI envelope encryption + stripped export secrets requires owner product sign-off.
- **[MEDIUM - Defense-in-Depth Sandbox] Worker Job Object Token Scope (`crates/worker/src/job_object.rs`)**: Job Objects cap memory, CPU, and UI/desktop access, but worker runs under full current-user token without AppContainer / Restricted Token or handle-inheritance filtering (`PROC_THREAD_ATTRIBUTE_HANDLE_LIST`).

---

## 4. Verdict Rationale

Quirewise exhibits strong defensive engineering: `#![forbid(unsafe_code)]` across desktop, domain, application, CLI, and pure-Rust engines; sanitized command IPC without `shell` or `fs` plugins; strict CSP; non-destructive `AtomicFileStore`; and comprehensive unit/integration test discipline. Fixing the 7 confirmed code/workflow flaws raised code-level assurance substantially. However, because binaries are unsigned, component trust keys are blank, plaintext recipe passwords persist on disk, and ARM64 / clean-VM / SCA / fuzzing runtime verification remains unexecuted locally, Quirewise is **READY FOR INTERNAL TESTING** only and **BLOCKED FOR PUBLIC PRODUCTION RELEASE** until the conditions in [PRODUCTION_READINESS.md](PRODUCTION_READINESS.md) are closed.
