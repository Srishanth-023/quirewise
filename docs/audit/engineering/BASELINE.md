# Engineering Baseline

- **Git Commit (Start of Audit)**: `38f75a1` (clean working tree; local UX & release-note improvements already committed/present)
- **Toolchains**:
  - `rustc 1.99.1 (58cf8f9c3 2026-10-13)` / `cargo 1.99.1`
  - `node v24.18.0` / `pnpm 12.14.0`
  - `Flutter 3.44.5` (channel stable) / `Dart 3.12.2`
- **Registered Tools (`ToolId::ALL`)**: `69` tools across `9` groups (`Organize`, `Optimize`, `ConvertToPdf`, `ConvertFromPdf`, `Edit`, `Forms`, `Security`, `Intelligence`, `Validation`).
- **Baseline Automated Tests**:
  - Rust workspace (`cargo test --workspace --locked`): `64` test suites, `1,345` passed, `0` failed, `0` ignored.
  - Desktop UI (`vitest`): `26` files, `187` passed, `0` failed.
  - Android Mobile (`flutter test`): `8` passed, `0` failed.
  - Release Scripts (`Test-ReleaseScripts.ps1`): `29` passed, `0` failed.
  - **Total Baseline Passing**: `1,569` automated tests.
- **Missing Optional CLI Audit Tools**: `cargo-deny`, `cargo-audit`, `cargo-machete`, `cargo-llvm-cov`, `cargo-tarpaulin` are not installed in this local environment.
