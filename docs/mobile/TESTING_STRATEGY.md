# Quirewise Android - Testing Strategy

1. **Rust Shared Core & Android Adapter Unit Tests (`cargo test --workspace`)**:
   - Every portable adapter (`PdfiumWriter`, `LopdfSecurity`, `LopdfPackager`, `platform-android` stores/component verification, `mobile-bridge` DTO round-trips) tested deterministically with `test-support` PDFs.
   - Cross-platform parity tests verify identical page counts, extracted text, rotations, encryption verification, and redaction text removal between Windows desktop and portable/Android engines.
2. **Layer & Security Static Gates**:
   - `scripts/checks/check-deps.ps1` verifies `domain`, `application`, `platform-android`, `mobile-bridge`, and desktop isolation boundaries remain strict.
   - `visual-lint.mjs`, `cargo clippy --workspace --all-targets -- -D warnings`, `cargo fmt --all --check`, and `flutter analyze`.
3. **Flutter Unit & Widget Tests (`flutter test`)**:
   - Design system tokens, Riverpod providers, GoRouter navigation, SAF naming/validation, dynamic ToolRegistry schema forms, accessibility semantics & 48 dp target checks.
4. **Android Emulator Instrumentation & Native Service Tests (`Pixel_10` API 37 `ps16k`)**:
   - Real APK installation on `Pixel_10` verifying 16 KB page-size native `.so` loading (`libquirewise_mobile_bridge.so`, `libpdfium.so`), `PdfWorkerService` `isolatedProcess` AIDL binding + `ParcelFileDescriptor` transfer, crash recovery when worker dies, and real PDF tool execution (`Merge`, `Rotate`, `Inspect`, `Render`).
5. **Negative & Privacy Tests**:
   - Corrupt/truncated PDFs, wrong passwords, symlink escapes, APK signature/ZIP component tampering blocking executables, Airplane Mode zero-network verification.
