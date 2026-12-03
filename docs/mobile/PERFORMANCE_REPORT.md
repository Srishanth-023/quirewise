# Quirewise Android - Performance & Memory Report

**Measurement Date:** 2026-12-03
**Target Build:** R8-minified Release APK (`apps/mobile/build/app/outputs/flutter-apk/app-release.apk`)
**Runtime Environment:** Android 16 (API 36), `Pixel_10` AVD (`sdk_gphone16k_x86_64`, `PAGE_SIZE = 16384`)

---

## 1. Binary Size & Build Artifact Breakdown

| Artifact / Asset | Measured Size | Build Time / Notes |
| --- | --- | --- |
| Universal Release APK (`app-release.apk`) | `89,767,757` bytes (`85.6 MB`) | `assembleRelease`: `90.0s`; bundles `arm64-v8a` + `x86_64`, uncompressed ELF (`stored=True`) |
| Play Store Release Bundle (`app-release.aab`) | `57,722,239` bytes (`55.0 MB`) | `bundleRelease`: `13.7s`; compressed ABI slices for per-device Play delivery |
| `arm64-v8a/libquirewise_mobile_bridge.so` | `17,472,392` bytes | `1m 45s` Cargo release compile (`--release`), `0x4000` ELF aligned |
| `arm64-v8a/libpdfium.so` | `6,573,320` bytes | Pinned PDFium `chromium/8100`, `0x4000` ELF aligned |
| `arm64-v8a/libflutter.so` + `libapp.so` | `11,581,856` + `6,423,440` bytes | Tree-shaken icons (`MaterialIcons-Regular.otf` `1645184` -> `10880` bytes, `99.3%` reduction) |
| `arm64-v8a/libdartjni.so` + `libdatastore_shared_counter.so` | `131,944` + `7,784` bytes | FRB / DataStore runtime support, `0x4000` ELF aligned |
| `x86_64/libquirewise_mobile_bridge.so` | `19,666,856` bytes | `1m 37s` Cargo release compile (`--release`), `0x4000` ELF aligned |
| `x86_64/libpdfium.so` | `6,839,216` bytes | Pinned PDFium `chromium/8100`, `0x4000` ELF aligned |

- No 32-bit `armeabi-v7a` or `x86` libraries, Vulkan validation layers (`libVkLayer_khronos_validation.so`), or duplicate `libpdfium_render-*.so` binaries are shipped.

---

## 2. Measured Startup & Memory Footprint (`dumpsys meminfo`)

| Metric | Observed Measurement (`emulator-5554`, `16 KB` Kernel) |
| --- | --- |
| Cold Launch (first cold boot post-install) | `13,376` ms (`WaitTime: 13,412` ms) / `11,077` ms (`LaunchState: COLD`) |
| Cold Launch (post-ART compilation / warm cache) | `6,020` ms (`WaitTime: 6,060` ms, `Status: ok`, `LaunchState: COLD`) |
| Main App Process (`in.struzon.quirewise`, UI + Registry only) | `TOTAL PSS: 83,330` KB (`~81.4` MB), `TOTAL RSS: 206,656` KB, `Native Heap: 32,316` KB, `Dalvik Heap: 4,648` KB, `WebViews: 0` |
| Isolated Worker Process (idle / bound after HTML verify) | `TOTAL PSS: 18,988` KB (`~18.5` MB), `TOTAL RSS: 118,276` KB, `Native Heap: 3,008` KB, `Dalvik Heap: 2,456` KB |
| Isolated Worker Process (post `Compress` PDF execution) | `TOTAL PSS: 22,488` KB (`~22.0` MB), `TOTAL RSS: 122,080` KB, `Native Heap: 4,812` KB, `Dalvik Heap: 3,052` KB |

---

## 3. Architectural Performance Optimizations Implemented

- **Zero-Copy Worker Input Reading**: Seekable input Binder `ParcelFileDescriptor`s passed to `PdfWorkerService` are mounted in `IsolatedVfs` via `Entry::ReadOnlyFd` (`FileExt::read_at` / `pread`), avoiding cloning multi-megabyte PDF inputs into heap buffers.
- **Bounded Scratch Budget**: `IsolatedVfs` enforces `MAX_VIRTUAL_MEMORY_BYTES` (`512 * 1024 * 1024` bytes) with session-scoped cleanup (`clear_session`) after streaming outputs back across Binder.
- **Registry-Only Main Process**: `build_mobile_registry_only()` loads zero `libpdfium.so` pages in the Flutter UI isolate (`ToolDeps::unavailable()`), keeping initial UI native heap lower and isolating heavy PDFium/raster allocations inside the worker UID.
- **Main-Process Input Staging**: `SafBridgePlugin` buffers SAF streams in `64 KiB` chunks on `ioExecutor` background threads with `fd.sync()`, preventing UI-thread jank during document picking or MediaStore exports.
