# Quirewise Android - Google Play Store Readiness Checklist

| Policy / Requirement | Implemented Control | Verification Status |
| --- | --- | --- |
| Target SDK Compliance | `minSdk = 26`, `targetSdk = 36`, `compileSdk = 36`, `versionCode = 1`, `versionName = 0.1.0` | **VERIFIED** via `aapt2 dump badging app-release.apk` |
| 16 KB ELF Page Alignment | Rust `arm64-v8a` & `x86_64` built with `-C link-arg=-Wl,-z,max-page-size=16384`; `useLegacyPackaging = false`; `extractNativeLibs="false"` | **VERIFIED** via `llvm-readelf -l` on all 12 `.so` files inside `app-release.apk` (`0x4000` / `0x10000`) and live on `Pixel_10` (`PAGE_SIZE = 16384`) |
| Minimal Permissions | Manifest declares `USE_BIOMETRIC` (+ AndroidX `USE_FINGERPRINT` & `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`); `INTERNET`, `AD_ID`, and legacy/all-files storage excluded | **VERIFIED** via `aapt2 dump permissions app-release.apk` |
| Dynamic Code Execution Ban | Zero downloaded `.so`/`.dex`/`.jar`; all executable code bundled inside `app-release.apk` / `app-release.aab` | **VERIFIED** via ZIP inspection (12 static `.so` libs only) |
| Scoped Storage & SAF | Uses `ACTION_OPEN_DOCUMENT`, `ACTION_CREATE_DOCUMENT`, `MediaStore.Downloads` (`Downloads/Quirewise/`), and `FileProvider` | **VERIFIED** on emulator (SAF picks + non-destructive Downloads writes) |
| Zero Telemetry / Offline-First | Zero analytics SDKs; offline `WebView` blocks network/JS/file URLs; `INTERNET` permission removed from manifest | **VERIFIED** via manifest audit and offline `HTML to PDF` test |
| Architecture Splits & Packaging | Only 64-bit `arm64-v8a` and `x86_64` native slices included (`armeabi-v7a` and `x86` filtered in Gradle); R8 code shrinking and resource shrinking enabled | **VERIFIED** (`app-release.apk` `85.6 MB`, `app-release.aab` `55.0 MB`) |
| Play App Signing & Store Assets | Local Release build currently builds without committed production upload keystore; store screenshots, Data Safety form, privacy URL, and release signing keystore required prior to console upload | **ACTION REQUIRED BEFORE SUBMISSION** |
