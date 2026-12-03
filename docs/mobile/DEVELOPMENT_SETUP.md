# Quirewise Android - Development Setup (Windows Host)

## 1. Prerequisites Verified on Host

- **Flutter SDK**: `3.44.5` (`C:\flutter\flutter\bin\flutter.bat`)
- **Rust**: `1.99.1` with targets `aarch64-linux-android`, `x86_64-linux-android`, `armv7-linux-androideabi`
- **Cargo CLI Tools**: `cargo-ndk 4.1.2`, `flutter_rust_bridge_codegen 2.13.0` (`%USERPROFILE%\.cargo\bin`)
- **Android SDK & NDK**: `%LOCALAPPDATA%\Android\Sdk` (Platforms `android-31`..`android-37.0`, NDK `28.2.13676358`, CMake `3.22.1`, `adb.exe`, AVD `Pixel_10`)
- **JDK**: JDK 17 (`C:\Program Files\Java\jdk-17`)

## 2. Reproducible Setup & Build Commands

```powershell
# 1. Fetch pinned Android PDFium shared libraries (arm64 + x64) with SHA-256 verification
powershell -ExecutionPolicy Bypass -File scripts/android/fetch-pdfium.ps1

# 2. Generate Flutter Rust Bridge Dart/Rust glue (whenever crates/mobile-bridge/src/api changes)
powershell -ExecutionPolicy Bypass -File scripts/android/gen-bridge.ps1

# 3. Compile Rust native library (.so) + bundle libpdfium.so into jniLibs (16 KB aligned)
powershell -ExecutionPolicy Bypass -File scripts/android/build-rust.ps1

# 4. Run Rust & Flutter tests cleanly
cargo test --workspace --locked
powershell -ExecutionPolicy Bypass -File scripts/checks/check-deps.ps1
pushd apps/mobile; flutter analyze; flutter test; popd

# 5. Build APK / App Bundle
pushd apps/mobile; flutter build apk --debug; flutter build appbundle --release; popd
```
