# Quirewise Supply Chain and Dependency Audit

**Audit Date:** 2026-12-02
**Lockfiles Verified:** `Cargo.lock` (locked build/test), `apps/desktop/ui/pnpm-lock.yaml`
**SCA Tools Run:** `pnpm audit --prod`, `pnpm audit` (full dev tree), `cargo metadata --format-version 1 --locked`, `scripts/checks/check-deps.ps1`
**SCA Tools Unavailable Locally (`NOT TESTED`):** `cargo-audit`, `cargo-deny`, `cargo-geiger`, `osv-scanner`, `semgrep`, `gitleaks`, `trivy`, `syft`, `scorecard`

---

## 1. Rust Ecosystem Dependency Posture

Running `cargo metadata --format-version 1 --locked` across the workspace resolved **695 packages**:
- **20 workspace crates** (version `0.1.0`, Rust 2024 edition, `rust-version = "1.99"`)
- **675 external transitive crates** pinned strictly in `Cargo.lock`.

Key security-sensitive external Rust dependencies in use:
- **PDF & Image Parsing**: `lopdf 0.45.0` (patched/maintained stream limits), `tiff 0.11.3`, `image 0.25`, `png`, `jpeg`, `zip 9`.
- **Cryptography & PKI**: `x509-cert`, `x509-ocsp`, `cms`, `p12-keystore`, `rsa`, `p256`, `p384`, `sha1`/`sha2`, `minisign-verify 0.3` (uses pure-Rust Ed25519 signature verification for components). Notice RSA PKCS#1 v1.5 signature verification (`rsa` crate) is present solely for X.509/CMS PDF signature verification (Marvin timing side-channel applies mainly to RSA decryption/signing; still tracked via RustSec advisories once `cargo-audit` runs).
- **Networking & IPC**: `ureq 3.4.2` (`native-tls-no-default`, Windows Schannel TLS stack), `tungstenite` (WebSocket solely on `ws://127.0.0.1` for Chromium DevTools CDP).
- **Desktop Framework**: `tauri 2` + `tauri-plugin-dialog` (no `shell`, `fs`, `http`, or `updater` plugins).

### Local SCA Status
- `.github/workflows/audit.yml` runs `cargo audit`, `cargo deny check`, and `pnpm audit --prod` in CI.
- **Local Machine Gap**: Neither `cargo-audit` nor `cargo-deny` is installed on the audit workstation; therefore live RustSec CVE matching against `Cargo.lock` (`RUSTSEC-2024-*` through `2026-*`) is **NOT TESTED** locally and must be verified via CI or installing `cargo-audit`/`cargo-deny` before release.

---

## 2. Frontend (`apps/desktop/ui`) NPM Supply Chain

Verified with `pnpm -C apps/desktop/ui`:
- **Production Audit (`pnpm audit --prod`)**: **0 vulnerabilities** (`No known vulnerabilities found`). Production bundle embeds **8 runtime packages** (`@tauri-apps/api`, `@fontsource/ibm-plex-sans`, `@fontsource/ibm-plex-mono`, `@phosphor-icons/core`, `intl-messageformat`, and `@formatjs/*`).
- **Full Tree Audit (`pnpm audit`)**: **3 advisories**, ALL restricted strictly to dev/lint/build dependencies (`eslint`, `flat-cache` -> `minimatch`):
  1. `cross-spawn <7.1.0` (Critical, command-line escaping on Windows/Unix inside dev tooling).
  2. `minimatch <11.0.8` (2 Moderate ReDoS advisories inside ESLint/tooling globbing).
  - None of these dev packages ship in `apps/desktop/ui/dist` or the compiled `quirewise.exe` desktop binary. Upgrading ESLint / dev lockfile before GA is recommended.

---

## 3. Vendored Native Binaries & CI/CD Supply Chain

### 3.1 Pinned Native Downloads (`scripts/native-pins.json`)
`scripts/lib/Fetch-Pinned.ps1` verifies SHA-256 hashes before unpacking pinned upstream dependencies (`pdfium` b8700, `qpdf` 12.4.2, `tesseract` 5.5.0, `verapdf` 1.30.3, `llama-cpp` b8700, `smollm2-360m-instruct` Q8_0 GGUF).

### 3.2 `vendor/` Footprint and Extra Binaries (`685.3 MB`, 765 files)
Inspection of `vendor/` on the workstation identified unused binaries shipped in upstream archives that should be excluded when building `.qwpkg` component packages or installers:
- `vendor/tesseract/x64/`: contains `libcurl.dll` (738 KB), `libssl-3-x64.dll`, `libcrypto-3-x64.dll`, `archive.dll` alongside `tesseract.exe`. Ensure Quirewise component `.qwpkg` packagers strip unused networking DLLs where `tesseract.exe` does not require them at runtime, or confirm runtime dependency tree.
- `vendor/llama-cpp/x64/`: contains `ggml-rpc-server.exe`, `llama-batched-bench.exe`, `llama-cli.exe`, `llama-connect.exe`, etc. Only `llama-server.exe` + required GGML CPU DLLs should be packaged for optional `llama-cpp` component distribution.
- `vendor/pdfium` & `vendor/qpdf`: portable zip (`release/Quirewise-0.1.0-portable-x86_64.zip`) bundles `pdfium.dll`, `qpdf.exe`, `qpdf30.dll`, MSVC runtime DLLs, and license texts only (~54.7 MB uncompressed, 20.5 MB zipped).

### 3.3 GitHub Actions Hardening (`.github/workflows/`)
- **Fixed in `.github/workflows/release.yml`**: Top-level `permissions: contents: write` gave all build runners (x64 & ARM64) repository write privileges. Scoped root `permissions` to `contents: read` and assigned `contents: write` exclusively to the `publish` job.
- **Remaining CI Hardening Recommendation**: Actions across `ci.yml`, `audit.yml`, `fuzz.yml`, and `release.yml` use floating major version tags (`actions/checkout@v4`, `pnpm/action-setup@v4`, `actions/setup-node@v4`, `actions/upload-artifact@v4`, `dtolnay/rust-toolchain@stable`) instead of full 40-character commit SHAs. Pinning all GitHub Actions to immutable commit SHAs is recommended prior to public tagged releases.
- `deny.toml` inspects `[advisories]`, `[licenses]` (matching allowlist of MIT/Apache/BSD/Zlib/ISC/Unicode/Unlicense + MPL-2.0 exceptions for `cssparser`/`selectors`/`option-ext`/`dtoa-short`), `[bans]` (multiple-version warnings), and `[sources]` (`unknown-registry = "deny"`, `unknown-git = "deny"`).
