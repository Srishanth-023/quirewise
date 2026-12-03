# Quirewise Android Architecture

## 1. Monorepo Clean Architecture Boundaries

Desktop (`apps/desktop`) and Mobile (`apps/mobile`) share `domain`, `application`, and portable engines while maintaining strictly separated OS infrastructure adapters:

```text
+-------------------------------+       +----------------------------------------+
| Quirewise Desktop (Windows)   |       | Quirewise Mobile (Android)             |
| Tauri 2 + Svelte 5 + TS       |       | Flutter 3 + Material 3 + Riverpod      |
+---------------+---------------+       +-------------------+--------------------+
                | Tauri IPC                                 | Flutter Rust Bridge (`mobile-bridge`)
                v                                           |
+---------------+---------------+                           v
| apps/desktop/src-tauri        |       +-------------------+--------------------+
+---------------+---------------+       | apps/mobile/android (Kotlin)           |
                | stdio + Job Obj       |  - Main App (UI, SAF, Keystore, DL)    |
                v                       |  - WorkerService (`isolatedProcess`)   |
        [ quirewise-worker ]            |    Binder/AIDL + ParcelFileDescriptor  |
                |                       +-------------------+--------------------+
                v                                           | JNI into isolated service
+---------------+-------------------------------------------+--------------------+
|                                 SHARED RUST CORE                                |
|  crates/domain  <--  crates/application (ToolRegistry, RunTool, Query, Recipe)  |
+-------------------+---------------------------------------+--------------------+
                    |                                       |
      Windows Infrastructure                      Android Infrastructure
      (crates/infrastructure)                     (crates/platform-android)
       - Job Object, DPAPI, Schannel               - AndroidPaths, FdFileStore, KeystoreVault,
       - Win32 Explorer & Registry                 - SAF staging, rustls WebClient
                    |                                       |
                    +-------------------+-------------------+
                                        |
                                        v
                        Portable Processing Engines
         (pdfium, lopdf-ops, raster, export, sign-cms, + Android adapters)
```

## 2. Dependency Rules Enforced by `scripts/checks/check-deps.ps1`

- `domain`: external dependencies strictly limited to `serde`, `schemars`, `thiserror`.
- `application`: depends only on `domain`.
- `platform-android`: depends only on `domain` and `application` (mirrors `infrastructure` tier; never imported by desktop crates, never imports engine crates or Windows APIs).
- `mobile-bridge`: depends on `domain`, `application`, `platform-android`, and Android-compatible engine crates (never imported by desktop crates).
- `desktop`: never depends on `platform-android` or `mobile-bridge`.

## 3. Process & Isolation Architecture

To satisfy Quirewise's untrusted-document invariant on Android:
1. User selects a document via Android Storage Access Framework (SAF). The main app copies/streams the SAF descriptor into a tightly scoped temporary input file (or passes a read-only `ParcelFileDescriptor` cleanly) and opens an empty staged output `ParcelFileDescriptor` in private app scratch storage.
2. Untrusted document inspection, rendering, thumbnailing, and tool execution run inside `org.quirewise` / `in.struzon.quirewise`'s `PdfWorkerService` declared with `android:isolatedProcess="true"` and `android:exported="false"`.
3. Inside `isolatedProcess`, Android assigns a unique ephemeral `u0_i*` UID with zero filesystem access to `filesDir` (no access to Keystore keys, saved recipes, recent DB, or other documents), zero `INTERNET` permission, and zero external storage permissions.
4. Only after the worker writes to the staged output FD and `CompositeVerifier` confirms structural integrity does the UI app copy the verified artifact to the user's SAF destination / Downloads and delete temporary scratch files.

*Fallback / Dual-Mode Testing Notice*: Host unit/integration tests and non-isolated fallback helpers (used only during trusted in-memory tests or explicit verification) share identical `RunTool` / `QueryService` entrypoints so behavior never diverges.
