# Benchmark & Size Comparison (Release-to-Release Repeated Measurements)

All performance numbers below were measured on the identical **`--release` (`[profile.release]`, thin LTO)** build on Windows x64 (`rustc 1.99.1`), never comparing debug baselines against release builds.

## 1. Repeated Release Benchmarks (`cargo test --release --locked -p quirewise-worker --test perf -- --nocapture`)

| Workload | Run 1 | Run 2 | Run 3 | Median | Budget | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| First page thumbnail (`256px`) | `15.12 ms` | `5.97 ms` | `6.16 ms` | **`6.16 ms`** | `< 300 ms` | **VERIFIED** |
| Merge 100 small PDFs | `207.78 ms` | `163.17 ms` | `198.73 ms` | **`198.73 ms`** | `< 3,000 ms` | **VERIFIED** |

## 2. Controlled Large-Document Stress Test (`--release`, `contract_parity.rs`)

- **200-page merge (4 x 50-page synthetic PDFs) + independent `qpdf --check`**: **`208 ms`** (**VERIFIED**).

## 3. Frontend Production Bundle (`pnpm -C apps/desktop/ui build`)

- Vite `v8.3.4`: `300` modules transformed in `1.95 s` (`60.35 kB` CSS / `9.68 kB` gzip; `402.03 kB` JS / `118.88 kB` gzip) (**VERIFIED**).
- `pnpm -C apps/desktop/ui audit --prod`: `No known vulnerabilities found` (**VERIFIED**).

## 4. Unmeasured / Blocked Hardware Metrics

- Desktop WebView2 cold window startup, idle RAM, and Windows 11 ARM64 runtime: **NOT TESTED** (no automated native Tauri E2E harness or ARM64 hardware attached).
- Android cold startup, Gradle JVM unit tests (`JAVA_HOME` points to missing `jdk-17`), battery drain, and thermal throttling on physical Android devices: **BLOCKED** (no physical device attached; `JAVA_HOME` mismatch).
- Rust/TS/Dart line coverage percentages (`cargo-llvm-cov`, `cargo-machete`, `cargo-audit`, `cargo-deny`): **NOT TESTED** (CLI tools not installed locally).
