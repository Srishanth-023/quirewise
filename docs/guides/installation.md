# Installation, portable mode and release

## Android

For a fresh install, use the regular release APK. To update an existing Quirewise 1.0.0 or 1.1.0 install, open the APK ending in `-legacy-upgrade.apk` and tap **Update**. Keep Quirewise installed to preserve its app data. The early releases used a development signing certificate, so Android rejects the regular 1.3.0 APK as an update to those versions.

On Android 9 and later, the upgrade APK switches the installation to the release certificate. Subsequent regular APKs signed with that certificate can update it. On Android 8 and 8.1, installations from 1.0.0 or 1.1.0 continue to need the legacy upgrade APK for each update. Installations that started with the regular 1.3.0 APK can continue using regular release APKs.

Rebuild both APKs with the mobile build script.

```powershell
.\scripts\build-mobile.ps1 -Version 1.3.0 -Rebuild -Format Arm64Apk -RequireSigning -NonInteractive
```

The builder reads the release credentials from `apps/mobile/android/key.properties`. When the APK uses Quirewise's release certificate, the script generates the legacy upgrade APK alongside the regular APK. It uses the original Android development keystore from `$env:USERPROFILE\.android\debug.keystore` by default. Use `-LegacyKeystore` if you keep the original keystore elsewhere, or `-SkipLegacyUpgrade` to build the regular APK only.

## Windows

Build the MSI or portable ZIP with the desktop build script.

```powershell
.\scripts\build-desktop.ps1 -Architecture x64 -Bundles Msi -RequireSigning -NonInteractive
```

Choose `-Architecture arm64` for Windows on ARM or `-Bundles Portable` for the portable ZIP. The builder writes the artifacts and release notes under `releases/desktop/`. Remove the Explorer menu from Settings before uninstalling the MSI.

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
