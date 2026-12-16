function Get-PlayBundletool {
    param([string]$Root)

    $pin = (Get-Content -Raw -LiteralPath (Join-Path $Root 'scripts/native-pins.json') | ConvertFrom-Json).bundletool
    $cache = Join-Path $Root 'vendor/bundletool'
    $name = [IO.Path]::GetFileName(([uri]$pin.url).AbsolutePath)
    $jar = Join-Path $cache $name
    if ((Test-Path -LiteralPath $jar -PathType Leaf) -and
        (Get-FileHash -LiteralPath $jar -Algorithm SHA256).Hash -eq $pin.sha256) {
        return $jar
    }

    $null = New-Item -ItemType Directory -Force -Path $cache
    $download = Join-Path $cache "$name.$([guid]::NewGuid()).download"
    try {
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -UseBasicParsing -Uri $pin.url -OutFile $download
        if ((Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash -ne $pin.sha256) {
            throw 'Bundletool failed SHA-256 verification.'
        }
        Move-Item -LiteralPath $download -Destination $jar -Force
    } finally {
        Remove-Item -LiteralPath $download -Force -ErrorAction SilentlyContinue
    }
    return $jar
}

function Assert-PlayBundleManifest {
    param([string]$Manifest, [string]$Version, [int]$VersionCode)

    [xml]$parsed = $Manifest
    $root = $parsed.DocumentElement
    $androidNs = 'http://schemas.android.com/apk/res/android'
    if ($root.Name -ne 'manifest' -or $root.GetAttribute('package') -ne 'in.struzon.quirewise' -or
        $root.GetAttribute('versionName', $androidNs) -cne $Version -or
        $root.GetAttribute('versionCode', $androidNs) -ne [string]$VersionCode) {
        throw "The Play bundle does not match in.struzon.quirewise version $Version ($VersionCode)."
    }
    $usesSdk = $root.SelectSingleNode('uses-sdk')
    if (!$usesSdk -or $usesSdk.GetAttribute('minSdkVersion', $androidNs) -ne '26') {
        throw 'The Play bundle must declare Android 8 (API 26) as its minimum.'
    }
    $targetSdk = 0
    if (!$usesSdk -or ![int]::TryParse($usesSdk.GetAttribute('targetSdkVersion', $androidNs), [ref]$targetSdk) -or $targetSdk -lt 36) {
        throw 'The Play bundle must target Android API 36 or later.'
    }
    $application = $root.SelectSingleNode('application')
    if (!$application -or $application.GetAttribute('debuggable', $androidNs) -eq 'true' -or
        $application.GetAttribute('testOnly', $androidNs) -eq 'true') {
        throw 'The Play bundle must contain a production application.'
    }
    $forbidden = @('android.permission.INTERNET', 'com.google.android.gms.permission.AD_ID',
        'android.permission.READ_EXTERNAL_STORAGE', 'android.permission.WRITE_EXTERNAL_STORAGE',
        'android.permission.MANAGE_EXTERNAL_STORAGE')
    foreach ($permission in $root.SelectNodes("uses-permission | uses-permission-sdk-23")) {
        $name = $permission.GetAttribute('name', $androidNs)
        if ($name -in $forbidden) {
            throw "The Play bundle requests forbidden permission '$name'."
        }
    }
}

function Assert-AndroidOfflineOcr {
    param($Zip, [string[]]$Abis, [string]$Prefix = '')

    $modelRoot = "${Prefix}assets/mlkit-google-ocr-models/"
    $models = $Zip.Entries | Where-Object {
        $_.Length -gt 0 -and $_.FullName.StartsWith($modelRoot)
    } | Select-Object -First 1
    if (!$models) { throw 'The Android package is missing the bundled offline OCR models.' }
    foreach ($abi in $Abis) {
        $pipeline = $Zip.GetEntry("${Prefix}lib/$abi/libmlkit_google_ocr_pipeline.so")
        if (!$pipeline -or $pipeline.Length -eq 0) {
            throw "The Android package is missing the offline OCR pipeline for $abi."
        }
    }
}

function Assert-AndroidPlayBundle {
    param(
        [string]$Path,
        [string]$Bundletool,
        [string]$Java,
        [string]$Jarsigner,
        [string]$Readelf,
        [string]$ScratchDir,
        [string]$Version,
        [int]$VersionCode
    )

    $signature = & $Jarsigner '-J-Duser.language=en' '-J-Duser.country=US' -verify '-verbose:summary' -certs $Path | Out-String
    if ($LASTEXITCODE -ne 0 -or $signature -notmatch '(?m)^jar verified\.' -or $signature -match 'unsigned entries') {
        throw 'The Android App Bundle signature could not be verified.'
    }
    if ($signature -match '\bCN\s*=\s*Android Debug\b') {
        throw 'The Android App Bundle uses a debug certificate. Configure a release upload key.'
    }
    & $Java -jar $Bundletool validate "--bundle=$Path" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Bundletool rejected the Android App Bundle.' }
    $manifest = & $Java -jar $Bundletool dump manifest "--bundle=$Path" | Out-String
    if ($LASTEXITCODE -ne 0) { throw 'Bundletool could not read the Android manifest.' }
    Assert-PlayBundleManifest -Manifest $manifest -Version $Version -VersionCode $VersionCode
    $config = & $Java -jar $Bundletool dump config "--bundle=$Path" | Out-String
    if ($LASTEXITCODE -ne 0 -or $config -notmatch '\bPAGE_ALIGNMENT_16K\b') {
        throw 'The Android App Bundle did not request 16 KB ZIP alignment for generated APKs.'
    }

    $zip = [IO.Compression.ZipFile]::OpenRead($Path)
    try {
        Assert-AndroidOfflineOcr -Zip $zip -Abis @('arm64-v8a', 'x86_64') -Prefix 'base/'
        $policy = $zip.GetEntry('base/assets/flutter_assets/assets/privacy_policy.md')
        if (!$policy -or $policy.Length -eq 0) {
            throw 'The Play bundle is missing the offline Android privacy policy.'
        }
        foreach ($abi in @('arm64-v8a', 'x86_64')) {
            foreach ($library in @('libapp.so', 'libflutter.so', 'libquirewise_mobile_bridge.so', 'libpdfium.so')) {
                if (!$zip.GetEntry("base/lib/$abi/$library")) {
                    throw "The Play bundle is missing $abi/$library."
                }
            }
        }
        foreach ($entry in $zip.Entries | Where-Object { $_.FullName.EndsWith('.so') }) {
            if ($entry.FullName -notmatch '^[^/]+/lib/(arm64-v8a|x86_64)/[^/]+\.so$') {
                throw "The Play bundle contains an unexpected native library: $($entry.FullName)"
            }
            $file = Join-Path $ScratchDir 'play-native-library.so'
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $file, $true)
            $programHeaders = & $Readelf --wide -l $file
            $loadSegments = @($programHeaders | Where-Object { $_ -match '^\s*LOAD\s' })
            if ($LASTEXITCODE -ne 0 -or $loadSegments.Count -eq 0) {
                throw "Could not read ELF LOAD segments for $($entry.FullName)."
            }
            foreach ($segment in $loadSegments) {
                if ($segment -notmatch '\s0x([0-9a-f]+)\s*$' -or
                    [Convert]::ToInt64($Matches[1], 16) -lt 16384) {
                    throw "$($entry.FullName) has an ELF LOAD segment aligned below 16 KB."
                }
            }
        }
    } finally {
        $zip.Dispose()
    }
}
