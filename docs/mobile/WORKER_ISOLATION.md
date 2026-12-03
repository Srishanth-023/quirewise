# Quirewise Android - Worker Isolation Design

## 1. Desktop vs Android Isolation Mapping

| Capability | Desktop (`quirewise-worker.exe`) | Android (`PdfWorkerService`) |
| --- | --- | --- |
| Process Isolation | Dedicated OS subprocess inside Windows Job Object | Android Service with `android:isolatedProcess="true"` |
| Identity / DAC / MAC | Full current-user token (known limitation) | Separate kernel-enforced ephemeral UID (`u0_i*`) under SELinux `isolated_app` domain (stronger FS/network isolation than Job Objects!) |
| File Access | Direct filesystem paths | Only explicit `ParcelFileDescriptor`s passed over Binder (`detachFd()` / `adoptFd()` inside Rust) |
| IPC Transport | Framed 4-byte length-prefixed JSON over stdin/stdout | Bounded Binder AIDL (`IPdfWorkerService.aidl`) + chunked/FD output transfer |
| Memory / CPU Limits | Job Object 2 GiB memory / 120s CPU limits | Per-job Binder watchdog timeout + native `SafetyLimits` (`max_objects`, `MAX_STREAM_EXPANSION`, `max_pages`) + OS `onTrimMemory` / LMK cleanup |
| Crash Recovery | `WorkerSession` restarts crashed worker & surfaces unit error | Main app `ServiceConnection::onServiceDisconnected` unbinds, clears temporary FDs, reports `QW-INTERNAL` cleanly without crashing UI |

## 2. Descriptor Transfer Protocol (Zero Raw Host Paths Inside Worker)

1. Main app receives SAF URI -> safely streams or duplicates read-only `ParcelFileDescriptor` (or stages into private `cache/worker_in/<uuid>.tmp` when random-access seeking is needed for large non-seekable streams, opening that file read-only `MODE_READ_ONLY` as a `ParcelFileDescriptor`).
2. Main app creates empty `cache/worker_out/<uuid>.tmp` with `MODE_READ_WRITE` and passes its `ParcelFileDescriptor` + source FD(s) across `IPdfWorkerService.executeTool(...)`.
3. `PdfWorkerService` runs Rust `libquirewise_mobile_bridge.so` (`worker_*` entrypoints) strictly operating on `/proc/self/fd/<n>` or FD-backed `std::fs::File` copies inside its isolated process address space (never opening arbitrary paths outside its FDs).
4. Note: Android `isolatedProcess` cannot call `Context.getAssets()` / `filesDir` paths outside the APK's bundled `nativeLibraryDir` (`libpdfium.so` inside `jniLibs` IS mapped read-only by Zygote/linker directly!). Any optional component data (`.traineddata` / `.gguf`) is opened read-only in main app and passed via `ParcelFileDescriptor` into the worker service!
5. Caveat for Phase 1 vs Full Parity: Every `libpdfium.so` + `lopdf` + `raster` + `export` + `sign-cms` operation runs natively inside `isolatedProcess`. Operations requiring system `WebView` (`HtmlToPdf`) or `CameraX` capture (`ScanToPdf` image acquisition) use Android platform APIs in main/sandboxed UI process before handing captured sanitized bitmaps/bytes into `PdfWorkerService`.
