# Quirewise Google Play submission kit

The bundle is Quirewise 1.3.0, version code 15, package `in.struzon.quirewise`. It targets Android 16 (API 36) and supports Android 8 (API 26) and later on ARM64 and x86-64. The signed upload file is `Quirewise-Mobile-1.3.0-android.aab`. [Google Play target API requirements](https://support.google.com/googleplay/android-developer/answer/11926878).

| Submission item | File or link |
| --- | --- |
| Title, descriptions, support fields and category | [Store listing](STORE_LISTING.md) |
| Release notes | [Release notes](RELEASE_NOTES.txt) |
| Icon and feature graphic | [Graphics](graphics/) |
| Screenshots | [Five phone screenshots](graphics/phone/) and [four tablet-layout screenshots](graphics/tablet/) from the release build |
| App access, advertising and Data safety | [App content worksheet](APP_CONTENT.md) |
| Privacy policy | [Public Android policy](https://github.com/Srishanth-023/quirewise/blob/5bb4b61b7a3c12a948a083962393a50a4909e814/apps/mobile/assets/privacy_policy.md) and [standalone HTML](privacy.html) |
| Device checks and closed testing | [Tester guide](TESTER_GUIDE.md) |

## Bundle and signing

- Bundle SHA-256 is `02476A84638076223F9DB899A8DB5D8485EF9E1E714C4B9F35E211396CA8098C`.
- Bundle signer certificate SHA-256 is `B9:27:78:B7:AC:3C:A0:0A:C3:08:38:CA:AE:C5:23:FC:16:08:A4:D6:0F:27:06:6D:23:3C:CB:4C:0F:57:E2:20`. It matches the current release-signed universal APK.
- The download kit includes the public signer certificate. The bundle carries its R8 mapping and available native debug symbols.
- If existing direct-APK users must update through Play, configure Play App Signing with a compatible signing key before the first Play release. Keep private keys and passwords in secure storage. [Play App Signing](https://developer.android.com/studio/publish/app-signing).

## Local verification

Version code 15 passed bundle signature, manifest, offline OCR assets and 16 KB ELF alignment checks. Device-specific APKs passed 16 KB ZIP alignment. The bundletool release splits installed on an Android API 37 x86-64 emulator with 16 KB pages. Quirewise recognized the included scan offline, saved a searchable PDF and rendered it in Viewer. Bundletool also generated an Android 8 ARM64 APK set. Physical ARM64 and minimum-version runtime testing remain open.

## Before submission

Supply the public support email. Review the Data safety worksheet against the shipped ML Kit behavior, confirm the target audience, complete the content-rating questionnaire and select distribution countries in Play Console. Test the Play-signed install through the applicable test track, including a physical ARM64 phone and the device checks in the tester guide. [Play app setup and listing fields](https://support.google.com/googleplay/android-developer/answer/9859152).
