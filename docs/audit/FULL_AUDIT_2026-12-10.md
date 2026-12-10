# Quirewise Full Audit: Desktop and Mobile

**Date:** 2026-12-10
**Version audited:** 1.2.0 (source on `main`, commit `23d2750`). The newest built artifacts in `releases/` are 1.1.0.
**Scope:** Windows desktop app (Tauri 2 + Svelte 5 + Rust worker), Android app (Flutter + Kotlin + Rust bridge), the shared Rust core, packaging and release scripts, CI workflows.
**Method:** Gates run on this machine, code and configuration review, inspection of the built artifacts. Each finding says how it was established. Items that could not be tested are listed in section 9; nothing there is claimed as passing.
**Builds on:** the 2026-12-02 desktop audit set in `docs/audit/` (which did not cover mobile). Its open items are re-checked in section 6.

---

## 1. Verdict

| Product | Verdict | Why |
| --- | --- | --- |
| Desktop | **Internal and beta use. Not ready for general release.** | Installers are unsigned, the on-demand component channel is not provisioned, and the newest built installers (1.1.0) predate the OCR fix. Code quality and security design are strong. |
| Mobile | **Sideload beta only. Not ready for a store.** | Release builds are signed with the debug key because no release keystore exists. Test coverage is thin for the amount of code. Otherwise the security posture is good. |

Neither verdict reflects a defect in the core PDF engines. All blockers are release, signing and verification gaps.

---

## 2. Summary of findings

| ID | Area | Severity | Finding | Status |
| --- | --- | --- | --- | --- |
| R-01 | Release | **High** | Built 1.1.0 artifacts predate this week's fixes (working OCR, image OCR, 48 MB arm64 APK) | Open: rebuild needed |
| D-01 | Desktop | **High** | Installers and portable zips are unsigned | Open (carried over) |
| D-02 | Desktop | **High** | Component trust key is empty and manifest URL is `components.invalid`, so on-demand components cannot install | Open (carried over) |
| M-01 | Mobile | **High** | Release builds are signed with the debug key; the Gradle config silently falls back to it | Open |
| D-03 | Desktop | Medium | `cargo-deny` and `cargo-audit` not installed or run locally; CI results not verified | Open |
| D-04 | Desktop | Medium | Worker is confined by a Job Object only, with no restricted token or handle filtering | Open (carried over, not re-tested) |
| M-02 | Mobile | Medium | Test coverage is thin: 9 Dart tests, no instrumented tests, no Kotlin tests | Open |
| M-03 | Mobile | Medium | Mobile docs contradict the code (OCR "planned", tessdata "downloads" with no INTERNET permission) | Open |
| M-04 | Mobile | Low | OCR word confidence is a hard-coded 95.0, not a measured value | Open |
| M-05 | Mobile | Low | OCR covers English and Latin scripts only, unlike desktop | Open (known limit) |
| D-05 | Desktop | Low | GitHub Actions are pinned to tags, not commit SHAs | Open (carried over) |
| D-06 | Desktop | Low | The arm64 installer carries x64 Tesseract (emulated); untested on Arm hardware | Open |
| D-07 | Desktop | Low | `unsafe` appears in more files than the earlier audit recorded; not re-reviewed | Open |
| X-01 | Desktop | Fixed | Installers dropped `libcurl.dll`, so bundled Tesseract could not start | Fixed in `ba71232` |
| X-02 | Both | Fixed | Plaintext passwords in saved or exported recipes (earlier REM-10) | Resolved in code; see 6 |
| X-03 | Mobile | Fixed | arm64 APK carried x86_64 native libraries (94.9 MB) | Fixed in `745bfe0` (48.5 MB) |
| X-04 | Both | Fixed | OCR rejected images | Fixed in `33bdca3` |

---

## 3. Evidence: quality gates run for this audit

| Check | Result |
| --- | --- |
| `cargo fmt --all --check` | Clean |
| `cargo clippy --workspace --all-targets -- -D warnings` | Clean |
| `cargo test --workspace` | 1,357 passed in 65 suites, 0 failed, none ignored |
| `scripts/checks/check-deps.ps1` (layer boundaries) | OK |
| UI `svelte-check` | 453 files, 0 errors, 0 warnings |
| UI `eslint` + `visual-lint` | Clean |
| UI `vitest` | 187 passed in 26 files (includes axe accessibility checks) |
| `pnpm audit --prod` | No known vulnerabilities |
| `flutter analyze` | No issues |
| `flutter test` | 9 passed |
| `flutter pub outdated` | Two transitive packages locked behind resolvable versions, one constrained older than resolvable. No advisory tool exists for pub. |
| OCR end to end (real JPEG, debug `qw`) | Searchable PDF and text output both correct |

Not run: `cargo deny`, `cargo audit`, fuzzing, release-mode benchmarks, any Android device or emulator run, Tauri end-to-end, clean-VM install. See section 9.

---

## 4. Desktop audit

### 4.1 Architecture

- Four-layer structure (domain, application, engines and infrastructure, worker) is enforced by `check-deps.ps1`, which passes. Untrusted PDF parsing runs only in the worker process.
- Thirteen engine adapters sit behind ports (PDFium, qpdf, lopdf-ops, Tesseract, raster, export, CMS signing, WebView2 HTML, Office and LibreOffice, veraPDF, llama.cpp, Ghostscript plugin). The AGPL Ghostscript path is an opt-in feature and the `deny.toml` bans AGPL engines in the core.
- `panic` is left at unwind because the job queue catches panics (`catch_unwind` in `infrastructure/src/queue.rs`). Correct for this design.

### 4.2 Security surface

| Control | Observation | Basis |
| --- | --- | --- |
| WebView policy | CSP is `default-src 'self'` with `object-src 'none'`, `frame-src 'none'`, `base-uri 'none'`, and `connect-src` limited to the IPC origin | `tauri.conf.json` |
| Tauri capabilities | One capability, `core:default`, window `main` only | `capabilities/default.json` |
| Network | No telemetry. Network use is limited to component downloads and consented signature or AI features. Earlier audit fixed redirect and private-address (SSRF) handling | Earlier audit plus code review of `web.rs` references |
| Worker isolation | Job Object limits memory, CPU and UI access. No restricted token or AppContainer | `job_object.rs`; see D-04 |
| Secrets | Recipe export strips passwords and signing credentials (`Recipe::strip_secrets`); recipe store is built with a DPAPI-backed vault (`state.rs:121`) | Code reading, no runtime test |
| Component install | Requires SHA-256 and Ed25519 signature; fails closed while the key is empty | `components.rs`, `trust/components.pub` |
| Native binaries | Pinned versions and hashes in `scripts/native-pins.json`; never committed (`vendor/` is gitignored) | Scripts |
| Unsafe code | Present in `infrastructure/dpapi.rs` (4), `worker/job_object.rs` (6), `sign-cms/store.rs` (13, plus 4 in tests), `mobile-bridge/jni_worker.rs` (1), generated `frb_generated.rs` (16), and one match each in `domain/components.rs` and `infrastructure/components.rs` | grep, not individually reviewed |

### 4.3 Packaging and release

- `stage-installer.ps1` now keeps every Tesseract library, requires English data, and starts the staged program as a check (X-01). The earlier script dropped `libcurl.dll`, so a copy of Tesseract in any installer built before `ba71232` could not start.
- The 1.1.0 arm64 installer carried no Tesseract at all (31.1 MB staged versus 53.4 MB for x64).
- Artifacts are unsigned (`signing_status: unsigned` in `releases/desktop/1.1.0/release.json`).

### 4.4 UX

- This week's redesign added a three-pane workspace, flat home rows and plainer Compress options. Axe checks pass.
- Not done: full-width top bar and left navigation restyle, and a result summary line (job data has no before and after sizes).
- A fully text-bearing PDF now returns the document unchanged for OCR instead of failing.

### 4.5 Desktop findings

**D-01 (High) Unsigned installers.** Windows SmartScreen will warn on every install, and nothing proves the build came from the project. Provide an Authenticode certificate or Azure Trusted Signing, run `scripts/release/sign.ps1`, and verify the signed output before publishing.

**D-02 (High) Components channel not provisioned.** `trust/components.pub` is 1 byte and `DEFAULT_MANIFEST_URL` is `https://components.invalid/v1/components.json`. Every on-demand component (extra OCR languages, veraPDF, llama.cpp, Ghostscript) fails closed with a verification error. English OCR no longer depends on this because it is bundled. Provision the key and host, and add expiry and sequence checks against rollback.

**D-03 (Medium) Dependency tooling not run.** Neither `cargo-deny` nor `cargo-audit` is installed here, so license policy and RUSTSEC advisories were not re-checked. `.github/workflows/audit.yml` exists, but its latest results were not reviewed. `deny.toml` carries one ignored advisory (RUSTSEC-2023-0071, `rsa` timing) with a stated reason.

**D-04 (Medium) Worker confinement.** Carried from the earlier audit and not re-tested. Add a restricted token or low integrity level where the engine allows it, and restrict handle inheritance.

**D-05 (Low) Actions pinned to tags.** None of the five workflows pins an action to a commit SHA.

**D-06 (Low) arm64 OCR under emulation.** Functionally equal, slower. A native build needs `scripts/fetch/build-tesseract.ps1` with vcpkg. Untested on Arm hardware.

**D-07 (Low) `unsafe` inventory.** The earlier audit recorded three OS-boundary files. The tree now has more (CNG signing store, JNI, generated bridge code). Review each block and keep a documented allowlist.

---

## 5. Mobile audit

### 5.1 Architecture

- Flutter (Riverpod, go_router) over a Rust bridge (`flutter_rust_bridge` 2.13.0) that shares the core crates. About 8.9k lines of Dart and Kotlin.
- PDF parsing runs in `PdfWorkerService`, declared `isolatedProcess="true"` and not exported.
- OCR uses the bundled Google ML Kit Latin recognizer through a callback from the Rust adapter (`ocr_android.rs`).

### 5.2 Security surface

| Control | Observation | Basis |
| --- | --- | --- |
| Permissions | Merged release manifest requests only `USE_BIOMETRIC`, `USE_FINGERPRINT` and an app-signature receiver permission. `INTERNET`, `ACCESS_NETWORK_STATE` and `AD_ID` are removed | Merged manifest in `apps/mobile/build` |
| Network | No network capability at all; `usesCleartextTraffic="false"` | Manifest |
| Backup | `allowBackup="false"` | Manifest |
| Exported components | Main activity only (PDF VIEW and SEND). `FileProvider` and worker service not exported. `ProfileInstallReceiver` is exported but protected by the `DUMP` permission, which is the standard AndroidX setup | Merged manifest |
| FileProvider paths | Cache sub-folders `stage/` and `inputs/` only | `file_paths.xml` |
| Input staging | Content URIs are copied to `cache/inputs/<uuid>/<name>` with a 2 GB cap and a name sanitizer that rejects empty, `.` and `..` | `SafBridgePlugin.kt` |
| Output saving | MediaStore Downloads on modern Android, unique names, partial entry removed on failure | `SafBridgePlugin.kt` |
| Key storage | AES-GCM key in Android Keystore | `SafBridgePlugin.kt` |
| Native hardening | 16 KB ELF page alignment verified by `build-rust.ps1`; R8 minify and resource shrinking on in release | Scripts, `build.gradle.kts` |
| Telemetry | ML Kit ships Google data-transport classes, but without `INTERNET` they cannot send. Re-adding that permission later would need review | Merged manifest |
| SDK levels | `minSdk` 26, `targetSdk` 36 | `build.gradle.kts` |

### 5.3 Size (this session)

| Build | Before | After |
| --- | --- | --- |
| arm64 APK | 94.9 MB | 48.5 MB |
| Universal APK | 114.4 MB | 97.7 MB |
| AAB | 68.6 MB | 61.3 MB |

Remaining weight: Flutter engine 11.6 MB, ML Kit OCR 11 MB per ABI, Rust bridge 11.3 MB (arm64), PDFium 6.5 MB, app code 6.5 MB. The Rust bridge is built size-optimized with full LTO and was not run on a device after that change.

### 5.4 Mobile findings

**M-01 (High) Debug-signed releases.** `releases/mobile/1.1.0/release.json` reports `debug-signed-no-release-keystore`. `apps/mobile/android/key.properties` does not exist, and `build.gradle.kts` falls back to the debug signing config when it is missing, so a release build never fails to warn. A store will reject such a build, and later updates must use the same key. Create an upload key, store it outside the repository, and make the release build fail when it is absent.

**M-02 (Medium) Thin tests.** 9 Dart tests (home, onboarding, compress presets) cover about 8.9k lines. `src/` has no `androidTest`, and the Kotlin code (staging, SAF, worker client) has no tests. Add Kotlin unit tests for `sanitizeName` and staging limits, and at least one instrumented smoke test per release.

**M-03 (Medium) Docs out of date.** `docs/mobile/FEATURE_PARITY_MATRIX.md` still lists OCR as planned and needing NDK Tesseract. `docs/mobile/COMPONENT_MANAGEMENT.md` describes tessdata downloads, which cannot happen without `INTERNET`. Update both to describe bundled ML Kit and no downloads.

**M-04 (Low) Fabricated confidence.** `AndroidOcrEngine::words` sets `confidence: 95.0` for every word. Use the recognizer's value if exposed, or document it as unknown so that downstream checks do not trust it.

**M-05 (Low) OCR language scope.** `languages()` returns only `eng`. The Latin recognizer reads other Latin-script languages but not CJK, Arabic or Indic scripts. State this in the app, since desktop offers many more.

**Not verified (no device run):** cleanup of `cache/inputs` after use, behaviour on low-memory phones with 2 GB inputs, biometric lock flow, and camera capture.

---

## 6. Status of the earlier desktop audit items

| Earlier ID | Item | Now |
| --- | --- | --- |
| REM-01 to 07 | OCSP, HTML file access, component paths, SSRF, System32 paths, worker temp, CI permissions | Fixed earlier with regression tests; the 1,357-test run still passes |
| REM-08 | Component trust key | Still open (D-02) |
| REM-09 | Signing | Still open (D-01) |
| REM-10 | Plaintext recipe secrets | Resolved in code: export strips secrets, store takes a vault. Not runtime-tested here |
| REM-11 | ARM64 and clean-VM checks | Still not run |
| REM-12 | Audit and fuzz tools | Still not run locally (D-03) |
| REM-13 | Worker token scope | Still open (D-04) |
| REM-16 | Actions pinned to SHAs, notices | Actions still unpinned (D-05); notices not re-checked |

---

## 7. Cross-cutting observations

- **Process:** AGENTS.md rules (Conventional Commits, no em dash, tokens-only UI, regression test per fix) were followed in this session's work. 60 commits in history.
- **Docs and code drift** is the main recurring risk: mobile docs (M-03) and the earlier audit's version and crate counts no longer match the repository.
- **Shared core** means a defect fixed in a Rust engine helps both apps, but the mobile build re-compiles it with different flags (size profile), so engine tests run in the default profile do not exercise the shipped mobile binary.

---

## 8. Recommended actions

| Priority | Action | Closes |
| --- | --- | --- |
| P0 | Rebuild desktop and mobile with `build-desktop.ps1` and `build-mobile.ps1` from current `main`; install the desktop build and run an OCR job; install the APK on a phone | R-01, X-01 to X-04 |
| P0 | Obtain a code-signing certificate and an Android upload key; make release scripts fail without them | D-01, M-01 |
| P0 | Provision the component key and manifest host, or hide remote components until ready | D-02 |
| P1 | Install `cargo-deny` and `cargo-audit`; run them and read the latest CI audit result | D-03 |
| P1 | Add Kotlin unit tests, an instrumented smoke test and more Flutter widget tests | M-02 |
| P1 | Smoke test on a real Windows 11 Arm machine and a clean Windows VM (install, upgrade, uninstall, OCR) | D-06, section 9 |
| P2 | Update mobile docs; stop reporting fixed OCR confidence | M-03, M-04 |
| P2 | Pin Actions to SHAs; inventory `unsafe` blocks | D-05, D-07 |
| P3 | Restricted-token worker; native arm64 Tesseract | D-04, D-06 |

---

## 9. Not tested or not verified

- `cargo deny`, `cargo audit`, and any fuzzing campaign.
- Any run of the Android app (device or emulator), including the size-optimized Rust bridge.
- The desktop app as a built, installed program (only dev-mode browser views and command-line runs this session).
- Windows 11 Arm hardware, a clean Windows VM, SmartScreen, scanners, screen readers.
- Release-mode performance and long-run memory behaviour.
- GitHub Actions run history and the published release workflow.
- Legal files (`THIRD_PARTY_NOTICES.md`, SBOM generation) were not re-checked.
- This audit is a point-in-time engineering review. It supports, and does not replace, security review and management approval before release.
