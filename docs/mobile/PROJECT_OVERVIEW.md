# Quirewise Android - Project Overview

## 1. Mission

Quirewise Mobile brings Quirewise's offline-first, privacy-by-design PDF toolkit to Android smartphones, foldables, and tablets while preserving the existing Windows x64/ARM64 desktop application cleanly inside a single monorepo.

Core product promises:
- 100% local document processing by default (no mandatory cloud APIs, accounts, telemetry, analytics, or ads).
- Non-destructive file handling via Android Storage Access Framework (SAF) and atomic scratch staging (user source files are never overwritten in place).
- Single shared Rust 2024 processing core (`domain`, `application`, `ToolRegistry`, and portable PDF engines).
- Untrusted document parsing confined inside an Android `isolatedProcess` service boundary communicating via Binder/AIDL and `ParcelFileDescriptor` rather than allowing unrestricted filesystem or network access.
- Honest tool availability reporting: tools whose backing engine is unavailable or technically blocked on Android are surfaced clearly without placeholder simulations.

## 2. Scope Boundaries

In scope:
- Android (`arm64-v8a` primary production ABI; `x86_64` for Android emulator verification; `armeabi-v7a` optional evaluation).
- Minimum SDK API 26 (Android 8.0) through target SDK 36 (Android 16), including 16 KB ELF page alignment compatibility.
- Google Play Store distribution via signed Android App Bundle (`.aab`) and APK verification builds.

Explicitly out of scope:
- iOS, iPadOS, macOS, Swift, Xcode, XCFrameworks, Apple App Store compliance, and speculative multi-mobile abstractions.
