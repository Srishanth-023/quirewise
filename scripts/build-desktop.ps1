<#
.SYNOPSIS
  Independent Windows Desktop build and transactional release manager for Quirewise.
.DESCRIPTION
  Builds Windows x64 and/or ARM64 MSI installers and portable ZIP distributions into
  releases/desktop/<version>/ with semantic version management, SHA-256 checksums,
  release metadata, build logs, and rollback on failure.
.EXAMPLE
  .\scripts\build-desktop.ps1
  .\scripts\build-desktop.ps1 -Version "1.2.1" -Architecture x64 -NonInteractive
  .\scripts\build-desktop.ps1 -Version "1.2.1" -Architecture All -NonInteractive
#>
[CmdletBinding()]
param(
    [string]$Version,
    [ValidateSet('x64', 'arm64', 'All', '')]
    [string]$Architecture = '',
    [ValidateSet('Release', 'Debug')]
    [string]$Configuration = 'Release',
    [ValidateSet('All', 'Msi', 'Portable')]
    [string]$Bundles = 'All',
    [switch]$Rebuild,
    [switch]$Clean,
    [switch]$SkipChecks,
    [switch]$AllowOlder,
    [switch]$NonInteractive,
    [string]$WixZip,
    [string]$SigningPfx,
    [string]$SigningCertThumbprint,
    [switch]$RequireSigning,
    [string]$ReleasesDir,
    [switch]$Help
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if ($Help) {
    Get-Help -Full $PSCommandPath
    exit 0
}

. (Join-Path $PSScriptRoot 'lib/Release-Common.ps1')

$root = Get-QuirewiseRepoRoot -StartDir $PSScriptRoot
$releasesRoot = Initialize-ReleaseDirectories -RootDir $root -ReleasesRoot $ReleasesDir
$tauriConfPath = Join-Path $root 'apps/desktop/src-tauri/tauri.conf.json'
$desktopCargoPath = Join-Path $root 'apps/desktop/src-tauri/Cargo.toml'
$cargoLockPath = Join-Path $root 'Cargo.lock'
$uiPkgPath = Join-Path $root 'apps/desktop/ui/package.json'
$desktopDir = Join-Path $root 'apps/desktop'
$uiDir = Join-Path $root 'apps/desktop/ui'

$currentDesktopVersion = (Get-Content -Raw -LiteralPath $tauriConfPath | ConvertFrom-Json).version
$history = Get-ReleaseHistory -ReleasesRoot $releasesRoot -Platform 'desktop' -FallbackVersion $currentDesktopVersion

$hostArch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
if ([string]::IsNullOrWhiteSpace($Architecture)) {
    if ($NonInteractive) {
        $Architecture = $hostArch
    } else {
        Write-Host ''
        Write-Host "Target architecture options: [1] x64, [2] arm64, [3] All (default: $hostArch)"
        $archInput = (Read-Host -Prompt "Select architecture [$hostArch]").Trim().ToLowerInvariant()
        $Architecture = switch ($archInput) {
            ''      { $hostArch }
            '1'     { 'x64' }
            'x64'   { 'x64' }
            '2'     { 'arm64' }
            'arm64' { 'arm64' }
            '3'     { 'All' }
            'all'   { 'All' }
            default { throw "Invalid architecture choice '$archInput'." }
        }
    }
}

$selection = Select-ReleaseVersion `
    -History $history `
    -RequestedVersion $Version `
    -Rebuild:$Rebuild `
    -NonInteractive:$NonInteractive `
    -AllowOlder:$AllowOlder `
    -Title 'QUIREWISE DESKTOP BUILD'

$selectedVersion = $selection.Version
$archList = if ($Architecture -eq 'All') { @('x64', 'arm64') } else { @($Architecture) }
$archToTarget = @{
    'x64'   = 'x86_64-pc-windows-msvc'
    'arm64' = 'aarch64-pc-windows-msvc'
}

$lock = $null
$session = $null
$backups = $null
$stopwatch = [Diagnostics.Stopwatch]::StartNew()
$totalSteps = 8
$signingConfigured = $false
$signingStatus = 'unsigned'
$testSummary = if ($SkipChecks) { 'skipped' } else { 'pending' }

# Apply temporary signing env overrides safely if passed via parameters
$prevPfx = $env:QW_SIGN_PFX
$prevThumb = $env:QW_SIGN_CERT_THUMBPRINT
if ($SigningPfx -and $SigningCertThumbprint) {
    throw 'Choose either -SigningPfx or -SigningCertThumbprint.'
}
if ($SigningPfx) {
    $env:QW_SIGN_PFX = (Resolve-Path -LiteralPath $SigningPfx).ProviderPath
    $env:QW_SIGN_CERT_THUMBPRINT = $null
}
if ($SigningCertThumbprint) { $env:QW_SIGN_CERT_THUMBPRINT = $SigningCertThumbprint }

try {
    $lock = Enter-BuildLock -ReleasesRoot $releasesRoot -Platform 'desktop'
    $session = New-StagingSession -ReleasesRoot $releasesRoot -Platform 'desktop' -DirName $selection.DirName
    $logPath = $session.LogPath

    Write-Host ''
    Write-Host '=================================================='
    Write-Host '             QUIREWISE DESKTOP BUILDER'
    Write-Host '=================================================='
    Write-Host ''
    Write-Host ("Previous version : {0}" -f $history.PreviousVersion)
    Write-Host ("Release version  : {0} ({1})" -f $selectedVersion, $selection.DirName)
    Write-Host ("Target           : Windows ({0})" -f ($archList -join ', '))
    Write-Host ("Bundles          : {0}" -f $Bundles)
    Write-Host ("Build mode       : {0}" -f $Configuration)
    Write-Host ''
    Write-BuildLogLine -LogPath $logPath -Message "Starting Desktop build v$selectedVersion ($($selection.DirName)) arch=$($archList -join ',') mode=$Configuration bundles=$Bundles"

    # [1/8] Validate tools & signing
    Write-StageProgress -Step 1 -Total $totalSteps -Label 'Validating development environment' -State RUNNING -LogPath $logPath
    foreach ($tool in @('rustc', 'cargo', 'rustup', 'node', 'pnpm')) {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            throw "Required tool '$tool' was not found in PATH."
        }
    }
    Push-Location -LiteralPath $root
    try {
        $installedTargets = @(& rustup target list --installed)
    } finally {
        Pop-Location
    }
    foreach ($a in $archList) {
        $triple = $archToTarget[$a]
        if ($installedTargets -notcontains $triple) {
            throw "Rust target '$triple' is not installed. Run: rustup target add $triple"
        }
    }
    if ($WixZip) {
        $wixDir = Join-Path $env:LOCALAPPDATA 'tauri/WixTools314'
        if (-not (Test-Path -LiteralPath (Join-Path $wixDir 'light.exe'))) {
            $pinnedWix = '6ac824e1642d6f7277d0ed7ea09411a508f6116ba6fae0aa5f2c7daa2ff43d31'
            if ((Get-FileHash -Algorithm SHA256 -LiteralPath $WixZip).Hash.ToLowerInvariant() -ne $pinnedWix) {
                throw "WixZip '$WixZip' failed SHA-256 verification."
            }
            $null = New-Item -ItemType Directory -Force -Path $wixDir
            Expand-Archive -LiteralPath $WixZip -DestinationPath $wixDir -Force
        }
    }

    $signScript = Join-Path $root 'scripts/release/sign.ps1'
    $hasSigningEnv = [bool]($env:QW_SIGN_PFX -or $env:QW_SIGN_CERT_THUMBPRINT -or
        $env:QW_SIGN_DLIB -or $env:QW_SIGN_METADATA -or $env:QW_SIGN_ENDPOINT)
    if ($hasSigningEnv) {
        & $signScript -CheckConfiguration
        $signingConfigured = $true
    } elseif ($RequireSigning) {
        throw 'Signing was required (-RequireSigning) but no signing credentials (QW_SIGN_PFX / QW_SIGN_CERT_THUMBPRINT / Artifact Signing) are configured.'
    } else {
        Write-Warning 'Code-signing credentials not configured; artifacts will be packaged unsigned.'
        Write-BuildLogLine -LogPath $logPath -Message 'WARN: Signing credentials not configured; artifacts will be unsigned.'
    }
    Write-StageProgress -Step 1 -Total $totalSteps -Label 'Validating development environment' -State DONE -LogPath $logPath

    # [2/8] Fetch native engines & install UI dependencies
    Write-StageProgress -Step 2 -Total $totalSteps -Label 'Resolving native engines and UI deps' -State RUNNING -LogPath $logPath
    foreach ($a in $archList) {
        $pdfiumExe = Join-Path $root "vendor/pdfium/$a/bin/pdfium.dll"
        $qpdfDir = Get-ChildItem -LiteralPath (Join-Path $root "vendor/qpdf/$a") -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not (Test-Path -LiteralPath $pdfiumExe)) {
            Invoke-CheckedScript -ScriptPath (Join-Path $root 'scripts/fetch/fetch-pdfium.ps1') -NamedArgs @{ Arch = $a } -LogPath $logPath -FailureMessage "fetch-pdfium ($a) failed"
        }
        if (-not $qpdfDir) {
            Invoke-CheckedScript -ScriptPath (Join-Path $root 'scripts/fetch/fetch-qpdf.ps1') -NamedArgs @{ Arch = $a } -LogPath $logPath -FailureMessage "fetch-qpdf ($a) failed"
        }
    }
    Invoke-CheckedCommand -FilePath 'pnpm' -Arguments @('-C', $uiDir, 'install', '--frozen-lockfile') -WorkingDirectory $root -LogPath $logPath -FailureMessage 'pnpm install failed'
    Write-StageProgress -Step 2 -Total $totalSteps -Label 'Resolving native engines and UI deps' -State DONE -LogPath $logPath

    # [3/8] Synchronize desktop version (transactional backup)
    Write-StageProgress -Step 3 -Total $totalSteps -Label 'Synchronizing desktop version' -State RUNNING -LogPath $logPath
    $backups = Backup-ReleaseFiles -Paths @($tauriConfPath, $desktopCargoPath, $cargoLockPath, $uiPkgPath)

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $tauriJson = Get-Content -Raw -LiteralPath $tauriConfPath | ConvertFrom-Json
    $tauriJson.version = $selectedVersion
    [IO.File]::WriteAllText($tauriConfPath, ($tauriJson | ConvertTo-Json -Depth 12) + "`n", $utf8NoBom)

    $uiJson = Get-Content -Raw -LiteralPath $uiPkgPath | ConvertFrom-Json
    $uiJson.version = $selectedVersion
    [IO.File]::WriteAllText($uiPkgPath, ($uiJson | ConvertTo-Json -Depth 12) + "`n", $utf8NoBom)

    $cargoText = [IO.File]::ReadAllText($desktopCargoPath, [Text.Encoding]::UTF8)
    $updatedCargo = [regex]::Replace($cargoText, '(?m)^version\s*=\s*"[^"]+"', "version = `"$selectedVersion`"", 1)
    [IO.File]::WriteAllText($desktopCargoPath, $updatedCargo, $utf8NoBom)

    Invoke-CheckedCommand -FilePath 'cargo' -Arguments @('update', '-p', 'quirewise-desktop', '--offline') -WorkingDirectory $root -LogPath $logPath -FailureMessage 'Cargo.lock desktop version sync failed'
    Write-StageProgress -Step 3 -Total $totalSteps -Label 'Synchronizing desktop version' -State DONE -LogPath $logPath

    # [4/8] Pre-build quality checks
    if ($SkipChecks) {
        Write-StageProgress -Step 4 -Total $totalSteps -Label 'Running quality checks' -State SKIPPED -LogPath $logPath
        Write-Warning 'Pre-build checks skipped by -SkipChecks.'
    } else {
        Write-StageProgress -Step 4 -Total $totalSteps -Label 'Running quality checks' -State RUNNING -LogPath $logPath
        Invoke-CheckedScript -ScriptPath (Join-Path $root 'scripts/checks/check-deps.ps1') -LogPath $logPath -FailureMessage 'check-deps.ps1 failed'
        Invoke-CheckedCommand -FilePath 'pnpm' -Arguments @('-C', $uiDir, 'check') -WorkingDirectory $root -LogPath $logPath -FailureMessage 'svelte-check failed'
        Invoke-CheckedCommand -FilePath 'pnpm' -Arguments @('-C', $uiDir, 'lint') -WorkingDirectory $root -LogPath $logPath -FailureMessage 'UI lint failed'
        Invoke-CheckedCommand -FilePath 'pnpm' -Arguments @('-C', $uiDir, 'test', '--pool=forks', '--maxWorkers=1') -WorkingDirectory $root -LogPath $logPath -FailureMessage 'Desktop UI tests failed'
        Invoke-CheckedCommand -FilePath 'cargo' -Arguments @('test', '--locked', '-p', 'quirewise-desktop') -WorkingDirectory $root -LogPath $logPath -FailureMessage 'quirewise-desktop Rust tests failed'
        $testSummary = 'passed (check-deps, svelte-check, eslint/visual-lint, vitest, cargo test -p quirewise-desktop)'
        Write-StageProgress -Step 4 -Total $totalSteps -Label 'Running quality checks' -State DONE -LogPath $logPath
    }

    # [5/8] Regenerate IPC types & build Svelte frontend
    Write-StageProgress -Step 5 -Total $totalSteps -Label 'Generating IPC types and building UI' -State RUNNING -LogPath $logPath
    if ($Clean) {
        $distDir = Join-Path $uiDir 'dist'
        if (Test-Path -LiteralPath $distDir) { Remove-Item -LiteralPath $distDir -Recurse -Force }
    }
    Invoke-CheckedCommand -FilePath 'pnpm' -Arguments @('-C', $uiDir, 'gen:types') -WorkingDirectory $root -LogPath $logPath -FailureMessage 'IPC TypeScript binding generation failed'
    Invoke-CheckedCommand -FilePath 'pnpm' -Arguments @('-C', $uiDir, 'build') -WorkingDirectory $root -LogPath $logPath -FailureMessage 'Frontend Vite build failed'
    Write-StageProgress -Step 5 -Total $totalSteps -Label 'Generating IPC types and building UI' -State DONE -LogPath $logPath

    # Prepare release notes fallback in staging if docs/releases/<ver>.md does not exist
    $docNotes = Join-Path $root "docs/releases/$selectedVersion.md"
    $effectiveNotes = if (Test-Path -LiteralPath $docNotes -PathType Leaf) {
        $docNotes
    } else {
        $stagedNotes = Join-Path $session.StageDir 'Release Notes.md'
        $latestDoc = Get-ChildItem -LiteralPath (Join-Path $root 'docs/releases') -Filter '*.md' -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 1
        if ($latestDoc) {
            Copy-Item -LiteralPath $latestDoc.FullName -Destination $stagedNotes -Force
        } else {
            [IO.File]::WriteAllText($stagedNotes, "# Quirewise Desktop $selectedVersion`n", $utf8NoBom)
        }
        $stagedNotes
    }

    # [6/8] Compile worker & package MSI installers
    Write-StageProgress -Step 6 -Total $totalSteps -Label 'Building Rust backend and MSI' -State RUNNING -LogPath $logPath
    $collectedArtifacts = @()
    $tauriCli = Join-Path $uiDir 'node_modules/.bin/tauri.cmd'
    if (-not (Test-Path -LiteralPath $tauriCli -PathType Leaf)) {
        throw "Tauri CLI not found at '$tauriCli'."
    }
    $cargoProfile = if ($Configuration -eq 'Debug') { 'debug' } else { 'release' }

    foreach ($a in $archList) {
        $triple = $archToTarget[$a]
        $archOutDir = Join-Path $session.StageDir "windows-$a"
        $null = New-Item -ItemType Directory -Force -Path $archOutDir

        if ($Configuration -eq 'Debug') {
            Invoke-CheckedCommand -FilePath 'cargo' -Arguments @('build', '--locked', '-p', 'quirewise-worker', '--target', $triple) -WorkingDirectory $root -LogPath $logPath -FailureMessage "Building worker ($a debug) failed"
            $stageDirTauri = Join-Path $desktopDir 'src-tauri/staging'
            $null = New-Item -ItemType Directory -Force -Path $stageDirTauri
            Copy-Item -LiteralPath (Join-Path $root "target/$triple/debug/quirewise-worker.exe") -Destination (Join-Path $stageDirTauri "quirewise-worker-$triple.exe") -Force
            Invoke-CheckedScript -ScriptPath (Join-Path $root 'scripts/package/stage-installer.ps1') -NamedArgs @{ Target = $triple; SkipBuild = $true; ReleaseNotesPath = $effectiveNotes } -LogPath $logPath -FailureMessage "Staging installer ($a) failed"
        } else {
            Invoke-CheckedScript -ScriptPath (Join-Path $root 'scripts/package/stage-installer.ps1') -NamedArgs @{ Target = $triple; ReleaseNotesPath = $effectiveNotes } -LogPath $logPath -FailureMessage "Staging installer ($a) failed"
        }

        if ($Bundles -in @('All', 'Msi')) {
            $tauriArgs = @('build', '--target', $triple, '--bundles', 'msi', '--config', 'src-tauri/tauri.bundle.conf.json')
            if ($Configuration -eq 'Debug') { $tauriArgs += '--debug' }
            if ($signingConfigured) { $tauriArgs += @('--config', 'src-tauri/tauri.sign.conf.json') }
            $tauriArgs += @('--', '--locked')
            Invoke-CheckedCommand -FilePath $tauriCli -Arguments $tauriArgs -WorkingDirectory $desktopDir -LogPath $logPath -FailureMessage "Tauri MSI build ($a) failed"

            $msiSrc = Get-ChildItem -LiteralPath (Join-Path $root "target/$triple/$cargoProfile/bundle/msi") -File -Filter "*.msi" |
                Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if (-not $msiSrc) {
                throw "No .msi installer produced for $triple under target/$triple/$cargoProfile/bundle/msi."
            }
            $msiDest = Join-Path $archOutDir "Quirewise-Desktop-$selectedVersion-windows-$a.msi"
            Copy-Item -LiteralPath $msiSrc.FullName -Destination $msiDest -Force
            if ($signingConfigured) {
                & $signScript -Path $msiDest -VerifyOnly 2>&1 | Tee-Object -FilePath $logPath -Append | Out-Null
            }
            $collectedArtifacts += $msiDest
        } else {
            $buildArgs = @('build', '--locked', '-p', 'quirewise-desktop', '--target', $triple)
            if ($Configuration -eq 'Release') { $buildArgs += '--release' }
            Invoke-CheckedCommand -FilePath 'cargo' -Arguments $buildArgs -WorkingDirectory $root -LogPath $logPath -FailureMessage "Building quirewise-desktop ($a) failed"
        }

        if ($a -eq 'arm64') {
            $verifyBin = Join-Path $root "target/$triple/$cargoProfile"
            Invoke-CheckedScript -ScriptPath (Join-Path $root 'scripts/checks/verify-arm64.ps1') -NamedArgs @{ Path = @($verifyBin) } -LogPath $logPath -FailureMessage 'ARM64 PE architecture verification failed'
        }

        # [7/8] Portable ZIP packaging (reusing make-portable.ps1 when Release)
        if ($Bundles -in @('All', 'Portable')) {
            $zipName = "Quirewise-Desktop-$selectedVersion-windows-$a-portable.zip"
            if ($Configuration -eq 'Release') {
                Invoke-CheckedScript -ScriptPath (Join-Path $root 'scripts/package/make-portable.ps1') -NamedArgs @{ Target = $triple; OutDir = $archOutDir; ZipName = $zipName; Sign = $signingConfigured } -LogPath $logPath -FailureMessage "make-portable.ps1 failed for $a"
            } else {
                # Debug portable packaging mirror
                $pFolder = Join-Path $archOutDir "Quirewise-$selectedVersion-portable-$a"
                $null = New-Item -ItemType Directory -Force -Path $pFolder
                $dbgDesktop = Join-Path $root "target/$triple/debug/quirewise-desktop.exe"
                $dbgMain = Join-Path $root "target/$triple/debug/quirewise.exe"
                $dbgApp = if (Test-Path -LiteralPath $dbgDesktop) { $dbgDesktop } else { $dbgMain }
                Copy-Item -LiteralPath $dbgApp -Destination (Join-Path $pFolder 'quirewise.exe')
                Copy-Item -LiteralPath (Join-Path $root "target/$triple/debug/quirewise-worker.exe") -Destination (Join-Path $pFolder 'quirewise-worker.exe')
                Copy-Item -LiteralPath (Join-Path $desktopDir 'src-tauri/staging/vcruntime140.dll') -Destination $pFolder
                Copy-Item -LiteralPath (Join-Path $desktopDir 'src-tauri/staging/native') -Destination (Join-Path $pFolder 'native') -Recurse
                if ($signingConfigured) {
                    $portableExecutables = @('quirewise.exe', 'quirewise-worker.exe' | ForEach-Object { Join-Path $pFolder $_ })
                    & $signScript -Path $portableExecutables 2>&1 | Tee-Object -FilePath $logPath -Append | Out-Null
                }
                Compress-Archive -Path $pFolder -DestinationPath (Join-Path $archOutDir $zipName) -Force
                Remove-Item -LiteralPath $pFolder -Recurse -Force
            }
            $zipDest = Join-Path $archOutDir $zipName
            if (-not (Test-Path -LiteralPath $zipDest -PathType Leaf)) {
                throw "Expected portable ZIP missing: $zipDest"
            }
            $collectedArtifacts += $zipDest
        }

        # Clean transient staging directory if any remains
        $tauriStage = Join-Path $desktopDir 'src-tauri/staging'
        if (Test-Path -LiteralPath $tauriStage) {
            Remove-Item -LiteralPath $tauriStage -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    if ($signingConfigured) { $signingStatus = 'signed-verified' }
    Write-StageProgress -Step 6 -Total $totalSteps -Label 'Building Rust backend and MSI' -State DONE -LogPath $logPath
    Write-StageProgress -Step 7 -Total $totalSteps -Label 'Packaging portable ZIP archives' -State DONE -LogPath $logPath

    # [8/8] Checksums, metadata, and atomic publication
    Write-StageProgress -Step 8 -Total $totalSteps -Label 'Generating checksums and publishing' -State RUNNING -LogPath $logPath
    $artifactRecords = Write-Sha256Sums -StageDir $session.StageDir -ArtifactPaths $collectedArtifacts
    $stopwatch.Stop()
    $elapsedStr = Format-ElapsedDuration -Elapsed $stopwatch.Elapsed
    $gitCtx = Get-GitContext -RootDir $root
    $timestampIso = (Get-Date).ToString('o')

    $releaseMeta = [ordered]@{
        application_name   = 'Quirewise Desktop'
        version            = $selectedVersion
        build_number       = $selection.BuildNumber
        android_version_code = $null
        timestamp          = $timestampIso
        target_platform    = 'windows'
        target_architectures = $archList
        build_configuration = $Configuration
        bundles            = $Bundles
        git_commit         = $gitCtx.commit
        git_branch         = $gitCtx.branch
        git_dirty          = $gitCtx.dirty
        toolchain_versions = [ordered]@{
            rustc = (Get-CommandVersionLine -CommandName 'rustc')
            cargo = (Get-CommandVersionLine -CommandName 'cargo')
            node  = (Get-CommandVersionLine -CommandName 'node')
            pnpm  = (Get-CommandVersionLine -CommandName 'pnpm')
        }
        artifacts          = $artifactRecords
        signing_status     = $signingStatus
        checks_skipped     = [bool]$SkipChecks
        test_results       = $testSummary
        build_duration_sec = [math]::Round($stopwatch.Elapsed.TotalSeconds, 2)
        build_status       = 'success'
    }
    Write-JsonAtomic -Path (Join-Path $session.StageDir 'release.json') -Data $releaseMeta
    $null = Write-ReleaseNotesMarkdown -StageDir $session.StageDir -RootDir $root -ReleaseMeta $releaseMeta -PreviousVersion $history.PreviousVersion

    $latestPayload = [ordered]@{
        application_name     = 'Quirewise Desktop'
        version              = $selectedVersion
        directory            = $selection.DirName
        build_number         = $selection.BuildNumber
        timestamp            = $timestampIso
        target_architectures = $archList
        signing_status       = $signingStatus
        artifacts            = @($artifactRecords | ForEach-Object { $_.relative_path })
    }
    Write-StageProgress -Step 8 -Total $totalSteps -Label 'Generating checksums and publishing' -State DONE -LogPath $logPath

    Publish-StagedRelease `
        -StageDir $session.StageDir `
        -TargetDir $selection.TargetDir `
        -LatestJsonPath (Join-Path $history.PlatformDir 'latest.json') `
        -LatestPayload $latestPayload

    Write-Host ''
    Write-Host '=================================================='
    Write-Host '                 BUILD SUCCESSFUL'
    Write-Host '=================================================='
    Write-Host ("Version    : {0} (build #{1})" -f $selectedVersion, $selection.BuildNumber)
    Write-Host ("Target     : Windows ({0})" -f ($archList -join ', '))
    foreach ($rec in $artifactRecords) {
        Write-Host ("Artifact   : {0} ({1:N2} MB)" -f $rec.relative_path, ($rec.size_bytes / 1MB))
    }
    Write-Host ("Signing    : {0}" -f $signingStatus)
    Write-Host ("Output     : releases/desktop/{0}/" -f $selection.DirName)
    Write-Host ("Duration   : {0}" -f $elapsedStr)
    Write-Host 'Checksums  : SHA256SUMS.txt verified'
    Write-Host '=================================================='
}
catch {
    $errMsg = $_.Exception.Message
    Write-Host ''
    Write-Host "BUILD FAILED: $errMsg" -ForegroundColor Red
    if ($backups) {
        Restore-ReleaseFiles -Backups $backups
        Write-Host 'Restored version configuration files to pre-build state.' -ForegroundColor Yellow
    }
    if ($session) {
        $failDir = Save-FailedBuild -ReleasesRoot $releasesRoot -Platform 'desktop' -Version $selectedVersion -StageDir $session.StageDir -ErrorMessage $errMsg
        Write-Host "Failure log saved to: $failDir" -ForegroundColor Yellow
    }
    exit 1
}
finally {
    if ($Configuration -eq 'Release') {
        $cleanScript = Join-Path $root 'scripts/checks/clean-debug.ps1'
        if (Test-Path -LiteralPath $cleanScript -PathType Leaf) {
            & $cleanScript
        }
    }
    if ($SigningPfx) {
        if ($null -eq $prevPfx) { Remove-Item Env:QW_SIGN_PFX -ErrorAction SilentlyContinue } else { $env:QW_SIGN_PFX = $prevPfx }
    }
    if ($SigningCertThumbprint) {
        if ($null -eq $prevThumb) { Remove-Item Env:QW_SIGN_CERT_THUMBPRINT -ErrorAction SilentlyContinue } else { $env:QW_SIGN_CERT_THUMBPRINT = $prevThumb }
    }
    Exit-BuildLock -Lock $lock
}
