# Quirewise Android release readiness

Current candidate is Quirewise 1.3.0, version code 15. The [submission kit](play-store/README.md) contains the listing, artwork, privacy policy and review materials.

| Check | Evidence |
| --- | --- |
| Signed AAB | Release certificate verified. The artifact includes its R8 mapping and available native debug symbols. |
| Distribution target | ARM64 and x86-64, target API 36 and minimum API 26. Bundletool generated Android 8 ARM64 splits. |
| 16 KB support | The bundle requests 16 KB APK alignment. ELF load segments in both native architectures passed alignment checks. The Android API 37 x86-64 emulator reported a 16 KB page size. |
| Offline OCR and Viewer | Bundletool-installed version code 15 on Android API 37 x86-64 processed and saved a searchable scan with Wi-Fi and mobile data off. Text extraction recovered the expected phrase. The same large scan rendered in Viewer after the worker transport fix. |
| Permissions and privacy | Release manifest excludes Internet, broad or legacy storage access and advertising ID. The in-app Android policy matches the linked public revision. |
| Legacy export | Android 8 and 9 use Save As. The widget regression test covers the legacy save flow. Runtime verification at the minimum Android version remains pending. |
| Remaining release checks | Public support email, publisher declarations, physical ARM64 and large-screen validation, Play-signed installation and the account's required test track. |

The [release plan](PLAY_STORE_RELEASE_PLAN.md) describes the builder and acceptance checks.
