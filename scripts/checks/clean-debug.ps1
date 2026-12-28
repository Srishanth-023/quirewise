<#
.SYNOPSIS
  Removes Cargo's unoptimized target/debug cache to reclaim disk space after tests.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$debugDir = Join-Path $root 'target\debug'

if (Test-Path -LiteralPath $debugDir -PathType Container) {
    $sumBytes = (Get-ChildItem -LiteralPath $debugDir -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    Remove-Item -LiteralPath $debugDir -Recurse -Force -ErrorAction SilentlyContinue
    $freedMb = [math]::Round($sumBytes / 1MB, 1)
    Write-Host "clean-debug: removed target/debug ($freedMb MB reclaimed)."
} else {
    Write-Host 'clean-debug: target/debug already clean.'
}
