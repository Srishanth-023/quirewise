# Quirewise Android - Component Delivery & Verification

## 1. Play Store Dynamic Code Constraint

Unlike Quirewise Desktop, Google Play prohibits downloading and loading executable binaries (`.so`, `.dex`, `.jar`, `.exe`) at runtime outside Play Feature Delivery. Therefore:
- **Bundled Native Engines**: `libquirewise_mobile_bridge.so` and `libpdfium.so` (and later `libllama.so`) always ship; OCR uses the bundled Google ML Kit Latin recognizer (no Tesseract, no language downloads) inside the APK/AAB `jniLibs/`.
- **Optional Downloadable Data Only**:
  - Mobile-compatible quantized `.gguf` language models (`smollm2-360m-instruct-q8_0.gguf`)
  - Dictionaries / ICC profiles

## 2. Cryptographic Verification Pipeline

> **Current state:** the Android app has no `INTERNET` permission, so nothing is downloaded. Verified local import (user-selected package through the Storage Access Framework) is the only delivery path for optional data. The pipeline below describes the verification that import uses; the download steps apply only if networking is ever approved by an explicit decision.

All optional data reuses Quirewise Desktop's zero-trust pipeline implemented inside `crates/platform-android`:
1. Manifest JSON + `.minisig` fetched exclusively over HTTPS (or imported from verified local `.qwpkg` offline package).
2. Ed25519 signature verified against embedded trusted public key before parsing manifest entries.
3. Component ID (`[a-z0-9-]+`), version (`is_safe_version`), max size limits (`2 GiB` cap), and SHA-256 stream digest verified during download.
4. `extract_zip` rejects symlink modes (`0o120_000`), path escapes, `..`, `:`, and **all executable payloads** (`.so`, `.dex`, `.odex`, `.vdex`, `.oat`, `.jar`, `.apk`, `.sh`, `.exe`, `.dll`, or ELF `\x7fELF` / DEX `dex\n` magic headers).
5. Atomic stage rename under `Mutex<()>` ensures corrupted downloads never expose partial data to engines.
