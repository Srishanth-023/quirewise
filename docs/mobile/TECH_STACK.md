# Quirewise Android - Approved Technology Stack

Verified against local workstation toolchains on 2026-12-02:

## 1. Host & Build Toolchain (Verified Installed)

- **Flutter SDK**: `3.44.5` (stable) / **Dart SDK**: `3.12.2`
- **Rust Toolchain**: `rustc 1.99.1`, `cargo 1.99.1` (Rust 2024 Edition)
- **Rust Android Targets Installed**: `aarch64-linux-android`, `x86_64-linux-android`, `armv7-linux-androideabi`
- **Android Build Tools**: `cargo-ndk 4.1.2`, `flutter_rust_bridge_codegen 2.13.0`, Android NDK `28.2.13676358` & `30.0.15729638`, Android SDK Platforms `31`, `34`, `35`, `36`, `36.1`, `37.0`, Build Tools `36.0.0`/`36.1.0`/`37.0.0`, CMake `3.22.1`, JDK `17`
- **Emulator Target Available**: `Pixel_10` (`android-37.1`, `x86_64`, `16 KB` page size system image `google_apis_playstore_ps16k`)

## 2. Application Stack

| Layer | Technology | Rationale |
| --- | --- | --- |
| UI Framework | Flutter (`Material 3` + Ink & Paper theme) | Single codebase Android phones/tablets/foldables; high-FPS Skia/Impeller custom canvas for PDF viewer & touch editor |
| State & Routing | `flutter_riverpod` (`^3.x`), `go_router` (`^17.x`) | Compile-safe DI, lifecycle scoping, deep-link/predictive-back routing |
| Persistence | SQLite via `drift` + `shared_preferences` + Android Keystore (`AES-256-GCM`) | Structured job/recent/library state in SQLite; non-sensitive prefs vs Keystore-backed credentials |
| Rust <-> Dart FFI | `flutter_rust_bridge` (`2.13.0`) + `crates/mobile-bridge` | Strongly typed DTO generation, streaming progress sinks, panic-safe FFI |
| Android Native | Kotlin, JNI, Binder/AIDL (`isolatedProcess`), SAF (`DocumentFile` / `ContentResolver`), CameraX, `BiometricPrompt` | Enforces OS process isolation, `ParcelFileDescriptor` FD transfer, SAF URI persistence, hardware-backed keys |
| Native PDF Core | `pdfium-render 0.9.4` + pinned `libpdfium.so` (`chromium/8100`), `lopdf 0.45.0`, `raster`, `export`, `sign-cms` | High-fidelity rendering/text/repair (`libpdfium.so`) paired with pure-Rust structural ops, AES-256 encryption, OOXML export, and CMS signatures |

## 3. Excluded Technologies

- **Forbidden SDKs**: Firebase, Crashlytics, Google Analytics, Sentry cloud uploads, Ads SDKs, `MANAGE_EXTERNAL_STORAGE`, cloud conversion APIs.
- **Out-of-Scope Targets**: iOS (`ios/` removed/omitted), Swift, CocoaPods, Apple targets.
- **Unbundled AGPL**: `agpl-ghostscript` remains permanently off for Android Play Store compliance.
