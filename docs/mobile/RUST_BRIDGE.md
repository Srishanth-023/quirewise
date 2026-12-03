# Quirewise Android - Rust to Flutter Bridge (`crates/mobile-bridge`)

## 1. Crate Boundaries & Tooling

- Crate: `crates/mobile-bridge` (`crate-type = ["cdylib", "rlib"]`, library name `quirewise_mobile_bridge` -> compiles to `libquirewise_mobile_bridge.so`).
- Generator: `flutter_rust_bridge` `2.13.0` (`flutter_rust_bridge_codegen` CLI `2.13.0`), configured via `flutter_rust_bridge.yaml` in `apps/mobile/`.
- Generated Dart bindings destination: `apps/mobile/lib/generated/`.

## 2. Typed API Contract

Exposed non-blocking `#[frb]` functions (all long-running PDF work runs on bounded worker executors or AIDL isolated service, never blocking the Dart UI isolate):

- `init_mobile_core(app_data_dir: String, cache_dir: String, native_lib_dir: String) -> Result<MobileCapabilities, MobileError>`
- `list_tools() -> Result<Vec<MobileToolDescriptor>, MobileError>` (generated directly from `application::ToolRegistry` synced with `FEATURE_PARITY_MATRIX.md` availability statuses)
- `inspect_pdf(path: String, password: Option<String>) -> Result<MobileDocumentReport, MobileError>`
- `render_pdf_page(path: String, password: Option<String>, page_index: u32, max_edge_px: u32) -> Result<MobileRenderedPage, MobileError>`
- `execute_tool_json(request_json: String, output_dir: String, progress_sink: StreamSink<MobileProgressEvent>) -> Result<MobileToolResult, MobileError>`
- `validate_tool_request(request_json: String) -> Result<Vec<String>, MobileError>`
- `cancel_job(job_id: u64) -> bool`
- `extract_page_text(path: String, password: Option<String>, page_index: u32) -> Result<String, MobileError>`

### Safety & Ownership Rules
1. **No Raw Arbitrary Path Escalation**: Paths passed across FRB from Dart must live strictly inside app-controlled staged SAF workspace or explicitly opened FDs.
2. **Panic Containment**: FRB catches unwind panics cleanly across FFI; critical PDF execution routes via `PdfWorkerService` (`isolatedProcess` JNI C-ABI / AIDL) for process-level crash containment.
3. **Bounded Memory Transfer**: Page/thumbnail previews return PNG-compressed bytes capped to requested `max_edge_px` (200 px thumbnails, 1440-2048 px zoomed pages) rather than copying raw multi-hundred-MB bitmaps repeatedly across Dart-Rust.
4. **Error Mapping**: Preserves `domain::ErrorCode` (`QW-PDF-ENCRYPTED`, `QW-PDF-WRONG-PASSWORD`, `QW-PDF-DAMAGED`, `QW-JOB-CANCELLED`, `QW-COMPONENT-MISSING`, `QW-OUTPUT-VERIFY-FAILED`) verbatim into Dart `MobileError`.
