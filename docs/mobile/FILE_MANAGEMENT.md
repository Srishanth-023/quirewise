# Quirewise Android - File Management and Storage Access Framework (SAF)

## 1. Non-Destructive Android Storage Model

Android scoped storage enforces strict separation between user-owned documents and private app workspace:

1. **Input Selection (`ACTION_OPEN_DOCUMENT` / `ACTION_VIEW` / `ACTION_SEND`)**:
   - No broad storage permissions (`MANAGE_EXTERNAL_STORAGE` is strictly omitted).
   - User grants per-URI read permission (`FLAG_GRANT_READ_URI_PERMISSION`).
   - App resolves display filename & size cleanly (`OpenableColumns.DISPLAY_NAME`, `OpenableColumns.SIZE`), detects non-seekable streams or virtual files (`DocumentsContract.Document.FLAG_VIRTUAL_DOCUMENT`), and streams input into private app staging (`cacheDir/work_in/<uuid>.pdf`) ONLY when needed for random-access native engines (`libpdfium.so`), or passes read-only `ParcelFileDescriptor` directly over Binder AIDL into `PdfWorkerService`.
   - Display filenames are NEVER used raw as filesystem paths (`domain::naming::sanitize_stem` strips path characters and reserved names).

2. **Output Staging, Verification, and Delivery**:
   - Worker writes output strictly to an isolated staged temp file (`cacheDir/work_out/<uuid>.tmp`).
   - `CompositeVerifier` / `PdfiumEngine` + `LopdfStructure` verifies structural integrity and expected page counts **before** user sees success.
   - Delivery options mirror Desktop's download-first safety:
     - **Ready Stage**: User previews output, shares via `FileProvider` (`ACTION_SEND`), opens with external viewer, or saves explicitly to a chosen SAF destination (`ACTION_CREATE_DOCUMENT`) / `MediaStore.Downloads/Quirewise/` with collision-safe unique suffixing (`(1)`, `(2)`, never silent overwrite).
     - **Temporary Cleanup**: Session inputs/outputs sweep cleanly on job completion/dismissal and stale session prune on app startup.

3. **Failure Handling Limitations**:
   - Cloud SAF providers (Google Drive, OneDrive) do not guarantee local-only processing once a user explicitly exports outputs back into a cloud-backed SAF tree; Quirewise displays storage provider context transparently when saving.
   - Because SAF `DocumentProvider`s do not guarantee POSIX atomic `rename`, Quirewise stages and verifies locally before streaming to `ContentResolver.openOutputStream(destUri, "w")`, removing empty partial targets on failure where provider delete is supported.
