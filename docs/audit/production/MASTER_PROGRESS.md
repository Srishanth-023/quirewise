# Production readiness: master progress

Continue from this file. Statuses: NOT STARTED, IN PROGRESS, IMPLEMENTED (code done, not verified end to end), VERIFIED, PARTIALLY VERIFIED, FAILED, BLOCKED, NOT APPLICABLE. "Implemented" never means "verified".

## Baseline (2026-12-10)

| Item | Value | Evidence |
|---|---|---|
| Branch / last commit | `main` at `23d2750`, plus uncommitted work listed below | `git log` |
| Desktop version | 1.2.0 | `apps/desktop/src-tauri/tauri.conf.json` |
| Android version | 1.2.0+5 | `apps/mobile/pubspec.yaml` |
| Newest built releases | 1.1.0 (stale: predate the OCR, image-OCR and size fixes) | `releases/` |
| Registered tools | 68 in the shared registry (the "69" figure is historical; reconcile in the tool matrix) | `docs/mobile/FEATURE_PARITY_MATRIX.md` |
| Tests at audit time | Rust 1,357 pass (1,358 now), UI 187 pass, Flutter 9 pass, no Android instrumentation tests | `docs/audit/FULL_AUDIT_2026-12-10.md` |
| Android arm64 APK | 48.5 MB (release, measured) | `flutter build apk --release --target-platform android-arm64` |
| Android signing | No release key configured on this machine; release packaging now refuses to build without one | `build.gradle.kts` |
| Component trust | `components.pub` empty, manifest URL placeholder | audit D-02 |
| Environment limits | No Android device or emulator run this session, no Windows ARM64 hardware, no signing certificate, no clean VM | n/a |

## Workstreams

| WS | Topic | Status | Notes |
|---|---|---|---|
| 1 | Remaining audit findings | IN PROGRESS | See ledger below |
| 2 | Build, install, runtime verification | NOT STARTED | Needs devices and clean Windows VMs |
| 3 | Component trust | NOT STARTED | Needs production key decision (D-02) |
| 4 | Worker sandboxing | NOT STARTED | Job Object only today (D-04); design needed |
| 5 | Native E2E and coverage | NOT STARTED | |
| 6 | Multilingual OCR | NOT STARTED | Evaluate engines before changing the working paths |
| 7 | Performance | NOT STARTED | Baseline numbers needed first |
| 8 | OS integration | NOT STARTED | |
| 9 | Secure updates | NOT STARTED | |
| 10 | UI/UX and accessibility | NOT STARTED | |
| 11 | Licensing and SBOM | NOT STARTED | `scripts/release/sbom.ps1` exists |
| 12 | Website | NOT STARTED | |
| 13 | Final verification | NOT STARTED | |

## Ledger: workstream 1

| ID | Requirement | Platform | Status | Files | Verification | Next |
|---|---|---|---|---|---|---|
| M-01 | No silent debug-signing fallback | Android | VERIFIED (gate) | `apps/mobile/android/app/build.gradle.kts`, `scripts/build-mobile.ps1`, `docs/mobile/BUILD_AND_RELEASE.md` | Release build without key fails with the fix text; with `QUIREWISE_ALLOW_DEBUG_SIGNING=1` builds a 48.5 MB APK. Not yet verified with a real release keystore, and no post-package certificate check | Provide an upload key; add `apksigner verify` step to the build script; plan migration for users on debug-signed APKs (they must uninstall: signature differs) |
| M-03 | Stale Android docs | Android | IMPLEMENTED | `docs/mobile/{ENGINE_COMPATIBILITY,COMPONENT_MANAGEMENT,BUILD_AND_RELEASE,DEVICE_COMPATIBILITY,ANDROID_INFRASTRUCTURE,FEATURE_PARITY_MATRIX}.md` | Read back; `FEATURE_PARITY_MATRIX` per-tool status still stale (banner added) | Generate the matrix from `availability.rs` |
| M-04 | No fabricated OCR confidence | Shared, Android | VERIFIED | `crates/application/src/ports.rs`, `crates/mobile-bridge/src/ocr_android.rs`, `crates/engines/ocr-tesseract/src/lib.rs`, `crates/application/src/tools/export.rs` | `OcrWord.confidence` is now `Option<f32>`; test `regression_android_ocr_does_not_invent_confidence`; affected crates' tests pass | Surface "unknown" in any UI that shows confidence (none found in Rust) |
| D-05 | Pin GitHub Actions | CI | IMPLEMENTED | `.github/workflows/*.yml`, `scripts/checks/check-action-pins.ps1` | Script passes locally; step added to `ci.yml`; a pushed run has not been seen. SHAs were resolved today from the floating major tags, so the comment is the major tag only | Dependabot (already configured for actions) keeps them current |
| D-03 | Rust dependency audits | CI | VERIFIED (local) | `deny.toml`, `.github/workflows/audit.yml`, `Cargo.lock` | Installed cargo-deny 0.22.3 and cargo-audit 0.23. Found 8 vulnerabilities; patched cookie, ctutils, serde_json, url (and yanked serde, pin-project-lite, async-executor) by `cargo update`. `cargo deny check` all ok; `cargo audit` exit 0 with two reasoned exceptions (rsa, crypto-bigint) and 8 warnings (Linux-only GUI crates, ttf-parser unmaintained, chrono, rustix yanked). Workspace tests 1,358 pass. CI run not seen | Replace ttf-parser; watch elliptic-curve 0.14; review the 8 warnings |
| D-07 | Unsafe inventory | Shared | IMPLEMENTED | `docs/audit/UNSAFE_CODE_INVENTORY.md`, `crates/infrastructure/src/dpapi.rs`, `crates/engines/sign-cms/src/store.rs` | Manual review of every site; two fixes (DPAPI output wipe, legacy CryptoAPI handle release) compiled and the Windows workspace tests pass; no test reaches the legacy-provider path | JNI `catch_unwind`; Windows tests for the fixes |
| R-01 | Rebuild current artifacts | Both | NOT STARTED | `scripts/build-*.ps1` | | Needs release signing decision first; do not publish |
| D-01 | Windows signing | Desktop | NOT STARTED | `scripts/release/sign.ps1` exists | | Needs certificate |
| D-02 | Component trust key | Desktop | NOT STARTED | | | Generate key pair outside the repo; commit public key only |
| D-04 | Worker confinement | Desktop | NOT STARTED | `crates/worker/src/job_object.rs` | | Design: restricted token, low integrity, AppContainer feasibility |
| M-02 | Android tests | Android | NOT STARTED | | | Kotlin unit tests, instrumentation, process death |
| M-05 | Android OCR languages | Android | NOT STARTED | | | Engine evaluation (WS6) |
| D-06 | ARM64 Tesseract | Desktop | BLOCKED | | | Needs ARM64 hardware to verify |

## External prerequisites seen so far

Windows code-signing certificate; Android upload or release keystore; production component and updater signing keys; component hosting; Windows ARM64 device; physical Android devices; clean Windows VM; legal review. None is provisioned.
