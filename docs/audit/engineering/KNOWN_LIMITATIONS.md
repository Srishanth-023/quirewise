# Known Limitations & Remaining Release Blockers

1. **Component Trust Key & Manifest Origin (P0 Release Blocker - Existing)**: `crates/infrastructure/trust/components.pub` and `DEFAULT_MANIFEST_URL` (`components.invalid`) remain intentionally unprovisioned until production signing keys and CDN hosting are configured.
2. **Authenticode / Play App Signing Keys (P0 Release Blocker - Existing)**: Local builds run without production EV/OV Windows Authenticode certificates or Play upload keystore (`android/key.properties`).
3. **Plaintext Recipe Secrets on Disk (P0 Privacy - Existing)**: `crates/domain/src/recipe.rs` still serializes `Protect` / `DigitalSign` secrets in `recipes.json` until DPAPI sealing + export stripping is approved.
4. **Physical Device & Tooling Gaps (`NOT TESTED` / `BLOCKED`)**:
   - Windows 11 ARM64 hardware execution (`verify-arm64.ps1`), physical Android battery/thermal profiling, and live TalkBack/Narrator traversal were not executed in this environment.
   - `cargo-audit`, `cargo-deny`, `cargo-machete`, and `cargo-llvm-cov` were not installed locally.
