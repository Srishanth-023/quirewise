# Quirewise Android release plan

This plan covers the Android app and release artifact for package `in.struzon.quirewise`. The app has no account wall and works offline. The release supports ARM64 and x86-64 devices on Android 8 and later.

## 1. Review the user experience

Keep onboarding dismissible and make the primary file workflow usable with no connection. Review the actual app on a phone and a tablet, with large system text enabled and with TalkBack. Check the document picker, OCR input selection, output saving, error recovery and the Settings version label.

The first acceptance run covers a fresh launch, the offline privacy policy in Settings, opening a scan, OCR to searchable PDF, saving the PDF to Downloads and reopening it. The remaining device matrix covers the minimum Android version, a current ARM64 phone, a tablet, and a 16 KB device. Include camera capture, save cancellation, biometric lock recovery, and large scanned PDFs in that matrix.

## 2. Make privacy accessible in the app

Quirewise links to a bundled [Android privacy policy](../../apps/mobile/assets/privacy_policy.md) under Settings > Privacy & security. Use that source for the public website copy so both describe the same Android behavior. Keep the public copy readable without signing in. The policy covers selected files and photos, on-device OCR, biometric results, retention, and deletion.

Review Google ML Kit's documented diagnostic data before making a Data safety declaration. The release manifest excludes Internet access, broad file access, and the advertising ID permission. Confirm the behavior of the actual shipped SDKs and document any data that leaves the device before finalizing a declaration. [Google Play User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311) and [ML Kit Android data disclosure](https://developers.google.com/ml-kit/android-data-disclosure).

## 3. Build and verify the release bundle

From the repository root, point `JAVA_HOME` to a JDK with `jarsigner`. Configure the existing Android release signing properties in the ignored `apps/mobile/android/key.properties` file, then run the mobile builder.

```powershell
.\scripts\build-mobile.ps1 -PlayStore -Version 1.3.0 -Rebuild -NonInteractive
```

The builder allocates an Android version code from local release history and writes a signed AAB, its checksum, and build metadata under `releases/mobile/`. The Play Store mode validates the bundle with pinned bundletool, checks its identity and target SDK, and verifies the manifest, signature, 64-bit libraries, and 16 KB alignment. Check that the selected version code is higher than any build already distributed under this package. [Target API policy](https://support.google.com/googleplay/android-developer/answer/11926878) and [16 KB compatibility](https://developer.android.com/guide/practices/page-sizes).

The builder checks that the package includes the offline OCR models and a native OCR pipeline for each supported ABI. The APK and Play bundle checks also verify that the declared minimum Android version stays at API 26.

Keep the established package identity and preserve the app signing certificate if existing release-signed APK installations must receive Play updates. The AAB signer is the upload certificate. Check its relationship to the app signing certificate before distribution. [Play App Signing](https://developer.android.com/studio/publish/app-signing).

## 4. Test the artifact people will receive

Use bundletool to generate an APK set from the signed AAB and install the generated APK on a test device. Record the app version, ABI, Android version, and page size. Retest against an internal Play build when that channel becomes available, since Play installs split APKs and applies the registered app signing key.

Treat repeatable crashes, failed document exports, lost files, broken accessibility in the main workflow, unexpected permissions, and incompatible updates as launch blockers. Record results against the bundle checksum. Measure memory for large scanned PDFs on a supported phone and tablet before rollout. [Google Play product requirements announcement](https://support.google.com/googleplay/android-developer/answer/19029379).

## Local verification for 1.3.0, version code 13

| Check | Result |
| --- | --- |
| App Bundle inspection | Verified the release signature, SHA-256, offline privacy asset, package identity, and Android 16 target. |
| APK generation | Generated ARM64 and x86-64 splits and checked their 16 KB ZIP alignment. Bundletool also generated an ARM64 variant for Android 8 (API 26). |
| Offline smoke test | Installed the x86-64 splits on a fresh Android API 37 emulator with 16 KB pages. Opened the privacy policy, ran OCR on an image-only PDF, saved the result, verified its recognized text, and reopened it in the app. |
| Remaining device checks | Physical ARM64, tablet layouts, TalkBack, and runtime testing on the minimum Android version. |

The [submission kit](play-store/README.md) provides listing copy, graphics and publisher worksheets for version code 15. Account setup, Play-signed testing and submission take place in Play Console.
