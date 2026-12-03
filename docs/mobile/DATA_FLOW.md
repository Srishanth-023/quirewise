# Quirewise Android - End-to-End Data Flow

```text
[SAF Document Picker / Intent]
  | Content URI + Read Grant
  v
[Android StorageHelper (Kotlin)]
  | Copies seekable stream -> private cache/work_in/<uuid>.tmp (read-only FD)
  | Opens empty scratch output cache/work_out/<uuid>.tmp (read-write FD)
  v
[Isolate / Binder AIDL -> PdfWorkerService (isolatedProcess)]
  | Receives ONLY ParcelFileDescriptor handles + sanitized tool request JSON
  v
[Rust core (libquirewise_mobile_bridge.so -> RunTool + Pdfium/Lopdf/Raster/Export)]
  | Parses untrusted bytes from input FD
  | Writes output into staged output FD
  | Verifies output with PdfiumEngine + LopdfStructure BEFORE success
  v
[Main App Process]
  | Records staged result in Drift SQLite (job status + output artifact)
  | Sweeps work_in temporary input immediately
  v
[User Action: Preview / Save / Share]
  |-- Save  --> ContentResolver -> MediaStore.Downloads/Quirewise or SAF Tree (unique filename)
  |-- Share --> FileProvider temporary URI grant -> Android Sharesheet
  '-- Chain --> Reuses staged path directly into next Tool or Recipe step
```
