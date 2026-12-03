<#
.SYNOPSIS
  Fetches pinned Android PDFium libraries (android-arm64, android-x64) into vendor/pdfium/<arch> after verifying SHA-256.
#>
[CmdletBinding()]
param([ValidateSet('android-arm64', 'android-x64')][string[]]$Arch = @('android-arm64', 'android-x64'))
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path $PSScriptRoot '../lib/Fetch-Pinned.ps1')
foreach ($a in $Arch) { Invoke-PinnedFetch -Name 'pdfium' -Arch $a -Root $root }
