# Installation, portable mode and release

## Android

Download the APK on your phone and open it from **Files → Downloads**. If Android asks, allow **Install unknown apps** for the Files app and reopen the APK. Tap **Install** or **Update**.

- For a fresh install or an update to a release-signed build, choose the regular universal APK. It supports Android 8 and later on ARM64 and x86-64 devices.
- To update a Quirewise 1.0.0, 1.1.0 or 1.2.0 build signed with the original development certificate, use the APK ending in `-legacy-upgrade.apk`. Keep the existing app installed to preserve its data.

On Android 9 and later, the upgrade APK switches the installation to the release certificate. Subsequent regular APKs signed with that certificate can update it. On Android 8 and 8.1, installations signed with the original development certificate continue to need the legacy upgrade APK for each update.

On Android 8 and 9, use **Save As** to save an output to Downloads or another folder. Android 10 and later also support **Save to Downloads** and automatic saving.

Rebuild both APKs with the mobile build script.

```powershell
.\scripts\build-mobile.ps1 -Version 1.3.0 -Rebuild -Format Arm64Apk -RequireSigning -NonInteractive
```

The builder reads the release credentials from `apps/mobile/android/key.properties`. When the APK uses Quirewise's release certificate, the script generates the legacy upgrade APK alongside the regular APK. It uses the original Android development keystore from `$env:USERPROFILE\.android\debug.keystore` by default. Use `-LegacyKeystore` if you keep the original keystore elsewhere, or `-SkipLegacyUpgrade` to build the regular APK only.

Use `-Format All` to prepare the universal APK, the legacy upgrade APK and the Android App Bundle for distribution. For direct downloads, attach the two APKs from the same build to the release with their SHA-256 checksums. For Google Play, submit the AAB and configure Play App Signing for the existing package, `in.struzon.quirewise`. To support installs as Android expands developer verification, register the package and release signing certificate in [Android Developer Console](https://developer.android.com/developer-verification/guides/android-developer-console) or Play Console.

Use `-PlayStore` to build and verify the signed Play release AAB. The [Android release plan](../mobile/PLAY_STORE_RELEASE_PLAN.md) covers the app-side checks.

## Windows

Build the MSI or portable ZIP with the desktop build script.

```powershell
.\scripts\build-desktop.ps1 -Architecture x64 -Bundles Msi -RequireSigning -NonInteractive
```

Choose `-Architecture arm64` for Windows on ARM or `-Bundles Portable` for the portable ZIP. The builder writes the artifacts and release notes under `releases/desktop/`. Remove the Explorer menu from Settings before uninstalling the MSI.

The MSI and portable ZIP include the Visual C++ runtime used by the PDF worker and OCR. English OCR works offline after installation. ARM64 packages built with the x64 OCR engine require Windows 11 on Arm for x64 emulation.

## Portable mode

The portable ZIP includes `portable.flag`, which makes Quirewise store settings, logs, components, recent files, recipes, saved signatures and scratch files under `.\data`. Delete the flag to use the profile folders again.

## Explorer menu

Settings, Explorer menu. See ADR-0012. The installer's uninstaller removes it.

## Signing and release

Use a publisher's code-signing certificate and Windows SDK SignTool. Quirewise supports these signing configurations through environment variables.

- For a certificate in Personal (`My`) or a hardware token, set `QW_SIGN_CERT_THUMBPRINT`. The script looks in Current User by default. Set `QW_SIGN_CERT_STORE=LocalMachine` for Machine Personal. The key provider handles any token PIN prompt.
- For a local certificate file, set `QW_SIGN_PFX` to its path and `QW_SIGN_PFX_PASSWORD` if needed.
- For Microsoft Artifact Signing, set `QW_SIGN_DLIB` and `QW_SIGN_METADATA` to the signing client DLL and service metadata file, and sign in to the provider separately.

Use `build-desktop.ps1 -RequireSigning` to require signatures for the Windows build. The builder verifies the signed MSI and signs the executables in the portable ZIP. The signing script verifies each signature against Windows Authenticode policy and requires a timestamp. Set `QW_SIGN_TIMESTAMP_URL` to use a specific RFC 3161 timestamp service.

The hosted release workflow reads `QW_SIGN_PFX_BASE64` and `QW_SIGN_PFX_PASSWORD` from repository secrets. It verifies the installers for both architectures before uploading them. It uses `docs/releases/<version>.md` for the GitHub draft body, generates the SBOM and publishes SHA-256 sums with the draft. Match the tag to the version in `tauri.conf.json` and write the notes before staging the build. The component manifest uses its own signing key.
