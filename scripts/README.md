# Scripts

Run them from any folder. Each script finds the repository root itself.

| Folder | Scripts |
|---|---|
| `./` | `build-desktop.ps1`, `build-mobile.ps1`: independent transactional release builders writing to `releases/` |
| `fetch/` | `fetch-pdfium.ps1`, `fetch-qpdf.ps1`, `fetch-tessdata.ps1`, `fetch-verapdf.ps1`, `fetch-llama.ps1`, `build-tesseract.ps1`: pinned engines into `vendor/` |
| `package/` | `stage-installer.ps1`, `make-portable.ps1` |
| `release/` | `sign.ps1`, `sbom.ps1` |
| `checks/` | `check-deps.ps1` (layer rules), `verify-arm64.ps1`, `update-golden.ps1` |
| `tests/` | `Test-ReleaseScripts.ps1`: automated verification for version, staging, rollback, and concurrency |
| `lib/`, `native-pins.json` | `Release-Common.ps1`, `Fetch-Pinned.ps1`, and SHA-256 pins |
