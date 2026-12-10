<#
.SYNOPSIS
  Fails when a GitHub Actions workflow uses an external action that is not pinned to a full commit SHA.
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$bad = @()
foreach ($f in Get-ChildItem -LiteralPath (Join-Path $root '.github/workflows') -Filter '*.yml') {
    $n = 0
    foreach ($line in Get-Content -LiteralPath $f.FullName) {
        $n++
        if ($line -match '^\s*(?:-\s*)?uses:\s*(\S+)') {
            $ref = $Matches[1]
            if ($ref.StartsWith('./') -or $ref.StartsWith('docker://')) { continue }
            if ($ref -notmatch '@[0-9a-f]{40}$') { $bad += "$($f.Name):$n  $ref" }
        }
    }
}
if ($bad.Count -gt 0) {
    $bad | ForEach-Object { Write-Error $_ -ErrorAction Continue }
    throw "Unpinned GitHub Actions found ($($bad.Count)). Pin each to a full commit SHA."
}
Write-Host 'All GitHub Actions are pinned to full commit SHAs.'
