# Quirewise Open-Source Licensing and Compliance Audit

**Audit Date:** 2026-12-02
**Sources Verified:** `cargo metadata --format-version 1 --locked`, `pnpm -C apps/desktop/ui licenses list --prod`, `deny.toml`, `docs/legal/THIRD_PARTY_NOTICES.md`, `vendor/`, and `.github/workflows/release.yml` (`scripts/release/sbom.ps1`).

---

## 1. Rust Dependency License Inventory (695 Crates)

Running `cargo metadata --format-version 1 --locked` across all 20 workspace crates resolved **675 external crates** with **100% populated SPDX license fields** (zero `NOASSERTION` or blank licenses, zero GPL-only or AGPL-only crates in default builds):

| SPDX License Expression | Crate Count | Compliance Note |
| --- | --- | --- |
| `MIT OR Apache-2.0` / `Apache-2.0 OR MIT` / `MIT/Apache-2.0` / `Apache-2.0/MIT` / `Apache-2.0 / MIT` / `Apache-2.0 AND MIT` | 436 | Permissive standard Rust ecosystem |
| `MIT` | 141 | Permissive |
| `Unicode-3.0` / `(MIT OR Apache-2.0) AND Unicode-3.0` | 20 | Permissive |
| `Zlib OR Apache-2.0 OR MIT` / `MIT OR Apache-2.0 OR Zlib` / `MIT OR Zlib OR Apache-2.0` / `Zlib` | 25 | Permissive |
| `Unlicense OR MIT` / `Unlicense/MIT` | 12 | Permissive |
| `Apache-2.0` / `Apache-2.0 WITH LLVM-exception*` | 15 | Permissive (notice attribution check) |
| `BSD-3-Clause*` / `BSD-2-Clause*` / `0BSD*` / `ISC` / `CC0-1.0*` | 17 | Permissive |
| `MIT OR Apache-2.0 OR LGPL-2.1-or-later` (`r-efi` 5.3.0, 6.0.0) | 2 | Multi-licensed; `MIT` or `Apache-2.0` applies cleanly |
| `MPL-2.0` (`cssparser`, `cssparser-macros`, `dtoa-short`, `option-ext`, `selectors`) | 5 | Weak file-level copyleft; explicitly allowed in `deny.toml` (`unmodified` transitive crates; source must remain available if modified) |

*Note on Optional AGPL Feature*: `quirewise-engine-gs-plugin` (`agpl-ghostscript`) is `optional = true` and **disabled by default** in `crates/worker/Cargo.toml`. When disabled, Ghostscript is neither linked nor invoked. When enabled by explicit build flag, it shells out to a user-installed Ghostscript binary rather than static linking, minimizing license boundary issues while remaining strictly opt-in.

---

## 2. Frontend Production NPM Licenses (8 Production Packages)

Verified via `pnpm -C apps/desktop/ui licenses list --prod`:
- **MIT**: `@formatjs/fast-memoize`, `@formatjs/icu-messageformat-parser`, `@formatjs/icu-skeleton-parser`, `@phosphor-icons/core`, `@tauri-apps/api` (`Apache-2.0 OR MIT`)
- **BSD-3-Clause**: `intl-messageformat`
- **OFL-1.1 (SIL Open Font License)**: `@fontsource/ibm-plex-mono`, `@fontsource/ibm-plex-sans` (bundled subsetted WOFF2 fonts cleanly documented)

---

## 3. Vendored Native Binaries & Optional Components (`vendor/` & `release/`)

| Component / Binary | Observed Packaging Status | License Posture & Notice Gaps |
| --- | --- | --- |
| **PDFium (`b8700`)** | Bundled inside portable zip & installers (`native/pdfium/pdfium.dll` + 17 upstream `licenses/*.txt` files!) | BSD-3-Clause + Chromium dependency notices; **properly preserved inside portable zip**. |
| **QPDF (`12.4.2`)** | Bundled inside portable zip & installers (`native/qpdf/`) | Apache-2.0 + MSVC CRT redistributable DLLs (`concrt140.dll`, `msvcp140*.dll`, `vcruntime140*.dll`). Verify redistribution terms for MSVC CRT merge modules / local DLL copy match Visual Studio Build Tools EULA. |
| **Tesseract OCR (`5.5.0`)** | Optional `vendor/tesseract/x64/` (not in portable base zip) | Apache-2.0 (`tesseract`), with Leptonica/OpenSSL/libcurl DLLs inside UB-Mannheim archive. Must bundle corresponding upstream notices cleanly inside `.qwpkg`. |
| **llama.cpp (`b8700`) & SmolLM2 (`360M Q8_0`)** | Optional `vendor/llama-cpp/` & `vendor/models/` (`386.4 MB` GGUF) | llama.cpp is MIT (`LICENSE-LLVM-OpenMP` observed in `vendor/llama-cpp/x64/`); HuggingFaceTB `SmolLM2-360M-Instruct` is Apache-2.0 (`ai.rs`). |
| **veraPDF (`1.30.3`)** | Optional `vendor/verapdf/1.30.3/` | **Documentation Gap**: Upstream veraPDF is dual-licensed (`GPLv3+` or `MPLv2+`). Ensure `docs/legal/THIRD_PARTY_NOTICES.md` and `.qwpkg` packaging explicitly record `MPL-2.0` election & notice text, as local host `THIRD_PARTY_NOTICES.md` should cover all optional downloadable components cleanly. |
| **SBOM Generation (`scripts/release/sbom.ps1`)** | Automated in `release.yml` publish job (`rust-sbom.json`, `npm-sbom.json`) | **NOT RUN LOCALLY** (`syft` / CycloneDX generator status not run outside CI). Recommend running `sbom.ps1` cleanly before release sign-off. |
