# Quirewise Installer and Packaging Security Report

**Audit Date:** 2026-12-02
**Inspected Artifacts & Scripts:** `build-msi.ps1`, `scripts/package/{stage-installer.ps1,make-portable.ps1}`, `scripts/release/{sign.ps1,sbom.ps1}`, `apps/desktop/src-tauri/{tauri.bundle.conf.json,installer/hooks.nsh}`, `.github/workflows/release.yml`, and `release/` pre-built outputs.

---

## 1. Installer & Portable Configuration Assessment

| Packaging Surface | Implementation Details Verified | Security / Operational Finding |
| --- | --- | --- |
| **Portable Distribution (`make-portable.ps1`)** | Places `quirewise.exe`, `quirewise-worker.exe`, `native\pdfium\`, `native\qpdf\`, `portable.flag`, docs (`LICENSE`, `PRIVACY.md`, `TERMS.md`, `THIRD_PARTY_NOTICES.md`) in flat portable zip (`20.49 MB`). | **Clean**, except pre-built `release/Quirewise-0.1.0-portable-x86_64.zip` predates this audit's fixes (including worker portable temp fix). Must be rebuilt before sharing. |
| **NSIS Installer (`tauri.bundle.conf.json`, `hooks.nsh`)** | Configures per-user or per-machine installation, registers `.pdf` file association cleanly with QuirewiseProgID (`open`), invokes explorer menu cleanup on uninstall (`--uninstall-explorer-menu`). | Wait: installer runtime install/upgrade/uninstall & Registry leftover checks on a clean Windows VM were **NOT TESTED**. |
| **WiX / MSI (`build-msi.ps1`)** | Stages binaries + resources and builds `.msi` bundle (~`20.9 MB`). | **Pre-built `.msi` files in `release/` are unsigned** (`signtool.exe` and `wix` are not installed on host). Per-machine `Program Files` MSI installs benefit from standard read-only ACLs, EXCEPT `NativePaths::from_environment()` still checks `QW_NATIVE_DIR` and ancestor walking in release builds! |
| **Authenticode Signing (`scripts/release/sign.ps1`)** | Supports PFX / timestamp signing (`QW_SIGN_PFX`, `QW_SIGN_PFX_PASSWORD`, `QW_SIGN_TIMESTAMP_URL`), checks signing config in CI, verifies signatures via `signtool.exe verify /pa`. | **Medium Config Weakness**: On Windows runner, PFX password is passed via command-line argument (`/p $password`) or env rather than certificate store/HSM (`signtool` CLI args can appear briefly in process telemetry/audit logs within CI). No EV/OV certificate is provisioned locally, leaving all existing binaries **UNSIGNED**. |
| **Component Update Trust (`trust/components.pub`)** | `ComponentManager` enforces Ed25519 minisign over HTTPS + SHA-256 checksums before zip unpacking. Fixed version path traversal and ADS bugs during audit. | **RELEASE BLOCKER**: `crates/infrastructure/trust/components.pub` is **empty (1 blank line)** and `DEFAULT_MANIFEST_URL` points to `https://components.invalid/v1/components.json`. Plus manifests lack an expiration timestamp or anti-rollback sequence number. |
| **Release CI Workflow (`.github/workflows/release.yml`)** | Builds signed NSIS x64 & ARM64 installers, computes `SHA256SUMS.txt`, runs `sbom.ps1`, creates draft GitHub Release verifying tag matches `tauri.conf.json` version. | **Fixed During Audit**: Scoped top-level `permissions: contents: read` with `contents: write` restricted strictly to `publish`. **Remaining Recommendation**: Pin third-party GitHub Actions (`checkout@v4`, `pnpm/action-setup@v4`, etc.) to immutable commit SHAs. |

---

## 2. Specific Pre-Ship Installer Security Actions Required

1. **Rebuild & Authenticode-Sign All Release Artifacts**: Current artifacts in `release/` are unsigned and compiled prior to this audit's security patches. Rebuild via signed CI (`release.yml`) or provisioned EV/OV hardware token / Azure Trusted Signing.
2. **Restrict `NativePaths` Lookup in Release Builds (`crates/infrastructure/src/native.rs:62-66`)**: Restrict `QW_NATIVE_DIR` override and ancestor directory walking (`take(7)`) to `cfg(debug_assertions)` or test mode so installed per-machine binaries (`Program Files\Quirewise`) cannot be redirected to attacker-supplied `pdfium.dll`/`qpdf.exe` via user environment variables.
3. **Verify `verapdf.bat` / External Component Upgrades**: Validate clean-VM install, upgrade (`0.1.0 -> next`), side-by-side portable extraction, and full uninstall registry cleanup (`hooks.nsh` + Explorer menu removal) before public shipment (`NOT TESTED` currently).
4. **Provision Production Component Signing Key & Anti-Rollback Metadata**: Populate `crates/infrastructure/trust/components.pub`, point `DEFAULT_MANIFEST_URL` to production TLS domain, add manifest `expires_at` / `sequence` anti-rollback checks, and strip unused DLLs (`libcurl.dll` in Tesseract / `ggml-rpc-server.exe` in llama-cpp) when generating `.qwpkg` bundles.
