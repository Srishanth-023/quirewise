# Quirewise Android - Licensing and Compliance Plan

1. **Application License**: Apache-2.0 / MIT aligned with Quirewise repository terms.
2. **Rust Core & Mobile Bridge**: Strictly permissive crates (`MIT`, `Apache-2.0`, `BSD-*`, `Unicode-3.0`, `Zlib`, `ISC`, plus existing approved unmodified `MPL-2.0` CSS crates in `deny.toml`).
3. **PDFium (`libpdfium.so`)**: BSD-3-Clause + Chromium third-party notices bundled inside APK assets and surfaced in Settings -> Open Source Licenses.
4. **Flutter / Dart Packages**: Prefer MIT / BSD / Apache-2.0 packages (`flutter_rust_bridge` MIT, `flutter_riverpod` MIT, `go_router` BSD-3, `drift` MIT, `freezed` MIT, `shared_preferences` BSD-3, `local_auth` BSD-3). Verify transitive licenses via `flutter pub deps` + SBOM.
5. **Excluded AGPL**: `agpl-ghostscript` feature is permanently disabled and omitted from `crates/platform-android` and `crates/mobile-bridge`.
6. **Optional Data Packs**: `tessdata_fast` (Apache-2.0) and `SmolLM2-360M-Instruct` (Apache-2.0) retain explicit license acceptance UI before download.
