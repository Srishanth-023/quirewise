<#
.SYNOPSIS
  Signs Windows release files using the publisher's certificate or Artifact Signing profile.
#>
[CmdletBinding()]
param(
    [string[]]$Path,
    [switch]$CheckConfiguration,
    [switch]$VerifyOnly,
    [switch]$BundlerHook
)
$ErrorActionPreference = 'Stop'

function Find-SignTool {
    $command = Get-Command signtool.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }

    $sdk = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10/bin'
    $versions = Get-ChildItem -LiteralPath $sdk -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^\d+\.\d+\.\d+\.\d+$' } |
        Sort-Object { [version]$_.Name } -Descending
    $architectures = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64', 'x64' } else { 'x64' }
    foreach ($version in $versions) {
        foreach ($architecture in $architectures) {
            $candidate = Join-Path $version.FullName "$architecture/signtool.exe"
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
        }
    }
    throw 'SignTool was not found. Install the signing tools from the Windows SDK.'
}

function Get-SigningArguments {
    $timestamp = $env:QW_SIGN_TIMESTAMP_URL
    $arguments = @('sign', '/fd', 'SHA256', '/td', 'SHA256')
    if ($env:QW_SIGN_CERT_THUMBPRINT) {
        $thumbprint = $env:QW_SIGN_CERT_THUMBPRINT -replace '[\s\p{Cf}]', ''
        if ($thumbprint -notmatch '^[0-9A-Fa-f]{40}$') { throw 'QW_SIGN_CERT_THUMBPRINT must contain a 40-digit certificate thumbprint.' }
        $store = if ($env:QW_SIGN_CERT_STORE) { $env:QW_SIGN_CERT_STORE } else { 'CurrentUser' }
        if ($store -notin 'CurrentUser', 'LocalMachine') { throw 'QW_SIGN_CERT_STORE must be CurrentUser or LocalMachine.' }
        $certificate = Get-Item -LiteralPath "Cert:\$store\My\$thumbprint" -ErrorAction SilentlyContinue
        if (-not $certificate) { throw "The selected certificate was not found in $store My." }
        $usage = $certificate.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.37' }
        $codeSigning = $usage.EnhancedKeyUsages | Where-Object Value -eq '1.3.6.1.5.5.7.3.3'
        $now = Get-Date
        if (!$certificate.HasPrivateKey -or !$codeSigning -or $certificate.NotBefore -gt $now -or $certificate.NotAfter -le $now) {
            throw 'The selected certificate must be current and have Code Signing usage and an accessible private key.'
        }
        $arguments += '/s', 'My', '/sha1', $thumbprint
        if ($store -eq 'LocalMachine') { $arguments += '/sm' }
    } elseif ($env:QW_SIGN_PFX) {
        if (-not (Test-Path -LiteralPath $env:QW_SIGN_PFX -PathType Leaf)) { throw 'The code-signing PFX file was not found.' }
        $arguments += '/f', (Resolve-Path -LiteralPath $env:QW_SIGN_PFX).ProviderPath
        if ($env:QW_SIGN_PFX_PASSWORD) { $arguments += '/p', $env:QW_SIGN_PFX_PASSWORD }
    } elseif ($env:QW_SIGN_ENDPOINT -or $env:QW_SIGN_DLIB -or $env:QW_SIGN_METADATA) {
        if (!$env:QW_SIGN_DLIB -or !$env:QW_SIGN_METADATA -or
            !(Test-Path -LiteralPath $env:QW_SIGN_DLIB -PathType Leaf) -or
            !(Test-Path -LiteralPath $env:QW_SIGN_METADATA -PathType Leaf)) {
            throw 'Set QW_SIGN_DLIB and QW_SIGN_METADATA to the Artifact Signing DLL and metadata file.'
        }
        $arguments += '/dlib', $env:QW_SIGN_DLIB, '/dmdf', $env:QW_SIGN_METADATA
        if (!$timestamp) { $timestamp = 'http://timestamp.acs.microsoft.com' }
    } else {
        throw 'No code-signing credential configured. Set QW_SIGN_CERT_THUMBPRINT, QW_SIGN_PFX, or the Artifact Signing files.'
    }
    if (!$timestamp) { $timestamp = 'http://timestamp.digicert.com' }
    return $arguments + @('/tr', $timestamp)
}

if ($CheckConfiguration) {
    $null = Find-SignTool
    $null = Get-SigningArguments
    return
}

$files = @(foreach ($item in $Path) {
    $file = Get-Item -LiteralPath $item
    # NSIS passes its generated uninstaller to !uninstfinalize as a temporary PE file.
    $nsisUninstaller = $BundlerHook -and $file.Extension -eq '.tmp'
    if ($file.PSIsContainer -or (!$nsisUninstaller -and $file.Extension -notin '.exe', '.dll', '.msi')) {
        throw "Expected a signable file: $item"
    }
    # Tauri also passes vendor resources and toolchain DLLs. Keep their original publisher signatures.
    if (!$BundlerHook -or $nsisUninstaller -or $file.Extension -eq '.msi' -or
        $file.Name -match '^(quirewise(?:-desktop|-worker(?:-.+)?)?|uninstall(?:er)?)\.exe$|^Quirewise.*-setup\.exe$') {
        $file
    }
})
if ($files.Count -eq 0) {
    if ($BundlerHook) { return }
    throw 'No signable files were specified.'
}

$signtool = Find-SignTool
if (!$VerifyOnly) { $signArguments = Get-SigningArguments }
foreach ($file in $files) {
    if (!$VerifyOnly) {
        & $signtool @signArguments $file.FullName
        if ($LASTEXITCODE -ne 0) { throw "Signing failed for $($file.Name)." }
    }
    & $signtool verify /pa /tw $file.FullName
    if ($LASTEXITCODE -ne 0) { throw "Authenticode verification failed for $($file.Name)." }
}
