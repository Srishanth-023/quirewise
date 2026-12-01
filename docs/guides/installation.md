# Installation, portable mode and release

## Installer

One NSIS installer per architecture (x64 and arm64), per user, no administrator rights. WebView2 is downloaded by its bootstrapper when missing. Size budget: at most 30 MB (`docs/design/performance-budgets.md`, checked in CI).

Build it from a clean checkout:

```
powershell -File scripts/fetch/fetch-pdfium.ps1 -Arch x64
powershell -File scripts/fetch/fetch-qpdf.ps1 -Arch x64
powershell -File scripts/package/stage-installer.ps1 -Target x86_64-pc-windows-msvc
cd apps/desktop
.\ui\node_modules\.bin\tauri.cmd build --target x86_64-pc-windows-msvc --bundles nsis --config src-tauri/tauri.bundle.conf.json
```

`stage-installer.ps1` builds the worker in release mode and collects it, `pdfium.dll` and `qpdf` into `apps/desktop/src-tauri/staging`. `tauri.bundle.conf.json` adds those files to the bundle (the worker as a sidecar, renamed to `quirewise-worker.exe` next to the app; the engines under `native\`). The base `tauri.conf.json` does not list them, so `cargo check`, clippy and development builds work without staging.

Installed layout: `quirewise.exe`, `quirewise-worker.exe`, `Release Notes.md`, `native\pdfium\pdfium.dll`, `native\qpdf\qpdf.exe` and its libraries. LibreOffice, Tesseract, veraPDF, llama.cpp and the models are optional components available in Settings (`docs/guides/components.md`).

## Portable mode

`scripts/package/make-portable.ps1 -Target <triple>` zips the same files plus an empty-ish `portable.flag`. While that file sits next to the exe, settings, logs, components, recent files, recipes, saved signatures and scratch files live under `.\data` and nothing is written to the registry or the user profile. The Explorer menu is refused in portable mode. Delete the flag to use the profile folders again.

## Explorer menu

Settings, Explorer menu. See ADR-0012. The installer's uninstaller removes it.

## Signing and release

Use a publisher's code-signing certificate and Windows SDK SignTool. Quirewise supports these signing configurations through environment variables.

- For a certificate in Personal (`My`) or a hardware token, set `QW_SIGN_CERT_THUMBPRINT`. The script looks in Current User by default. Set `QW_SIGN_CERT_STORE=LocalMachine` for Machine Personal. The key provider handles any token PIN prompt.
- For a local certificate file, set `QW_SIGN_PFX` to its path and `QW_SIGN_PFX_PASSWORD` if needed.
- For Microsoft Artifact Signing, set `QW_SIGN_DLIB` and `QW_SIGN_METADATA` to the signing client DLL and service metadata file, and sign in to the provider separately.

Run `build-msi.ps1 -Sign` for an MSI. For NSIS, add `--config src-tauri/tauri.sign.conf.json` to the Tauri build command above. Tauri signs the Quirewise executables before embedding them and signs the finished installer. The signing script verifies each signature against Windows Authenticode policy and requires a timestamp. Set `QW_SIGN_TIMESTAMP_URL` to use a specific RFC 3161 timestamp service.

The hosted release workflow reads `QW_SIGN_PFX_BASE64` and `QW_SIGN_PFX_PASSWORD` from repository secrets. It verifies the installers for both architectures before uploading them. It uses `docs/releases/<version>.md` for the GitHub draft body, generates the SBOM and publishes SHA-256 sums with the draft. Match the tag to the version in `tauri.conf.json` and write the notes before staging the build. The component manifest uses its own signing key.

## MSI

`build-msi.ps1` in the repository root fetches the engines, stages the installer, and copies the MSI and versioned release notes to `release\`. Set `-OutDir` to choose a different folder. Use `-Target aarch64-pc-windows-msvc` for arm64. Tauri downloads the WiX toolset on the first run. Remove the Explorer menu from Settings before uninstalling the MSI.
