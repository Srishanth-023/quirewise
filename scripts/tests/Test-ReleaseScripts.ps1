<#
.SYNOPSIS
  Automated verification suite for Release-Common.ps1, build-desktop.ps1, and build-mobile.ps1.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $repoRoot 'scripts/lib/Release-Common.ps1')
. (Join-Path $repoRoot 'scripts/lib/Android-PlayBundle.ps1')
. (Join-Path $repoRoot 'scripts/lib/Desktop-Runtime.ps1')

$passed = 0
function Assert-True {
    param([bool]$Condition, [string]$Name)
    if (-not $Condition) { throw "ASSERTION FAILED: $Name" }
    $script:passed++
    Write-Host "  PASS: $Name" -ForegroundColor Green
}

function Assert-Throws {
    param([scriptblock]$Block, [string]$Name)
    $threw = $false
    try { & $Block } catch { $threw = $true }
    if (-not $threw) { throw "EXPECTED FAILURE DID NOT THROW: $Name" }
    $script:passed++
    Write-Host "  PASS (expected error): $Name" -ForegroundColor Green
}

# Sandbox root with spaces & Unicode characters
$sandbox = Join-Path $env:TEMP ("Quirewise Release Tests Üñîçødé " + [guid]::NewGuid().ToString('N').Substring(0, 6))
$null = New-Item -ItemType Directory -Force -Path $sandbox

try {
    Write-Host "Running Release Management Test Suite in: $sandbox"
    $playManifest = @'
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="in.struzon.quirewise"
    android:versionCode="13" android:versionName="1.3.0">
  <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="36"/>
  <uses-permission android:name="android.permission.USE_BIOMETRIC"/>
  <application android:allowBackup="false"/>
</manifest>
'@
    Assert-PlayBundleManifest -Manifest $playManifest -Version '1.3.0' -VersionCode 13
    Assert-Throws { Assert-PlayBundleManifest -Manifest ($playManifest.Replace('targetSdkVersion="36"', 'targetSdkVersion="35"')) -Version '1.3.0' -VersionCode 13 } 'Play bundle rejects an outdated target SDK'
    Assert-Throws { Assert-PlayBundleManifest -Manifest ($playManifest.Replace('minSdkVersion="26"', 'minSdkVersion="32"')) -Version '1.3.0' -VersionCode 13 } 'Play bundle preserves Android 8 compatibility'
    Assert-Throws { Assert-PlayBundleManifest -Manifest ($playManifest.Replace('android.permission.USE_BIOMETRIC', 'android.permission.INTERNET')) -Version '1.3.0' -VersionCode 13 } 'Play bundle rejects the INTERNET permission'
    Assert-Throws { Assert-PlayBundleManifest -Manifest ($playManifest.Replace('android:allowBackup="false"', 'android:debuggable="true" android:allowBackup="false"')) -Version '1.3.0' -VersionCode 13 } 'Play bundle rejects debuggable builds'
    Assert-Throws { Assert-PlayBundleManifest -Manifest $playManifest -Version '1.3.0' -VersionCode 14 } 'Play bundle rejects mismatched version metadata'

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $sample = [IO.Compression.ZipFile]::Open((Join-Path $sandbox 'ocr.zip'), 'Create')
    try {
        foreach ($path in @(
            'assets/mlkit-google-ocr-models/latin-model.tflite',
            'lib/arm64-v8a/libmlkit_google_ocr_pipeline.so'
        )) {
            $stream = $sample.CreateEntry($path).Open()
            try { $stream.WriteByte(1) } finally { $stream.Dispose() }
        }
        $null = $sample.CreateEntry('lib/x86_64/libmlkit_google_ocr_pipeline.so')
    } finally { $sample.Dispose() }

    $runtimeSource = Join-Path $sandbox 'pinned-runtime'
    $runtimeStage = Join-Path $sandbox 'ocr-runtime'
    $null = New-Item -ItemType Directory -Path $runtimeSource, $runtimeStage
    $crt = @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')
    foreach ($file in $crt) { Set-Content -LiteralPath (Join-Path $runtimeSource $file) -Value $file }
    Copy-DesktopRuntime -Source $runtimeSource -Destination $runtimeStage -Files $crt
    Assert-True (@(Get-ChildItem -File -LiteralPath $runtimeStage).Count -eq $crt.Count) 'OCR staging includes the app-local runtime'
    Assert-Throws { Copy-DesktopRuntime -Source $runtimeSource -Destination $runtimeStage -Files @('missing.dll') } 'Desktop staging rejects a missing app-local DLL'
    $sample = [IO.Compression.ZipFile]::OpenRead((Join-Path $sandbox 'ocr.zip'))
    try {
        Assert-AndroidOfflineOcr -Zip $sample -Abis @('arm64-v8a')
        Assert-Throws { Assert-AndroidOfflineOcr -Zip $sample -Abis @('arm64-v8a', 'x86_64') } 'Android release rejects an empty OCR pipeline for a supported ABI'
        Assert-Throws { Assert-AndroidOfflineOcr -Zip $sample -Abis @('arm64-v8a') -Prefix 'base/' } 'Android release rejects missing bundled model assets'
    } finally { $sample.Dispose() }

    $relRoot = Initialize-ReleaseDirectories -RootDir $sandbox
    Assert-True (Test-Path -LiteralPath (Join-Path $relRoot 'desktop')) 'Releases desktop dir initialized'
    Assert-True (Test-Path -LiteralPath (Join-Path $relRoot 'mobile')) 'Releases mobile dir initialized'
    Assert-True (Test-Path -LiteralPath (Join-Path $relRoot 'failed-builds')) 'Releases failed-builds dir initialized'
    Assert-True (Test-Path -LiteralPath (Join-Path $relRoot '.staging')) 'Releases .staging dir initialized'

    # 1. SemVer validation & semantic sorting
    Assert-True (Test-SemVerStrict '0.0.0') 'SemVer accepts 0.0.0'
    Assert-True (Test-SemVerStrict '1.10.2') 'SemVer accepts 1.10.2'
    Assert-True (-not (Test-SemVerStrict '1.2')) 'SemVer rejects 1.2'
    Assert-True (-not (Test-SemVerStrict '01.2.3')) 'SemVer rejects leading zero 01.2.3'
    Assert-True (-not (Test-SemVerStrict 'v1.2.3')) 'SemVer rejects v-prefix'
    Assert-True ((Compare-SemVer '1.10.0' '1.2.0') -gt 0) 'Compare-SemVer orders 1.10.0 > 1.2.0 numerically'
    Assert-True ((Get-HighestSemVer @('1.2.0', '1.10.0', '1.9.9')) -eq '1.10.0') 'Get-HighestSemVer picks 1.10.0'

    # 2. First release without history
    $hist0 = Get-ReleaseHistory -ReleasesRoot $relRoot -Platform 'desktop' -FallbackVersion '0.1.0'
    Assert-True ($hist0.PreviousVersion -eq '0.1.0') 'First release falls back to config version 0.1.0'
    $histZero = Get-ReleaseHistory -ReleasesRoot $relRoot -Platform 'mobile' -FallbackVersion 'bad'
    Assert-True ($histZero.PreviousVersion -eq '0.0.0') 'Invalid fallback defaults to 0.0.0'

    # 3. Interactive default accept & invalid retry
    $inputs = [Collections.Generic.Queue[string]]::new([string[]]@('bad-ver', '1.2', ''))
    $selDefault = Select-ReleaseVersion -History $hist0 -PromptReader { param($p) $inputs.Dequeue() }
    Assert-True ($selDefault.Version -eq '0.1.0' -and $selDefault.BuildNumber -eq 1 -and -not $selDefault.IsRebuild) 'Invalid inputs re-prompt and Enter accepts default'

    # 4. Stage + checksum + atomic publish 1.2.0
    $s1 = New-StagingSession -ReleasesRoot $relRoot -Platform 'desktop' -DirName '1.2.0'
    $art1 = Join-Path $s1.StageDir 'windows-x64/Quirewise-Desktop-1.2.0-windows-x64.msi'
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $art1)
    [IO.File]::WriteAllText($art1, 'dummy msi payload')
    Write-BuildLogLine -LogPath $s1.LogPath -Message 'Build 1.2.0 complete'
    $sums1 = Write-Sha256Sums -StageDir $s1.StageDir -ArtifactPaths @($art1)
    Write-JsonAtomic -Path (Join-Path $s1.StageDir 'release.json') -Data ([ordered]@{
        version = '1.2.0'; build_number = 1; build_status = 'success'; timestamp = '2026-12-03T10:00:00Z'; artifacts = $sums1
    })
    $dest1 = Join-Path $relRoot 'desktop/1.2.0'
    Publish-StagedRelease -StageDir $s1.StageDir -TargetDir $dest1 -LatestJsonPath (Join-Path $relRoot 'desktop/latest.json') -LatestPayload ([ordered]@{
        version = '1.2.0'; directory = '1.2.0'; build_number = 1
    })
    Assert-True (Test-Sha256Sums -ReleaseDir $dest1) 'Published 1.2.0 passes SHA256 verification'

    # 5. Independent mobile history unaffected by desktop 1.2.0
    $mHist = Get-ReleaseHistory -ReleasesRoot $relRoot -Platform 'mobile' -FallbackVersion '0.1.0'
    Assert-True ($mHist.PreviousVersion -eq '0.1.0') 'Mobile history remains independent of Desktop 1.2.0'

    # 6. Mobile monotonic versionCode + publish 1.0.0
    $ms1 = New-StagingSession -ReleasesRoot $relRoot -Platform 'mobile' -DirName '1.0.0'
    $apk1 = Join-Path $ms1.StageDir 'apk/Quirewise-Mobile-1.0.0-android-universal.apk'
    $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $apk1)
    [IO.File]::WriteAllText($apk1, 'dummy apk payload')
    Write-BuildLogLine -LogPath $ms1.LogPath -Message 'Mobile 1.0.0'
    $null = Write-Sha256Sums -StageDir $ms1.StageDir -ArtifactPaths @($apk1)
    Write-JsonAtomic -Path (Join-Path $ms1.StageDir 'release.json') -Data ([ordered]@{
        version = '1.0.0'; build_number = 1; android_version_code = 7; build_status = 'success'; timestamp = '2026-12-03T10:05:00Z'
    })
    Publish-StagedRelease -StageDir $ms1.StageDir -TargetDir (Join-Path $relRoot 'mobile/1.0.0') -LatestJsonPath (Join-Path $relRoot 'mobile/latest.json') -LatestPayload ([ordered]@{
        version = '1.0.0'; directory = '1.0.0'; android_version_code = 7
    })
    $mHist2 = Get-ReleaseHistory -ReleasesRoot $relRoot -Platform 'mobile'
    Assert-True ($mHist2.MaxVersionCode -eq 7 -and $mHist2.PreviousVersion -eq '1.0.0') 'Mobile history tracks MaxVersionCode = 7'

    # 7. Numbered rebuild of existing release without overwriting 1.2.0
    $dHist = Get-ReleaseHistory -ReleasesRoot $relRoot -Platform 'desktop'
    Assert-Throws { Select-ReleaseVersion -History $dHist -RequestedVersion '1.2.0' -NonInteractive } 'Existing version without -Rebuild throws in NonInteractive'
    $rebuildSlot = Select-ReleaseVersion -History $dHist -RequestedVersion '1.2.0' -Rebuild -NonInteractive
    Assert-True ($rebuildSlot.DirName -eq '1.2.0-build.2' -and $rebuildSlot.BuildNumber -eq 2 -and $rebuildSlot.IsRebuild) 'Rebuild assigns 1.2.0-build.2'

    # 8. Older version prompt warning & confirmation
    $olderInputs = [Collections.Generic.Queue[string]]::new([string[]]@('1.1.0', 'y'))
    $olderSel = Select-ReleaseVersion -History $dHist -PromptReader { param($p) $olderInputs.Dequeue() }
    Assert-True ($olderSel.Version -eq '1.1.0') 'Older version confirmed interactively succeeds'

    # 9. Corrupted latest.json & corrupted release.json recovery
    [IO.File]::WriteAllText((Join-Path $relRoot 'desktop/latest.json'), '{broken json!!!')
    $corruptDir = Join-Path $relRoot 'desktop/9.9.9'
    $null = New-Item -ItemType Directory -Force -Path $corruptDir
    [IO.File]::WriteAllText((Join-Path $corruptDir 'release.json'), 'not-json')
    $recovered = Get-ReleaseHistory -ReleasesRoot $relRoot -Platform 'desktop'
    Assert-True ($recovered.PreviousVersion -eq '1.2.0') 'History recovers cleanly from corrupted latest.json/release.json'

    # 10. Tampered artifact detection
    [IO.File]::WriteAllText($art1.Replace($s1.StageDir, $dest1), 'TAMPERED')
    Assert-Throws { Test-Sha256Sums -ReleaseDir $dest1 } 'SHA256 verification detects tampered artifact'

    # 11. Concurrency lock enforcement
    $lock1 = Enter-BuildLock -ReleasesRoot $relRoot -Platform 'desktop'
    Assert-Throws { Enter-BuildLock -ReleasesRoot $relRoot -Platform 'desktop' } 'Concurrent build lock rejects second desktop build'
    Exit-BuildLock -Lock $lock1
    $lock2 = Enter-BuildLock -ReleasesRoot $relRoot -Platform 'desktop'
    Exit-BuildLock -Lock $lock2
    Assert-True $true 'Released lock allows subsequent build'

    # 12. Version file backup/restore & failed-build archival
    $cfgFile = Join-Path $sandbox 'test config.json'
    [IO.File]::WriteAllText($cfgFile, '{"version":"0.1.0"}')
    $bak = Backup-ReleaseFiles -Paths @($cfgFile)
    [IO.File]::WriteAllText($cfgFile, '{"version":"9.9.9"}')
    Restore-ReleaseFiles -Backups $bak
    Assert-True (([IO.File]::ReadAllText($cfgFile)) -eq '{"version":"0.1.0"}') 'Backup/Restore reverts modified config file cleanly'

    $failStage = New-StagingSession -ReleasesRoot $relRoot -Platform 'desktop' -DirName '2.0.0'
    Write-BuildLogLine -LogPath $failStage.LogPath -Message 'Simulated compiler crash'
    $failArchive = Save-FailedBuild -ReleasesRoot $relRoot -Platform 'desktop' -Version '2.0.0' -StageDir $failStage.StageDir -ErrorMessage 'Compiler error'
    Assert-True ((Test-Path -LiteralPath (Join-Path $failArchive 'build.log')) -and -not (Test-Path -LiteralPath $failStage.StageDir)) 'Failed build archives log and cleans staging'

    # 13. Help & execution from outside repo root
    Push-Location $env:TEMP
    try {
        & (Join-Path $repoRoot 'scripts/build-desktop.ps1') -Help | Out-Null
        Assert-True ($LASTEXITCODE -eq 0) 'build-desktop.ps1 -Help runs from TEMP directory'
        & (Join-Path $repoRoot 'scripts/build-mobile.ps1') -Help | Out-Null
        Assert-True ($LASTEXITCODE -eq 0) 'build-mobile.ps1 -Help runs from TEMP directory'
    } finally {
        Pop-Location
    }

    # 14. RELEASE_NOTE.md generation
    $notesStage = New-StagingSession -ReleasesRoot $relRoot -Platform 'mobile' -DirName '1.3.0'
    $sampleMeta = [ordered]@{
        application_name     = 'Quirewise Mobile'
        version              = '1.3.0'
        build_number         = 1
        android_version_code = 8
        timestamp            = '2026-12-03T13:15:00+05:30'
        target_platform      = 'android'
        target_architectures = @('arm64-v8a', 'x86_64')
        build_configuration  = 'Release'
        signing_status       = 'signed'
        git_commit           = 'abc1234'
        git_branch           = 'main'
        git_dirty            = $false
        checks_skipped       = $false
        test_results         = 'flutter analyze clean; flutter test passed'
        build_duration_sec   = 12.5
        artifacts            = @(
            [ordered]@{
                relative_path = 'quirewise-1.3.0-arm64-v8a.apk'
                size_bytes    = 20971520
                sha256        = 'deadbeef'
            }
        )
    }
    $noteFile = Write-ReleaseNotesMarkdown -StageDir $notesStage.StageDir -RootDir $repoRoot -ReleaseMeta $sampleMeta -PreviousVersion '1.2.0'
    $noteText = [IO.File]::ReadAllText($noteFile)
    Assert-True ((Test-Path -LiteralPath $noteFile) -and $noteText -match '# Quirewise Mobile v1\.3\.0' -and $noteText -match 'quirewise-1\.3\.0-arm64-v8a\.apk' -and $noteText -match 'Previous Release') 'Write-ReleaseNotesMarkdown writes RELEASE_NOTE.md with version, artifacts, and previous release'
    Remove-Item -LiteralPath $notesStage.StageDir -Recurse -Force -ErrorAction SilentlyContinue

    # 15. Write-JsonAtomic overwrite works in Windows PowerShell 5.1 (no $null Replace path error)
    $atomicPath = Join-Path $sandbox 'atomic-latest.json'
    Write-JsonAtomic -Path $atomicPath -Data ([ordered]@{ version = '0.1.0' })
    Write-JsonAtomic -Path $atomicPath -Data ([ordered]@{ version = '1.0.0' })
    $atomicRead = (Get-Content -Raw -LiteralPath $atomicPath | ConvertFrom-Json).version
    Assert-True ($atomicRead -eq '1.0.0') 'Write-JsonAtomic overwrites existing JSON atomically'

    Write-Host ''
    Write-Host "ALL $passed RELEASE MANAGEMENT TESTS PASSED." -ForegroundColor Green
}
finally {
    Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
}
