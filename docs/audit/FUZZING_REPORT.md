# Quirewise Fuzzing and Malformed Input Resilience Report

**Audit Date:** 2026-12-02
**Fuzz Harness Status:** Present in `fuzz/` (`cargo-fuzz` + `libfuzzer-sys`), compiles cleanly as structure, **NOT EXECUTED** continuously (`cargo-fuzz` / LLVM libFuzzer toolchain is not installed on Windows workstation).
**Dynamic Malformed Input Testing:** Executed deterministic adversarial/boundary regression tests via `cargo test --workspace --locked` and `proptest` suites inside `domain`.

---

## 1. Existing Fuzz Targets Inventory (`fuzz/fuzz_targets/`)

| Target File | Entry Point Tested | Properties Asserted | Status |
| --- | --- | --- | --- |
| `fuzz/fuzz_targets/pdf_load.rs` | Untrusted byte slice -> `PdfStructure` / `lopdf` parse | No panic, bounded decompression, clean `Result` | `NOT TESTED` (libFuzzer runtime unavailable locally; covered in CI `fuzz.yml` weekly) |
| `fuzz/fuzz_targets/component_manifest.rs` | `application::components::parse_component_manifest(data)` | Max 1 MiB guard, strict schema & safe entry invariants | `NOT TESTED` (libFuzzer runtime unavailable; unit-tested in `components.rs`) |
| `fuzz/fuzz_targets/naming_pattern.rs` | `sanitize_stem` & `OutputNamingPattern::parse` / `render` | Non-empty safe stem without `/`, `\`, `:`, `< > " | ? *` | `NOT TESTED` (libFuzzer runtime; property-tested via `proptest` in `domain`) |
| `fuzz/fuzz_targets/options_json.rs` | `serde_json::from_slice::<ToolOptions>(data)` | Valid parse round-trips identically to JSON and back | `NOT TESTED` (libFuzzer runtime; all 68 defaults round-tripped in `tools/mod.rs`) |
| `fuzz/fuzz_targets/page_range.rs` | `PageRange::parse` + `resolve` | Parse/Display bijection, all indices strictly `< count` | `NOT TESTED` (libFuzzer runtime; fuzzing harness cleanly structured) |

---

## 2. Adversarial Input Classes Audited & Dynamically Tested

Instead of relying solely on unrun libFuzzer targets, malformed inputs were evaluated across parsers and tested dynamically via unit & regression tests:

| Adversarial Vector | Engine / Module | Outcome Observed | Evidence |
| --- | --- | --- | --- |
| Recursive `/Pages` `/Kids [2 0 R]` tree loop | `lopdf-ops` | Terminates cleanly without stack overflow or infinite hang | `regression_malformed_and_cyclic_pdf_fail_cleanly` (PASS) |
| Declared oversized stream `/Length 999999999` + truncated xref | `lopdf-ops` | Fails cleanly with `ErrorCode::PdfDamaged` (no OOM panic) | `regression_malformed_and_cyclic_pdf_fail_cleanly` (PASS) |
| Excessive indirect object graph exceeding `max_objects` | `lopdf-ops` | Rejected with `ErrorCode::PdfDamaged` (`MAX_OBJECTS = 5_000_000`) | `regression_object_limit_rejects_excessive_objects` (PASS) |
| Compressed stream expansion bomb (`> 256 MiB`) | `lopdf-ops`, `raster` | Bounded via `load_with_options(max_decompressed_size)` in `lopdf-ops` and `compress.rs`; **Gap**: `compress.rs:104` uses unbounded `get_page_content` | Static inspection + `damaged_files_report_damage` (PASS) |
| Garbage OCSP / CRL DER bytes | `sign-cms` | Returns `Outcome::Unknown(...)` without panic | `revocation::tests::garbage_answers_are_unknown_not_a_crash` (PASS) |
| Forged OCSP responder cert without `id-kp-OCSPSigning` EKU | `sign-cms` | Rejected as `Outcome::Unknown(...)` (Fixed during audit) | `regression_ocsp_requires_ocspsigning_eku` (PASS) |
| Zip `.qwpkg` with `../escape.txt`, Unix symlinks, or NTFS ADS `file.txt:stream` | `infrastructure/components.rs` | Rejected before extraction (`ComponentVerifyFailed`) | `a_package_cannot_write_outside_its_folder`, `regression_component_version_cannot_escape_or_collide_partial` (PASS) |
| Untrusted IPC framed messages (oversized length prefix, truncated frames, garbage JSON) | `application/ipc.rs` | Cleanly rejected without panicking | `ipc::tests::garbage_bodies_are_rejected_not_panicking`, `oversized_and_truncated_frames_are_rejected` (PASS) |
| Malicious HTML attempting local `<iframe src="file:///...">` or `..` traversal | `html-webview2` | Blocked by CDP `Fetch.requestPaused`; zero canary bytes in output PDF | `regression_local_html_cannot_include_unrelated_file`, `regression_file_url_policy_enforces_root_and_mode` (PASS) |

---

## 3. Fuzzing Recommendations

1. **Broaden `.github/workflows/fuzz.yml` Coverage**: Current targets omit `pdfium` (FFI native parser!), `sign-cms` CMS/ASN.1 decoder (`verify` / `cmsdoc`), and `extract_zip` inside `components.rs`. Adding fuzz targets for `cmsdoc::parse` and `extract_zip` over in-memory buffers will harden the highest-complexity binary parsers.
2. **Enforce `max_decompression_ratio`**: Enforce `SafetyLimits::max_decompression_ratio` (`200:1`) per stream inside `lopdf-ops` and replace `doc.get_page_content(page)` at `crates/engines/raster/src/compress.rs:104` with `doc.get_page_content_with_limit(..., MAX_STREAM_EXPANSION)`.
3. **Run Baseline Corpus Locally or in Dedicated Linux/WSL CI**: Capture coverage-guided corpus regression snapshots cleanly; current Windows host remains `BLOCKED` on LLVM SanitizerCoverage / libFuzzer execution.
