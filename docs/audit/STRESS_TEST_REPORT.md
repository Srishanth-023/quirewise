# Quirewise Stress Testing and Robustness Report

**Audit Date:** 2026-12-02

---

## 1. Executed Stress & Concurrency Coverage

While full GUI soak testing over hours was **NOT TESTED**, targeted stress, concurrency, cancellation, and resource-bound paths were verified across the automated Rust test suite:

| Stress / Robustness Scenario | Test / Module | Observed Behavior | Status |
| --- | --- | --- | --- |
| Batch processing 100 PDFs | `worker::tests::perf::merging_100_small_pdfs_stays_inside_the_budget` | Completed in `364.60 ms` (post-fix debug build) with atomic cleanup | **PASS** |
| Concurrent thumbnail streaming over persistent worker | `worker::tests::session::one_worker_serves_many_concurrent_thumbnail_queries` | Worker handles concurrent queries cleanly over single stdio session | **PASS** |
| Bounded parallel batch execution | `infrastructure::queue::tests::concurrency_is_bounded_by_the_slot_count` | Respects configured slot limits cleanly | **PASS** |
| Immediate & mid-flight cancellation | `application::run_tool::cancellation_stops_before_any_output_is_written`, `html-webview2::cancelling_stops_the_browser_and_leaves_nothing_behind`, `ai-llamacpp::a_cancelled_request_stops_while_the_model_is_silent` | Halts child processes cleanly via `taskkill.exe /T /F` (`%SystemRoot%\System32\`) and deletes scratch artifacts | **PASS** |
| Component staging serialization | `ComponentManager` (`infrastructure/src/components.rs`) | **Fixed during audit**: added `Mutex<()>` serialization across `install`, `import`, and `remove`, preventing partial-folder collisions and concurrent race overwrites | **PASS (Verified statically + unit tests)** |
| Damaged/cyclic PDF graphs & high object count | `lopdf-ops` `regression_object_limit_rejects_excessive_objects`, `regression_malformed_and_cyclic_pdf_fail_cleanly` | Rejects > `MAX_OBJECTS` and truncated/cyclic trees cleanly without panicking or hanging | **PASS** |
| Session cleanup on startup & exit | `infrastructure::paths::tests::session_folder_is_created_swept_and_removed` | Sweeps stale session scratch dirs without harming active folders | **PASS** |

---

## 2. Stress & Long-Running Session Gaps Identified

1. **Unbounded Completed-Job Map in `JobManager` (`crates/infrastructure/src/jobs.rs`)**:
   - Every completed job (`BatchJob` state + staged output references) remains inside an in-memory `HashMap` for the lifetime of the desktop process. In heavy continuous sessions running hundreds of multi-file jobs without restarting the app, memory grows monotonically and staged artifacts from un-downloaded jobs linger until exit cleanup.
   - **Recommendation**: Add a bounded LRU / TTL eviction policy for old finished jobs and document retention behavior cleanly.
2. **Large-Document / Low-Memory Decompression Ratio Enforcement (`SafetyLimits`)**:
   - `SafetyLimits::max_decompression_ratio` (`200`) is declared in `domain/src/limits.rs` (`SafetyLimits::validate` checks `> 0`), yet no engine measures compressed vs decompressed ratio (`lopdf-ops` uses flat `256 MiB` limit). `raster/src/compress.rs:104` still invokes `doc.get_page_content(page)` without a byte limit.
   - Also `worker/src/main.rs` accepts only `--max-memory-bytes` and `--max-cpu-seconds`; user overrides to `max_pages` and `max_input_size` in `settings.toml` are NOT passed down to worker processes.
3. **Interactive UI Long-Session Soak (`NOT TESTED`)**:
   - Multi-hour desktop WebView2 session memory/GPU handle stability, cancelling 50+ concurrent Edge/OCR/LibreOffice jobs interactively via the UI, and rapid drag-drop bursts were not tested interactively.
4. **Disk-Full Error Injection (`PARTIAL`)**:
   - Atomic publish cleanup (`publish_failures_leave_no_output_and_no_temp`) verifies non-destructive failure handling on simulated publish errors, though genuine physical near-zero free disk space testing on NTFS/exFAT/FAT32 volumes was `NOT TESTED`.
