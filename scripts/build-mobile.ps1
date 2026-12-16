<#
.SYNOPSIS
  Independent Android Mobile build and transactional release manager for Quirewise.
.DESCRIPTION
  Builds Android APKs (universal, arm64, split) and Android App Bundles (AAB) into
  releases/mobile/<version>/ with semantic version management, monotonic versionCode
  management, 16 KB ELF alignment verification, SHA-256 checksums, metadata, and
  rollback on failure. Does not configure or build iOS.
.EXAMPLE
  .\scripts\build-mobile.ps1
  .\scripts\build-mobile.ps1 -Version "1.2.1" -Format All -NonInteractive
  .\scripts\build-mobile.ps1 -PlayStore -Version "1.3.0" -Rebuild -NonInteractive
#>
[CmdletBinding()]
param(
    [string]$Version,
    [ValidateSet('All', 'UniversalApk', 'Arm64Apk', 'SplitApks', 'Aab')]
    [string]$Format = 'All',
    [ValidateSet('Release', 'Debug')]
    [string]$Configuration = 'Release',
    [switch]$PlayStore,
    [switch]$Rebuild,
    [switch]$Clean,
    [switch]$SkipChecks,
    [switch]$SkipRustBuild,
    [switch]$RegenerateBridge,
    [switch]$AllowOlder,
    [switch]$NonInteractive,
    [switch]$RequireSigning,
    [switch]$AllowDebugSigning,
    [switch]$SkipLegacyUpgrade,
    [string]$LegacyKeystore = (Join-Path $env:USERPROFILE '.android/debug.keystore'),
    [string]$ReleasesDir,
    [switch]$Help
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if ($Help) {
    Get-Help -Full $PSCommandPath
    exit 0
}

if ($PlayStore) {
    if ($Configuration -ne 'Release' -or $AllowDebugSigning -or
        ($PSBoundParameters.ContainsKey('Format') -and $Format -ne 'Aab')) {
        throw '-PlayStore requires a release AAB and release signing.'
    }
    $Format = 'Aab'
    $RequireSigning = $true
}

. (Join-Path $PSScriptRoot 'lib/Release-Common.ps1')
. (Join-Path $PSScriptRoot 'lib/Android-Signing.ps1')
. (Join-Path $PSScriptRoot 'lib/Android-PlayBundle.ps1')

$root = Get-QuirewiseRepoRoot -StartDir $PSScriptRoot
$releasesRoot = Initialize-ReleaseDirectories -RootDir $root -ReleasesRoot $ReleasesDir
$mobileDir = Join-Path $root 'apps/mobile'
$pubspecPath = Join-Path $mobileDir 'pubspec.yaml'
$keyPropsPath = Join-Path $mobileDir 'android/key.properties'
$jniLibsDir = Join-Path $mobileDir 'android/app/src/main/jniLibs'

$pubspecRaw = [IO.File]::ReadAllText($pubspecPath, [Text.Encoding]::UTF8)
$pubVersionMatch = [regex]::Match($pubspecRaw, '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)(?:\+(\d+))?\s*$')
$currentMobileVersion = if ($pubVersionMatch.Success) { $pubVersionMatch.Groups[1].Value } else { '0.0.0' }
$currentPubspecCode = if ($pubVersionMatch.Success -and $pubVersionMatch.Groups[2].Success) { [int]$pubVersionMatch.Groups[2].Value } else { 0 }

$history = Get-ReleaseHistory -ReleasesRoot $releasesRoot -Platform 'mobile' -FallbackVersion $currentMobileVersion

$selection = Select-ReleaseVersion `
    -History $history `
    -RequestedVersion $Version `
    -Rebuild:$Rebuild `
    -NonInteractive:$NonInteractive `
    -AllowOlder:$AllowOlder `
    -Title 'QUIREWISE MOBILE BUILD'

$selectedVersion = $selection.Version
$nextVersionCode = [Math]::Max($history.MaxVersionCode, $currentPubspecCode) + 1

$lock = $null
$session = $null
$backups = $null
$stopwatch = [Diagnostics.Stopwatch]::StartNew()
$totalSteps = 8
$signingStatus = 'unsigned'
$testSummary = if ($SkipChecks) { 'skipped' } else { 'pending' }
$previousDebugSigning = $env:QUIREWISE_ALLOW_DEBUG_SIGNING
$previousJavaHome = $env:JAVA_HOME

try {
    $lock = Enter-BuildLock -ReleasesRoot $releasesRoot -Platform 'mobile'
    $session = New-StagingSession -ReleasesRoot $releasesRoot -Platform 'mobile' -DirName $selection.DirName
    $logPath = $session.LogPath

    Write-Host ''
    Write-Host '=================================================='
    Write-Host '              QUIREWISE MOBILE BUILDER'
    Write-Host '=================================================='
    Write-Host ''
    Write-Host ("Previous version : {0}" -f $history.PreviousVersion)
    Write-Host ("Release version  : {0} ({1})" -f $selectedVersion, $selection.DirName)
    Write-Host ("Version code     : {0}" -f $nextVersionCode)
    Write-Host 'Target           : Android (arm64-v8a, x86_64)'
    Write-Host ("Format           : {0}" -f $Format)
    Write-Host ("Build mode       : {0}" -f $Configuration)
    Write-Host ''
    Write-BuildLogLine -LogPath $logPath -Message "Starting Android build v$selectedVersion+$nextVersionCode ($($selection.DirName)) format=$Format mode=$Configuration"

    # [1/8] Validate toolchain & signing configuration
    Write-StageProgress -Step 1 -Total $totalSteps -Label 'Validating development environment' -State RUNNING -LogPath $logPath
    foreach ($tool in @('flutter', 'dart', 'java', 'cargo', 'rustup')) {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            throw "Required tool '$tool' was not found in PATH."
        }
    }
    if (-not $SkipRustBuild -and -not (Get-Command 'cargo-ndk' -ErrorAction SilentlyContinue)) {
        throw "Required tool 'cargo-ndk' was not found in PATH."
    }

    if (-not $env:ANDROID_NDK_HOME -or -not (Test-Path -LiteralPath $env:ANDROID_NDK_HOME)) {
        $ndkDefault = Join-Path $env:LOCALAPPDATA 'Android\Sdk\ndk\28.2.13676358'
        if (Test-Path -LiteralPath $ndkDefault) {
            $env:ANDROID_NDK_HOME = $ndkDefault
        } else {
            throw 'ANDROID_NDK_HOME is not set and NDK 28.2.13676358 was not found.'
        }
    }
    $readelf = Join-Path $env:ANDROID_NDK_HOME 'toolchains\llvm\prebuilt\windows-x86_64\bin\llvm-readelf.exe'
    if (-not (Test-Path -LiteralPath $readelf -PathType Leaf)) {
        throw "llvm-readelf.exe not found at '$readelf'."
    }
    if ($Format -ne 'Aab') {
        $sdkRoot = if ($env:ANDROID_HOME) { $env:ANDROID_HOME }
            elseif ($env:ANDROID_SDK_ROOT) { $env:ANDROID_SDK_ROOT }
            else { Join-Path $env:LOCALAPPDATA 'Android/Sdk' }
        $buildToolsDir = Join-Path $sdkRoot 'build-tools/36.0.0'
        $aapt2 = Join-Path $buildToolsDir 'aapt2.exe'
        $apkSigner = Join-Path $buildToolsDir 'apksigner.bat'
        $zipalign = Join-Path $buildToolsDir 'zipalign.exe'
        foreach ($toolPath in @($aapt2, $apkSigner, $zipalign)) {
            if (-not (Test-Path -LiteralPath $toolPath -PathType Leaf)) {
                throw "Install Android SDK Build-Tools 36.0.0. Missing '$toolPath'."
            }
        }
    }
    if ($env:JAVA_HOME -and -not (Test-Path -LiteralPath (Join-Path $env:JAVA_HOME 'bin/java.exe') -PathType Leaf)) {
        $env:JAVA_HOME = $null
    }
    if ($PlayStore) {
        $java = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin/java.exe' } else { (Get-Command java -CommandType Application).Source }
        $jarsigner = Join-Path (Split-Path -Parent $java) 'jarsigner.exe'
        if (-not (Test-Path -LiteralPath $jarsigner -PathType Leaf)) {
            throw '-PlayStore needs JAVA_HOME to point to a JDK with jarsigner.'
        }
        $bundletool = Get-PlayBundletool -Root $root
    }

    if ($Configuration -eq 'Debug') {
        if ($RequireSigning) {
            throw '-RequireSigning requires a Release build.'
        }
        $signingStatus = 'debug-signed-internal'
    } elseif (Test-Path -LiteralPath $keyPropsPath -PathType Leaf) {
        $props = @{}
        foreach ($line in (Get-Content -LiteralPath $keyPropsPath)) {
            if ($line -match '^\s*([^#=]+?)\s*=\s*(.+?)\s*$') {
                $props[$Matches[1].Trim()] = $Matches[2].Trim()
            }
        }
        $storeFile = $props['storeFile']
        foreach ($name in @('storeFile', 'storePassword', 'keyAlias', 'keyPassword')) {
            if ([string]::IsNullOrWhiteSpace($props[$name])) {
                throw "android/key.properties is present but missing '$name'."
            }
        }
        $resolvedStore = if ([IO.Path]::IsPathRooted($storeFile)) { $storeFile } else { Join-Path (Join-Path $mobileDir 'android') $storeFile }
        if (-not (Test-Path -LiteralPath $resolvedStore -PathType Leaf)) {
            throw "Configured Android signing keystore not found: '$resolvedStore'."
        }
        $signingStatus = 'release-keystore-signed'
    } elseif ($RequireSigning) {
        throw "Android release signing required (-RequireSigning), but '$keyPropsPath' was not found."
    } elseif ($AllowDebugSigning) {
        $signingStatus = 'debug-signed-internal'
        $env:QUIREWISE_ALLOW_DEBUG_SIGNING = '1'
        Write-Warning "Internal build: signed with the debug key (not Play-uploadable, not for distribution)."
        Write-BuildLogLine -LogPath $logPath -Message 'WARN: internal build, debug signing explicitly allowed.'
    } else {
        throw "Release signing is not configured. Create '$keyPropsPath' (storeFile, storePassword, keyAlias, keyPassword) with the production or upload key, or pass -AllowDebugSigning for an explicitly internal build."
    }

    Push-Location -LiteralPath $root
    try {
        $installedTargets = @(& rustup target list --installed)
    } finally {
        Pop-Location
    }
    foreach ($rt in @('aarch64-linux-android', 'x86_64-linux-android')) {
        if ($installedTargets -notcontains $rt) {
            throw "Rust Android target '$rt' is not installed. Run: rustup target add $rt"
        }
    }
    Write-StageProgress -Step 1 -Total $totalSteps -Label 'Validating development environment' -State DONE -LogPath $logPath

    # [2/8] Resolve Flutter dependencies & sync pubspec.yaml version
    Write-StageProgress -Step 2 -Total $totalSteps -Label 'Resolving deps and syncing version' -State RUNNING -LogPath $logPath
    $backups = Backup-ReleaseFiles -Paths @($pubspecPath)
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $newPubspec = [regex]::Replace($pubspecRaw, '(?m)^version:\s*[^\r\n]+', "version: $selectedVersion+$nextVersionCode", 1)
    [IO.File]::WriteAllText($pubspecPath, $newPubspec, $utf8NoBom)

    if ($Clean) {
        Invoke-CheckedCommand -FilePath 'flutter' -Arguments @('clean') -WorkingDirectory $mobileDir -LogPath $logPath -FailureMessage 'flutter clean failed'
    }
    Invoke-CheckedCommand -FilePath 'flutter' -Arguments @('pub', 'get', '--enforce-lockfile') -WorkingDirectory $mobileDir -LogPath $logPath -FailureMessage 'flutter pub get --enforce-lockfile failed'
    Write-StageProgress -Step 2 -Total $totalSteps -Label 'Resolving deps and syncing version' -State DONE -LogPath $logPath

    # [3/8] Build Rust Android native libraries & PDFium
    if ($SkipRustBuild) {
        Write-StageProgress -Step 3 -Total $totalSteps -Label 'Building Rust native libraries' -State SKIPPED -LogPath $logPath
        foreach ($abi in @('arm64-v8a', 'x86_64')) {
            foreach ($so in @('libquirewise_mobile_bridge.so', 'libpdfium.so')) {
                $p = Join-Path $jniLibsDir "$abi/$so"
                if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {
                    throw "Missing Android native library '$p' while -SkipRustBuild was specified."
                }
            }
        }
    } else {
        Write-StageProgress -Step 3 -Total $totalSteps -Label 'Building Rust native libraries' -State RUNNING -LogPath $logPath
        $rustArgs = if ($Format -eq 'Arm64Apk') { @('arm64-v8a') } else { @('arm64-v8a', 'x86_64') }
        $buildRustScript = Join-Path $root 'scripts/android/build-rust.ps1'
        $named = @{ Targets = $rustArgs }
        if ($Configuration -eq 'Debug') { $named['DebugBuild'] = $true }
        Invoke-CheckedScript -ScriptPath $buildRustScript -NamedArgs $named -LogPath $logPath -FailureMessage 'scripts/android/build-rust.ps1 failed'
        Write-StageProgress -Step 3 -Total $totalSteps -Label 'Building Rust native libraries' -State DONE -LogPath $logPath
    }

    # [4/8] Bridge bindings
    $frbGenerated = Join-Path $mobileDir 'lib/src/rust/frb_generated.dart'
    if ($RegenerateBridge -or -not (Test-Path -LiteralPath $frbGenerated -PathType Leaf)) {
        Write-StageProgress -Step 4 -Total $totalSteps -Label 'Generating bridge bindings' -State RUNNING -LogPath $logPath
        Invoke-CheckedScript -ScriptPath (Join-Path $root 'scripts/android/gen-bridge.ps1') -LogPath $logPath -FailureMessage 'scripts/android/gen-bridge.ps1 failed'
        Write-StageProgress -Step 4 -Total $totalSteps -Label 'Generating bridge bindings' -State DONE -LogPath $logPath
    } else {
        Write-StageProgress -Step 4 -Total $totalSteps -Label 'Generating bridge bindings' -State SKIPPED -LogPath $logPath
    }

    # [5/8] Quality checks
    if ($SkipChecks) {
        Write-StageProgress -Step 5 -Total $totalSteps -Label 'Running quality checks' -State SKIPPED -LogPath $logPath
        Write-Warning 'Mobile quality checks skipped by -SkipChecks.'
    } else {
        Write-StageProgress -Step 5 -Total $totalSteps -Label 'Running quality checks' -State RUNNING -LogPath $logPath
        Invoke-CheckedCommand -FilePath 'cargo' -Arguments @('test', '--locked', '-p', 'quirewise-platform-android', '-p', 'quirewise-mobile-bridge') -WorkingDirectory $root -LogPath $logPath -FailureMessage 'Rust mobile bridge/platform tests failed'
        Invoke-CheckedCommand -FilePath 'flutter' -Arguments @('analyze') -WorkingDirectory $mobileDir -LogPath $logPath -FailureMessage 'flutter analyze failed'
        Invoke-CheckedCommand -FilePath 'flutter' -Arguments @('test') -WorkingDirectory $mobileDir -LogPath $logPath -FailureMessage 'flutter test failed'
        $testSummary = 'passed (cargo test -p quirewise-platform-android -p quirewise-mobile-bridge, flutter analyze, flutter test)'
        Write-StageProgress -Step 5 -Total $totalSteps -Label 'Running quality checks' -State DONE -LogPath $logPath
    }

    # [6/8] Build Android APKs
    $apkStageDir = Join-Path $session.StageDir 'apk'
    $aabStageDir = Join-Path $session.StageDir 'aab'
    $collectedArtifacts = @()
    $modeFlag = if ($Configuration -eq 'Debug') { '--debug' } else { '--release' }
    $outSlug = if ($Configuration -eq 'Debug') { 'debug' } else { 'release' }
    $apkOutBase = Join-Path $mobileDir 'build/app/outputs/flutter-apk'
    $aabOutBase = Join-Path $mobileDir "build/app/outputs/bundle/$outSlug"

    if ($Format -in @('All', 'UniversalApk', 'Arm64Apk', 'SplitApks')) {
        Write-StageProgress -Step 6 -Total $totalSteps -Label 'Building Android APK' -State RUNNING -LogPath $logPath
        $null = New-Item -ItemType Directory -Force -Path $apkStageDir

        if ($Format -in @('All', 'UniversalApk')) {
            Invoke-CheckedCommand -FilePath 'flutter' -Arguments @('build', 'apk', $modeFlag) -WorkingDirectory $mobileDir -LogPath $logPath -FailureMessage 'Universal APK build failed'
            $src = Join-Path $apkOutBase "app-$outSlug.apk"
            $dst = Join-Path $apkStageDir "Quirewise-Mobile-$selectedVersion-android-universal.apk"
            Copy-Item -LiteralPath $src -Destination $dst -Force
            $collectedArtifacts += $dst
        }
        if ($Format -in @('All', 'Arm64Apk', 'SplitApks')) {
            Invoke-CheckedCommand -FilePath 'flutter' -Arguments @('build', 'apk', $modeFlag, '--target-platform', 'android-arm64') -WorkingDirectory $mobileDir -LogPath $logPath -FailureMessage 'ARM64 APK build failed'
            $src = Join-Path $apkOutBase "app-$outSlug.apk"
            $dst = Join-Path $apkStageDir "Quirewise-Mobile-$selectedVersion-android-arm64.apk"
            Copy-Item -LiteralPath $src -Destination $dst -Force
            $collectedArtifacts += $dst
        }
        if ($Format -eq 'SplitApks') {
            Invoke-CheckedCommand -FilePath 'flutter' -Arguments @('build', 'apk', $modeFlag, '--target-platform', 'android-x64') -WorkingDirectory $mobileDir -LogPath $logPath -FailureMessage 'x86_64 APK build failed'
            $x64Src = Join-Path $apkOutBase "app-$outSlug.apk"
            $x64Dst = Join-Path $apkStageDir "Quirewise-Mobile-$selectedVersion-android-x86_64.apk"
            Copy-Item -LiteralPath $x64Src -Destination $x64Dst -Force
            $collectedArtifacts += $x64Dst
        }
        Write-StageProgress -Step 6 -Total $totalSteps -Label 'Building Android APK' -State DONE -LogPath $logPath
    } else {
        Write-StageProgress -Step 6 -Total $totalSteps -Label 'Building Android APK' -State SKIPPED -LogPath $logPath
    }

    # [7/8] Build Android App Bundle (AAB)
    if ($Format -in @('All', 'Aab')) {
        Write-StageProgress -Step 7 -Total $totalSteps -Label 'Building Android App Bundle' -State RUNNING -LogPath $logPath
        $null = New-Item -ItemType Directory -Force -Path $aabStageDir
        Invoke-CheckedCommand -FilePath 'flutter' -Arguments @('build', 'appbundle', $modeFlag) -WorkingDirectory $mobileDir -LogPath $logPath -FailureMessage 'Android App Bundle build failed'
        $aabSrc = Join-Path $aabOutBase "app-$outSlug.aab"
        $aabDst = Join-Path $aabStageDir "Quirewise-Mobile-$selectedVersion-android.aab"
        Copy-Item -LiteralPath $aabSrc -Destination $aabDst -Force
        $collectedArtifacts += $aabDst
        Write-StageProgress -Step 7 -Total $totalSteps -Label 'Building Android App Bundle' -State DONE -LogPath $logPath
    } else {
        Write-StageProgress -Step 7 -Total $totalSteps -Label 'Building Android App Bundle' -State SKIPPED -LogPath $logPath
    }

    # [8/8] Verify APK/AAB integrity, 16 KB alignment, permissions, checksums, and publish
    Write-StageProgress -Step 8 -Total $totalSteps -Label 'Verifying release artifacts' -State RUNNING -LogPath $logPath
    $apkArtifacts = @($collectedArtifacts | Where-Object { $_.EndsWith('.apk') })
    foreach ($apk in $apkArtifacts) {
        $fingerprint = Get-AndroidApkSigner -ApkSigner $apkSigner -Path $apk
        if ($signingStatus -eq 'release-keystore-signed' -and $fingerprint -eq $quirewiseReleaseApkFingerprint -and
            -not $SkipLegacyUpgrade -and ($Format -ne 'All' -or $apk.EndsWith('-universal.apk'))) {
            if (-not (Test-Path -LiteralPath $LegacyKeystore -PathType Leaf)) {
                throw "The original Android keystore at '$LegacyKeystore' is required to build the legacy upgrade APK. Set -LegacyKeystore or use -SkipLegacyUpgrade to build regular APKs only."
            }
            $upgradeApk = Join-Path (Split-Path -Parent $apk) "$([IO.Path]::GetFileNameWithoutExtension($apk))-legacy-upgrade.apk"
            Write-BuildLogLine -LogPath $logPath -Message "Signing legacy upgrade APK '$upgradeApk'."
            New-LegacyUpgradeApk -ApkSigner $apkSigner -Apk $apk -OutputApk $upgradeApk `
                -LegacyKeystore (Resolve-Path -LiteralPath $LegacyKeystore).ProviderPath `
                -ReleaseKeystore (Resolve-Path -LiteralPath $resolvedStore).ProviderPath -KeyProperties $props
            $collectedArtifacts += $upgradeApk
        }
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $tmpVerify = Join-Path $session.StageDir '.verify-so'
    $null = New-Item -ItemType Directory -Force -Path $tmpVerify

    try {
        foreach ($art in $collectedArtifacts) {
            if ($art.EndsWith('.apk')) {
                & $zipalign -c -P 16 4 $art
                if ($LASTEXITCODE -ne 0) { throw "APK '$art' failed 16 KB ZIP alignment verification." }
                $badging = (& $aapt2 dump badging $art | Out-String)
                if ($LASTEXITCODE -ne 0 -or $badging -notmatch "versionCode='$nextVersionCode'" -or $badging -notmatch "versionName='$selectedVersion'") {
                    throw "APK '$art' badging version mismatch (expected $selectedVersion+$nextVersionCode)."
                }
                if ($badging -notmatch "(?m)^(?:min)?sdkVersion:'26'\r?$") {
                    throw "APK '$art' must support Android 8 (API 26)."
                }
                $perms = (& $aapt2 dump permissions $art | Out-String)
                foreach ($forbidden in @('android.permission.INTERNET', 'com.google.android.gms.permission.AD_ID', 'android.permission.READ_EXTERNAL_STORAGE', 'android.permission.WRITE_EXTERNAL_STORAGE', 'android.permission.MANAGE_EXTERNAL_STORAGE')) {
                    if ($perms -match [regex]::Escape($forbidden)) {
                        throw "APK '$art' declared forbidden permission '$forbidden'."
                    }
                }

                $zip = [System.IO.Compression.ZipFile]::OpenRead($art)
                try {
                    $requiredAbis = switch -Regex ([IO.Path]::GetFileName($art)) {
                        '-arm64(?:-legacy-upgrade)?\.apk$' { 'arm64-v8a' }
                        '-x86_64(?:-legacy-upgrade)?\.apk$' { 'x86_64' }
                        default { 'arm64-v8a'; 'x86_64' }
                    }
                    Assert-AndroidOfflineOcr -Zip $zip -Abis @($requiredAbis)
                    $soEntries = @($zip.Entries | Where-Object { $_.FullName.EndsWith('.so') })
                    if ($soEntries.Count -eq 0) { throw "APK '$art' contains zero native libraries." }
                    foreach ($e in $soEntries) {
                        if ($e.FullName -match 'armeabi-v7a|/x86/') {
                            throw "APK '$art' contains forbidden 32-bit native library '$($e.FullName)'."
                        }
                        if ($e.CompressedLength -ne $e.Length) {
                            throw "APK native library '$($e.FullName)' is compressed; must be uncompressed for 16 KB ELF alignment."
                        }
                        $outSo = Join-Path $tmpVerify ($e.FullName -replace '[\\/]', '_')
                        [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, $outSo, $true)
                        $headers = (& $readelf -l $outSo | Out-String)
                        if ($headers -notmatch 'LOAD[^\r\n]*(0x4000|0x10000)\b') {
                            throw "Native library '$($e.FullName)' inside '$art' failed 16 KB ELF alignment check."
                        }
                    }
                } finally {
                    $zip.Dispose()
                }
            } elseif ($PlayStore) {
                Assert-AndroidPlayBundle -Path $art -Bundletool $bundletool -Java $java -Jarsigner $jarsigner `
                    -Readelf $readelf -ScratchDir $tmpVerify -Version $selectedVersion -VersionCode $nextVersionCode
                Write-BuildLogLine -LogPath $logPath -Message 'Verified Play bundle signature, manifest, supported ABIs and 16 KB alignment.'
            } elseif ($art.EndsWith('.aab')) {
                $zip = [System.IO.Compression.ZipFile]::OpenRead($art)
                try {
                    Assert-AndroidOfflineOcr -Zip $zip -Abis @('arm64-v8a', 'x86_64') -Prefix 'base/'
                    $soEntries = @($zip.Entries | Where-Object { $_.FullName.EndsWith('.so') })
                    if ($soEntries.Count -eq 0) { throw "AAB '$art' contains zero native libraries." }
                    foreach ($e in $soEntries) {
                        if ($e.FullName -match 'armeabi-v7a|/x86/') {
                            throw "AAB '$art' contains forbidden 32-bit native library '$($e.FullName)'."
                        }
                    }
                } finally {
                    $zip.Dispose()
                }
            }
        }
    } finally {
        if (Test-Path -LiteralPath $tmpVerify) {
            Remove-Item -LiteralPath $tmpVerify -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    $artifactRecords = Write-Sha256Sums -StageDir $session.StageDir -ArtifactPaths $collectedArtifacts
    $stopwatch.Stop()
    $elapsedStr = Format-ElapsedDuration -Elapsed $stopwatch.Elapsed
    $gitCtx = Get-GitContext -RootDir $root
    $timestampIso = (Get-Date).ToString('o')

    $releaseMeta = [ordered]@{
        application_name     = 'Quirewise Mobile'
        version              = $selectedVersion
        build_number         = $selection.BuildNumber
        android_version_code = $nextVersionCode
        timestamp            = $timestampIso
        target_platform      = 'android'
        target_architectures = @('arm64-v8a', 'x86_64')
        build_configuration  = $Configuration
        artifact_format      = $Format
        git_commit           = $gitCtx.commit
        git_branch           = $gitCtx.branch
        git_dirty            = $gitCtx.dirty
        toolchain_versions   = [ordered]@{
            flutter = (Get-CommandVersionLine -CommandName 'flutter' -VersionArgs @('--version'))
            dart    = (Get-CommandVersionLine -CommandName 'dart')
            java    = (Get-CommandVersionLine -CommandName 'java' -VersionArgs @('-version'))
            rustc   = (Get-CommandVersionLine -CommandName 'rustc')
        }
        artifacts            = $artifactRecords
        signing_status       = $signingStatus
        checks_skipped       = [bool]$SkipChecks
        test_results         = $testSummary
        build_duration_sec   = [math]::Round($stopwatch.Elapsed.TotalSeconds, 2)
        build_status         = 'success'
    }
    Write-JsonAtomic -Path (Join-Path $session.StageDir 'release.json') -Data $releaseMeta
    $null = Write-ReleaseNotesMarkdown -StageDir $session.StageDir -RootDir $root -ReleaseMeta $releaseMeta -PreviousVersion $history.PreviousVersion

    $latestPayload = [ordered]@{
        application_name     = 'Quirewise Mobile'
        version              = $selectedVersion
        directory            = $selection.DirName
        build_number         = $selection.BuildNumber
        android_version_code = $nextVersionCode
        timestamp            = $timestampIso
        signing_status       = $signingStatus
        artifacts            = @($artifactRecords | ForEach-Object { $_.relative_path })
    }
    Write-StageProgress -Step 8 -Total $totalSteps -Label 'Verifying release artifacts' -State DONE -LogPath $logPath

    Publish-StagedRelease `
        -StageDir $session.StageDir `
        -TargetDir $selection.TargetDir `
        -LatestJsonPath (Join-Path $history.PlatformDir 'latest.json') `
        -LatestPayload $latestPayload

    Write-Host ''
    Write-Host '=================================================='
    Write-Host '                 BUILD SUCCESSFUL'
    Write-Host '=================================================='
    Write-Host ("Version      : {0} (build #{1})" -f $selectedVersion, $selection.BuildNumber)
    Write-Host ("Version code : {0}" -f $nextVersionCode)
    foreach ($rec in $artifactRecords) {
        Write-Host ("Artifact     : {0} ({1:N2} MB)" -f $rec.relative_path, ($rec.size_bytes / 1MB))
    }
    Write-Host ("Signing      : {0}" -f $signingStatus)
    Write-Host ("Output       : releases/mobile/{0}/" -f $selection.DirName)
    Write-Host ("Duration     : {0}" -f $elapsedStr)
    Write-Host 'Checksums    : SHA256SUMS.txt verified'
    Write-Host '=================================================='
}
catch {
    $errMsg = $_.Exception.Message
    Write-Host ''
    Write-Host "BUILD FAILED: $errMsg" -ForegroundColor Red
    if ($backups) {
        Restore-ReleaseFiles -Backups $backups
        Write-Host 'Restored pubspec.yaml to pre-build state.' -ForegroundColor Yellow
    }
    if ($session) {
        $failDir = Save-FailedBuild -ReleasesRoot $releasesRoot -Platform 'mobile' -Version $selectedVersion -StageDir $session.StageDir -ErrorMessage $errMsg
        Write-Host "Failure log saved to: $failDir" -ForegroundColor Yellow
    }
    exit 1
}
finally {
    $env:QUIREWISE_ALLOW_DEBUG_SIGNING = $previousDebugSigning
    $env:JAVA_HOME = $previousJavaHome
    Exit-BuildLock -Lock $lock
}
