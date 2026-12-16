# App content worksheet

Use this worksheet with package `in.struzon.quirewise`, version 1.3.0, version code 15. Check the final Play declarations against the uploaded artifact and the publisher’s policies. [Google Play app content](https://support.google.com/googleplay/android-developer/answer/9859455).

| Console section | Proposed response or evidence |
| --- | --- |
| App access | All features available without an account or reviewer credentials. The optional app lock is off for a fresh install. |
| Ads | No in-app ads. The verified release manifest excludes the advertising ID permission. |
| Account deletion | Quirewise has no account creation. Users can clear app storage and delete exported files at their destinations. |
| Target audience | General-purpose productivity app. The publisher should select the intended age groups. |
| Content rating | Utility with no built-in social feed, chat, purchases or ads. Users open their own documents and may share an output using the Android share sheet. Use the questionnaire to obtain the rating. |
| Sensitive permissions | File selection and exports use Android’s picker or MediaStore. The app invokes the system camera for capture. Device authentication is optional. The checked manifest excludes Internet access, broad/legacy storage access and the advertising ID permission. |
| Privacy policy | In-app under Settings > Privacy & security. Submit the public HTTPS URL for the Android-specific policy. |

## Data safety review

| Area | Evidence and proposed handling |
| --- | --- |
| Documents, photos and OCR text | Processed on-device. Quirewise operates no document-upload endpoint. User-selected export or sharing is a separate, user-initiated action. |
| Face, fingerprint and device PIN | Android handles verification and reports success or failure to Quirewise. The app receives no biometric template or device credential. |
| ML Kit diagnostics | The release uses bundled Google ML Kit text recognition 16.0.1. Google documents diagnostic and usage metrics such as device and app characteristics, performance and error events, input/output size and a per-installation identifier. Map latency and errors to **App info and performance > Diagnostics** and the installation identifier to **Device or other IDs**. The documented purpose is diagnostics and usage analytics. |
| Collection, sharing and encryption | An offline OCR test establishes that recognition works without connectivity. It does not establish what an SDK or system service may report when online. Resolve those fields with the publisher using the shipped SDK’s disclosure and behavior. Google documents HTTPS for ML Kit data collected in transit. |

Google Play defines collection around transmission off-device, including library activity. Use the bundled SDK disclosures when deciding whether collection is required or optional and whether an exemption applies. Record the final answers and supporting evidence against the uploaded bundle checksum. [Google ML Kit data disclosure](https://developers.google.com/ml-kit/android-data-disclosure), [Android data type definitions](https://developer.android.com/privacy-and-security/declare-data-use) and [Google Play User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311).
