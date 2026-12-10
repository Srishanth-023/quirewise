# Quirewise Android - Build, Release, and Play Store Readiness

## 1. Release Packaging Rules

- **Target SDK / Min SDK**: `minSdk = 26` (Android 8.0), `compileSdk = 36`, `targetSdk = 36` (verify Play Console requirement cleanly in `build.gradle.kts`).
- **ABIs**: Primary production target `arm64-v8a` plus `x86_64` for emulator/Chromebook testing (`abiFilters`). Desktop Windows `.dll`/`.exe` assets MUST NEVER appear in Android packaging.
- **16 KB Page-Size Compatibility**: Android NDK r28.2 defaults + `android:extractNativeLibs="false"` + uncompressed page-aligned native libs in APK/AAB (`packaging.jniLibs.useLegacyPackaging = false`). Verified against `Pixel_10` 16 KB system image (`google_apis_playstore_ps16k`).
- **Signing Hygiene**: `release` signing config reads keystore path & passwords strictly from gitignored `key.properties` / environment variables; never commits keystores or credentials. Release packaging fails without that key. Debug signing is allowed only for debug builds or an explicitly internal build (`-AllowDebugSigning` in `scripts/build-mobile.ps1`, or `QUIREWISE_ALLOW_DEBUG_SIGNING=1`); such artifacts are recorded as `debug-signed-internal` and are not for distribution.
- **Permissions Minimalism (`AndroidManifest.xml`)**:
  - `INTERNET` and `ACCESS_NETWORK_STATE`: removed on purpose (`tools:node="remove"`). The app cannot reach the network.
  - `CAMERA`: Strictly runtime-requested only when opening the Document Scanner.
  - `USE_BIOMETRIC`: Strictly for optional app lock preference.
  - `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_DATA_SYNC`: Declared only if long-running batch jobs require user-visible notification continuity cleanly compliant with Android 14+/15+ FGS types.
  - ZERO `MANAGE_EXTERNAL_STORAGE`, `READ_PHONE_STATE`, location, contacts, or advertising ID permissions (`AD_ID` removed explicitly).

## 2. Independent Mobile Release Script

Run `.\scripts\build-mobile.ps1` from any directory (interactively or with `-Version "X.Y.Z" -Format All -NonInteractive`). It manages independent SemVer history in `releases/mobile/latest.json`, monotonically increments Android `versionCode` in `apps/mobile/pubspec.yaml`, compiles 16 KB-aligned Rust/PDFium `.so` libraries, validates APK/AAB integrity (`aapt2` and `llvm-readelf`), generates `SHA256SUMS.txt` and `release.json`, and rolls back `pubspec.yaml` on failure.
