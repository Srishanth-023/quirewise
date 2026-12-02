# Quirewise Windows Compatibility Report

**Audit Date:** 2026-12-02
**Target OSes:** Windows 10 (x64) and Windows 11 (x64 & ARM64)

---

## 1. Architecture & Compilation Verification

| Platform Target | Verification Executed | Result |
| --- | --- | --- |
| `x86_64-pc-windows-msvc` (Windows 11 x64 host) | Full build, `clippy --workspace --all-targets -- -D warnings`, 1,323 Rust tests + 182 UI tests | **PASS (Verified on host)** |
| `aarch64-pc-windows-msvc` (Windows 11 ARM64) | Cross-compilation check (`cargo check --target aarch64-pc-windows-msvc -p quirewise-desktop -p quirewise-worker`) | **PASS (Compiles cleanly; Runtime `NOT TESTED`)** |

---

## 2. Windows-Specific Filesystem, Security, and Subprocess Behaviors

### 2.1 Filesystem Edge Cases Verified
- **Reserved Windows Device Names (`CON`, `PRN`, `AUX`, `NUL`, `COM1..9`, `LPT1..9`) & UNC Paths**:
  - `domain::path_rules::check_path_text` and `naming_service::tests::rejects_device_directories` block device paths, wildcards, and non-user-picked UNC paths.
  - Added `has_unsafe_windows_component` inside `infrastructure/src/components.rs::extract_zip` to block `:`, trailing spaces/dots, and reserved Windows device names inside `.qwpkg` component extraction.
- **NTFS Junctions & Symbolic Links**:
  - `recipes.rs` checks `FILE_ATTRIBUTE_REPARSE_POINT` cleanly (`junctions_are_not_followed` test passes).
  - `extract_zip` rejects Unix symlink modes (`0o120_000`) and validates canonical containment (`enclosed_name()`).
- **Extended-Length Paths (`\\?\`)**:
  - `file_store::tests::verbatim_prefixes_are_simplified` ensures `std::fs::canonicalize` UNC verbatim prefixes normalize cleanly for UI display and downstream native tools (`qpdf`, `pdfium`, `tesseract`) where safe.
- **Atomic File Store & Cross-Volume Renames**:
  - `AtomicFileStore::publish` (`file_store.rs`) writes into a scratch temp file in the destination dir where possible and hardlinks via `CreateHardLink` semantics, falling back to `fs::rename` across volumes (note microsecond TOCTOU race risk if publishing onto an attacker-shared cross-volume directory).

### 2.2 Subprocess & Registry Behavior (Fixed During Audit)
- **System32 Absolute Execution**: Fixed all 7 bare `Command::new("reg.exe")` and `Command::new("taskkill.exe")` calls to resolve `%SystemRoot%\System32\...` directly, eliminating `PATH`-planting risk.
- **Console Window Suppression**: All Windows helper spawns apply `CREATE_NO_WINDOW` (`0x0800_0000`) via `CommandExt::creation_flags` cleanly so no terminal flashes over the GUI.
- **Explorer Context Menu Integration**: `explorer::tests::reg_exe_writes_reads_and_removes_the_menu` dynamically tests HKCU registry shell verbs (`Open with Quirewise` subcommands without elevation / HKLM writes). Notice per-user registration cleanly avoids UAC prompts.

### 2.3 External Engine & Hardware Matrix on Windows

| External / Native Capability | Host Test Evidence | Windows 11 ARM64 Note |
| --- | --- | --- |
| `pdfium.dll` (`b8700`) | Executed (`38` unit + worker tests pass) | ARM64 DLL exists in `vendor/pdfium/arm64` (`args.gn` checked); **Runtime NOT TESTED** |
| `qpdf.exe` + `qpdf30.dll` (`12.4.2`) | Executed (`28` unit + worker tests pass) | ARM64 binary exists in `vendor/qpdf/arm64`; **Runtime NOT TESTED** |
| Microsoft Edge / WebView2 (`html-webview2`) | Executed live headless Edge on x64 (`11` tests pass) | Expected via Windows Inbox WebView2 / Edge ARM64; **NOT TESTED on ARM64** |
| Tesseract OCR (`5.5.0`) | Executed live on x64 (`9` unit + `14` scan tests pass) | Optional component; check ARM64/x64 emulation availability |
| veraPDF (`1.30.3`) | Executed live JVM test on x64 (`13` tests pass) | Runs via `verapdf.bat` (batch wrapper + Java on PATH); **Runtime slow (~40s suite) & ARM64 NOT TESTED** |
| Microsoft Office COM (`office-msoffice`) | Unit tests & ProgID detection executed; COM live skip if Office absent | Uses PowerShell/COM automation; tested partially depending on Office installation |
| LibreOffice (`office-libreoffice`) | Executed CLI probe (`15` unit tests pass) | Optional component |
| Local AI (`llama-server.exe` + `smollm2-360m`) | Executed real model inference (`tests/ai_real.rs`: 3 passed) | Upstream `vendor/llama-cpp` x64 only observed; **ARM64 AI runtime NOT TESTED** |
| WIA Physical Scanners & Cameras | Code compiled (`commands/scan.rs`) | Hardware integration **NOT TESTED** |

---

## 3. Compatibility Blockers / Open Questions

1. **ARM64 Native Execution (`open-questions.md` #103)**: Zero real runtime verification has occurred on an ARM64 Windows 11 device (`scripts/checks/verify-arm64.ps1` requires hardware runner or Windows 11 ARM64 VM).
2. **VeraPDF Batch Wrapper (`verapdf.bat`)**: Windows `cmd.exe` batch invocation carries subtle quoting constraints if paths contain `&`, `%`, or `^`; `vendor/verapdf/1.30.3/verapdf.bat` should be validated cleanly with unusual user profile paths and verified in `apps/desktop/src-tauri` tests.
3. **Clean VM UI Launch (WebView2 Evergreen)**: Not tested on a clean Windows 10 image lacking WebView2 Evergreen Runtime preinstalled (NSIS/MSI installer behavior when WebView2 bootstrapper runs is `NOT TESTED`).
