<#
.SYNOPSIS
  Generates flutter_rust_bridge Rust and Dart bindings for apps/mobile.
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)

$cfg = Join-Path $root 'crates/mobile-bridge/flutter_rust_bridge.yaml'
$pubspec = Join-Path $root 'apps/mobile/pubspec.yaml'
if (-not (Test-Path $pubspec)) {
    throw "apps/mobile/pubspec.yaml not found. Run flutter create first."
}

$bridgeDir = Join-Path $root 'crates/mobile-bridge'
$frbOut = "\\?\" + (Join-Path $bridgeDir 'src\frb_generated.rs')
Push-Location $bridgeDir
try {
    & flutter_rust_bridge_codegen generate `
        --rust-input crate::api `
        --rust-output $frbOut `
        --dart-output '..\..\apps\mobile\lib\src\rust' `
        --dart-root '..\..\apps\mobile' `
        --no-add-mod-to-lib `
        --no-web
    if ($LASTEXITCODE -ne 0) {
        throw "flutter_rust_bridge_codegen failed with exit code $LASTEXITCODE"
    }
    Write-Host "Generated FRB bridge cleanly."
}
finally {
    Pop-Location
}
