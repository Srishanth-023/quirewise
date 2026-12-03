# Quirewise Android - Security Architecture

## 1. Core Security Principles

1. **Isolated Untrusted Document Processing (`PdfWorkerService`)**:
   - Declared in `AndroidManifest.xml` with `android:isolatedProcess="true"` and `android:exported="false"`.
   - Shares ZERO filesystem directories with the main app process (`u0_i*` vs `u0_a*`), holds ZERO Android permissions (`INTERNET`, `CAMERA`, storage), and communicates exclusively via bounded Binder AIDL + `ParcelFileDescriptor` (`openFileDescriptor(..., "r")` / `"rw"`).
2. **Scoped Storage Access Framework (Zero `MANAGE_EXTERNAL_STORAGE`)**:
   - No `READ_EXTERNAL_STORAGE` / `WRITE_EXTERNAL_STORAGE` / `MANAGE_EXTERNAL_STORAGE` legacy storage permissions.
   - All user documents enter exclusively via SAF `ACTION_OPEN_DOCUMENT` / `ACTION_OPEN_DOCUMENT_MULTIPLE` or explicit `ACTION_VIEW` / `ACTION_SEND` intents.
   - Outputs publish to user-picked SAF folders (`ACTION_OPEN_DOCUMENT_TREE` / `ACTION_CREATE_DOCUMENT`) or `MediaStore.Downloads` without touching unrelated storage.
3. **Android Keystore Protection**:
   - `AndroidKeystoreVault` binds a hardware-backed (TEE/StrongBox where available) `AES-256-GCM` master key (`KeyGenParameterSpec` with `PURPOSE_ENCRYPT | PURPOSE_DECRYPT`, randomized 96-bit IV) to seal sensitive records (`signatures/`, saved credentials).
   - Optional Biometric unlock uses `androidx.biometric:biometric` `BiometricPrompt` gating app access cleanly (explicitly documented as app-access control, not per-file PDF encryption).
4. **Release Hardening & Supply Chain Integrity**:
   - `android:allowBackup="false"`, explicit `dataExtractionRules`, `android:usesCleartextTraffic="false"` (except justified opt-in explicit PKI verification if permitted), R8/ProGuard shrinking enabled for release builds, `android:extractNativeLibs="false"` with 16 KB page-aligned ELF segments, and Minisign Ed25519 + SHA-256 verification on optional non-executable component downloads (`traineddata`, `.gguf`), strictly blocking executable extensions (`.so`, `.dex`, `.jar`, `.apk`, `.sh`, `.exe`).
