# Quirewise Performance Report

**Audit Date:** 2026-12-02
**Build Profiles Inspected:** Debug test/CLI builds (`target/debug/`) and pre-existing release artifacts (`release/`). Live desktop WebView2 startup telemetry and release-build benchmarks were **NOT TESTED** end-to-end (debug benchmarks + frontend production bundle sizes were measured directly).

---

## 1. Directly Observed Benchmark & Size Measurements

### 1.1 Worker Performance Suite (`crates/worker/tests/perf.rs`, Debug Build)
Measured with `cargo test --locked -p quirewise-worker --test perf -- --nocapture`:

| Benchmark | Pre-Fix Debug Run | Post-Fix Debug Run | Status |
| --- | --- | --- | --- |
| First thumbnail (`the_first_thumbnail_appears_inside_the_budget`) | `15.28 ms` | `23.30 ms` | **PASS** |
| Merge of 100 small PDFs (`merging_100_small_pdfs_stays_inside_the_budget`) | `378.92 ms` | `364.60 ms` | **PASS** |

### 1.2 CLI Process Startup Timing (`target/debug/qw.exe --help`)
Measured sequentially on Windows x64 after compilation:
- **Run 1 (cold filesystem cache / Defender scan)**: `4,234.15 ms`
- **Run 2 (warm cache)**: `13.89 ms`
- **Run 3 (warm cache)**: `11.32 ms`

### 1.3 Frontend Production Bundle Footprint (`pnpm -C apps/desktop/ui build`)
Vite (`v8.3.4`) transformed 294 modules in `2.00 s`:
- `dist/index.html`: `0.39 kB` (`0.26 kB` gzip)
- `dist/assets/index-*.css`: `52.29 kB` (`8.52 kB` gzip)
- `dist/assets/index-*.js`: `385.19 kB` (`114.19 kB` gzip)
- Bundled WOFF2 font subsets (IBM Plex Sans 400/500/600 & IBM Plex Mono 400/500): `14.70 kB` to `24.25 kB` per weight (`~100.6 kB` total).

### 1.4 Pre-Audit Packaged Artifact Sizes (`release/`)
*(Built prior to this audit's fixes; must be rebuilt before release)*:
- `Quirewise-0.1.0-portable-x86_64.zip`: `20,488,657 bytes` (~19.5 MiB) containing `quirewise.exe` (`22,194,688 bytes`), `quirewise-worker.exe` (`17,422,848 bytes`), `pdfium.dll` (`7,512,064 bytes`), `qpdf30.dll` (`7,448,064 bytes`), `qpdf.exe` (`19,456 bytes`), MSVC CRT DLLs.
- `Quirewise_0.1.0_x64-setup.exe` (NSIS, unsigned): `14,449,378 bytes` (~13.8 MiB).
- `Quirewise_0.1.0_arm64-setup.exe` (NSIS, unsigned): `13,278,642 bytes` (~12.7 MiB).
- `Quirewise_0.1.0_x64_en-US.msi`: `20,930,560 bytes` (~20.0 MiB); `arm64_en-US.msi`: `20,877,312 bytes`.

---

## 2. Resource Limits, Caching & Runtime Behavior

1. **Worker Job Object Bounds (`crates/worker/src/job_object.rs`)**: Default memory ceiling `2 GiB` (`SafetyLimits::default().max_memory`), CPU cap `120 s` per worker session.
2. **UI Thumbnail Virtualization & Concurrency**: Verified `one_worker_serves_many_concurrent_thumbnail_queries` (`session.rs`) and `concurrency_is_bounded_by_the_slot_count` (`infrastructure/queue.rs`) prevent unbounded background thread explosion.
3. **Cold Startup Vulnerability to Windows Defender on Unsigned Binaries**: Notice the `4.23 s` first-run debug `qw.exe` latency vs `11.3 ms` warm runs. Unsigned executables typically incur Windows Defender SmartScreen / AMSI inspection stalls on cold launch; valid Authenticode signatures noticeably reduce first-launch friction.
4. **Heavy Subprocess Footprint (`vendor/`)**: Optional components `verapdf` (JVM startup observed ~40s across 13 integration tests in `tests/pdfa.rs`) and `smollm2-360m-instruct-q8_0.gguf` (`386.4 MB`) carry expected heavier startup/memory costs when invoked.

---

## 3. Unmeasured Performance Targets (`NOT TESTED`)

- Live Tauri desktop window cold-start time to interactive first paint on clean x64 / ARM64 hardware.
- Peak working set and memory reclamation profiling via `wpr.exe` / WPA over multi-hundred-MB real-world PDFs (1,000+ pages).
- Release-profile (`--release`) `perf.rs` execution after audit patches.
