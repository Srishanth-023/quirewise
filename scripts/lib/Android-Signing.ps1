$quirewiseLegacyApkFingerprint = '18a8dbfaaa6c42befd8fdb568b37a5fbc469719443e336082771a46910367786'
$quirewiseReleaseApkFingerprint = 'b92778b7ac3ca00ac30838caaec523fc1608a4d60f27066d233ccb4c0f57e220'

function Get-AndroidApkSigner {
    param([string]$ApkSigner, [string]$Path, [string[]]$SdkOptions = @())

    $verification = & $ApkSigner verify --print-certs @SdkOptions $Path
    if ($LASTEXITCODE -ne 0) {
        throw "APK signature verification failed: $Path"
    }
    $certificates = @($verification | Select-String 'certificate SHA-256 digest: ([a-f0-9]{64})$')
    if ($certificates.Count -ne 1) {
        throw "Expected exactly one APK signer: $Path"
    }
    return $certificates[0].Matches[0].Groups[1].Value
}

function New-LegacyUpgradeApk {
    param(
        [string]$ApkSigner,
        [string]$Apk,
        [string]$OutputApk,
        [string]$LegacyKeystore,
        [string]$ReleaseKeystore,
        [hashtable]$KeyProperties
    )

    $legacySigner = @('--ks', $LegacyKeystore, '--ks-key-alias', 'androiddebugkey', '--ks-pass', 'pass:android')
    $releaseSigner = @('--ks', $ReleaseKeystore, '--ks-key-alias', $KeyProperties['keyAlias'],
        '--ks-pass', 'env:QW_ANDROID_STORE_PASSWORD', '--key-pass', 'env:QW_ANDROID_KEY_PASSWORD')
    $lineage = Join-Path (Split-Path -Parent $OutputApk) ".$([guid]::NewGuid()).lineage"
    $previousStorePassword = $env:QW_ANDROID_STORE_PASSWORD
    $previousKeyPassword = $env:QW_ANDROID_KEY_PASSWORD

    try {
        $env:QW_ANDROID_STORE_PASSWORD = $KeyProperties['storePassword']
        $env:QW_ANDROID_KEY_PASSWORD = $KeyProperties['keyPassword']

        # Android checks signer continuity when AndroidX's signature permission is redeclared.
        & $ApkSigner rotate --out $lineage --old-signer @legacySigner --set-installed-data true `
            --set-shared-uid false --set-permission true --set-rollback false --set-auth false `
            --new-signer @releaseSigner
        if ($LASTEXITCODE -ne 0) { throw 'Could not create the Android signing lineage.' }

        & $ApkSigner sign --out $OutputApk --lineage $lineage --rotation-min-sdk-version 28 `
            --v1-signing-enabled false --v4-signing-enabled false @legacySigner --next-signer @releaseSigner $Apk
        if ($LASTEXITCODE -ne 0) { throw "Could not sign the legacy upgrade APK: $OutputApk" }

        $android8Signer = Get-AndroidApkSigner -ApkSigner $ApkSigner -Path $OutputApk -SdkOptions @('--min-sdk-version', '26', '--max-sdk-version', '27')
        $modernSigner = Get-AndroidApkSigner -ApkSigner $ApkSigner -Path $OutputApk -SdkOptions @('--min-sdk-version', '28')
        if ($android8Signer -ne $quirewiseLegacyApkFingerprint -or $modernSigner -ne $quirewiseReleaseApkFingerprint) {
            throw "The upgrade APK must use the original Quirewise signing key on Android 8 and the release key on newer versions. Check the legacy keystore at '$LegacyKeystore'."
        }
    } finally {
        $env:QW_ANDROID_STORE_PASSWORD = $previousStorePassword
        $env:QW_ANDROID_KEY_PASSWORD = $previousKeyPassword
        Remove-Item -LiteralPath $lineage -Force -ErrorAction SilentlyContinue
    }
}
