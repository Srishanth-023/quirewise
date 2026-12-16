# Quirewise closed-test guide

Use the included `Quirewise-OCR-Large-Scan.pdf` or another sample without private information. The included scan contains the words “QUIREWISE OCR TEST”. Record device model, Android version, Quirewise version, test steps, expected result and actual result for each issue.

1. Install through the test track. Launch the app, dismiss onboarding and check the displayed version in Settings.
2. Import a PDF from Downloads. Merge it with a second PDF, export it and reopen the result.
3. Turn off Wi-Fi and mobile data. Run **OCR Recognition** on an image-only scan or PNG and save a searchable PDF. Find a known word in a PDF reader that supports text search. Tap **Open in Viewer** on the included scan and confirm the page image renders and can be zoomed. Repeat with **text** as the output.
4. Save the same output twice and confirm the reported names match the two files. On Android 8 or 9, select **Save As**, choose Downloads and verify the file is readable. Cancel once and confirm the first saved file still opens.
5. Test camera capture, a password-protected PDF, and optional device lock recovery. Review the privacy policy in Settings.
6. Repeat the main workflow with large text and TalkBack. On tablets and foldables, rotate the device and verify that picking files and saving outputs still work.

Prioritize one current ARM64 phone, one phone on the minimum supported Android version, and a tablet or foldable. Record any 16 KB devices used. Report crashes, inaccessible controls and missing or corrupted outputs before rollout.

If the publisher’s account is subject to the new personal-account requirement, the closed test needs at least 12 continuously opted-in testers for 14 days before applying for production access. [Google Play testing requirements](https://support.google.com/googleplay/android-developer/answer/14151465).
