<#
.SYNOPSIS
  Cross-compiles quirewise-mobile-bridge for Android ABIs with 16 KB ELF page alignment,
  copies pinned libpdfium.so libraries into jniLibs, and verifies PT_LOAD alignment.
#>
[CmdletBinding()]
param(
    [ValidateSet('arm64-v8a', 'x86_64')]
    [string[]]$Targets = @('arm64-v8a', 'x86_64'),
    [switch]$DebugBuild
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

if (-not $env:ANDROID_NDK_HOME -or -not (Test-Path $env:ANDROID_NDK_HOME)) {
    $candidate = Join-Path $env:LOCALAPPDATA 'Android\Sdk\ndk\28.2.13676358'
    if (Test-Path $candidate) {
        $env:ANDROID_NDK_HOME = $candidate
    } else {
        throw "ANDROID_NDK_HOME is not set and default NDK 28.2.13676358 was not found."
    }
}

$readelf = Join-Path $env:ANDROID_NDK_HOME 'toolchains\llvm\prebuilt\windows-x86_64\bin\llvm-readelf.exe'
if (-not (Test-Path $readelf)) {
    throw "llvm-readelf.exe not found at $readelf"
}

$jniLibs = Join-Path $root 'apps/mobile/android/app/src/main/jniLibs'
$pdfiumScript = Join-Path $PSScriptRoot 'fetch-pdfium.ps1'
& $pdfiumScript

# Size over speed for the phone library: the desktop profile in Cargo.toml is left as it is.
# panic stays "unwind" because the job queue and the bridge catch panics.
if (-not $DebugBuild) {
    $env:CARGO_PROFILE_RELEASE_OPT_LEVEL = 's'
    $env:CARGO_PROFILE_RELEASE_LTO = 'fat'
    $env:CARGO_PROFILE_RELEASE_CODEGEN_UNITS = '1'
}

$prevRustFlags = $env:RUSTFLAGS
$env:RUSTFLAGS = (($prevRustFlags, '-C link-arg=-Wl,-z,max-page-size=16384') | Where-Object { $_ }) -join ' '

Push-Location $root
try {
    $ndkArgs = @()
    foreach ($t in $Targets) {
        $ndkArgs += '-t'
        $ndkArgs += $t
    }
    $ndkArgs += @('-P', '26', '-o', $jniLibs, 'build', '--locked', '-p', 'quirewise-mobile-bridge')
    if (-not $DebugBuild) {
        $ndkArgs += '--release'
    }

    Write-Host "Building quirewise-mobile-bridge for $($Targets -join ', ')..."
    & cargo ndk @ndkArgs
    if ($LASTEXITCODE -ne 0) {
        throw "cargo ndk build failed with exit code $LASTEXITCODE"
    }

    $abiToVendor = @{
        'arm64-v8a' = 'android-arm64'
        'x86_64'    = 'android-x64'
    }

    foreach ($t in $Targets) {
        $vendorArch = $abiToVendor[$t]
        $srcPdfium = Join-Path $root "vendor/pdfium/$vendorArch/lib/libpdfium.so"
        if (-not (Test-Path $srcPdfium)) {
            throw "Missing pinned PDFium library at $srcPdfium"
        }
        $destDir = Join-Path $jniLibs $t
        New-Item -ItemType Directory -Force -Path $destDir | Out-Null
        Get-ChildItem -Path $destDir -Filter 'libpdfium_render-*.so' -ErrorAction SilentlyContinue | Remove-Item -Force
        Copy-Item -Path $srcPdfium -Destination (Join-Path $destDir 'libpdfium.so') -Force

        foreach ($soName in @('libquirewise_mobile_bridge.so', 'libpdfium.so')) {
            $soPath = Join-Path $destDir $soName
            if (-not (Test-Path $soPath)) {
                throw "Expected shared library missing: $soPath"
            }
            $headers = & $readelf -l $soPath | Out-String
            if ($headers -notmatch 'LOAD[^\r\n]*0x4000\b') {
                throw "ELF LOAD segment in $soPath is not 16 KB aligned (0x4000)."
            }
            Write-Host "Verified 16 KB ELF alignment: $t/$soName"
        }
    }
}
finally {
    $env:RUSTFLAGS = $prevRustFlags
    Pop-Location
}
