<#
.SYNOPSIS
  Shared transactional release, semantic versioning, locking, checksum, and metadata helpers
  for Quirewise Desktop and Mobile build scripts.
#>

Set-StrictMode -Version Latest

function Get-QuirewiseRepoRoot {
    [CmdletBinding()]
    param(
        [string]$StartDir = $PSScriptRoot
    )
    $dir = (Resolve-Path -LiteralPath $StartDir).ProviderPath
    while ($dir) {
        if ((Test-Path -LiteralPath (Join-Path $dir 'Cargo.toml') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $dir 'scripts') -PathType Container)) {
            return $dir
        }
        $parent = Split-Path -Parent $dir
        if ($parent -eq $dir) { break }
        $dir = $parent
    }
    throw "Could not locate Quirewise repository root from '$StartDir'."
}

function Test-SemVerStrict {
    [CmdletBinding()]
    param([AllowEmptyString()][string]$Version)
    if ([string]::IsNullOrWhiteSpace($Version)) { return $false }
    return ($Version -match '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$')
}

function ConvertTo-SemVerTuple {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Version)
    if (-not (Test-SemVerStrict -Version $Version)) {
        throw "Invalid semantic version '$Version'. Expected MAJOR.MINOR.PATCH (e.g. 1.2.1)."
    }
    $parts = $Version.Split('.')
    return @([uint64]$parts[0], [uint64]$parts[1], [uint64]$parts[2])
}

function Compare-SemVer {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Left,
        [Parameter(Mandatory)][string]$Right
    )
    $a = ConvertTo-SemVerTuple -Version $Left
    $b = ConvertTo-SemVerTuple -Version $Right
    for ($i = 0; $i -lt 3; $i++) {
        if ($a[$i] -lt $b[$i]) { return -1 }
        if ($a[$i] -gt $b[$i]) { return 1 }
    }
    return 0
}

function Get-HighestSemVer {
    [CmdletBinding()]
    param([string[]]$Versions)
    $best = $null
    foreach ($v in $Versions) {
        if (-not (Test-SemVerStrict -Version $v)) { continue }
        if ($null -eq $best -or (Compare-SemVer -Left $v -Right $best) -gt 0) {
            $best = $v
        }
    }
    return $best
}

function Read-JsonSafe {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try {
        $raw = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
        if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
        return ($raw | ConvertFrom-Json)
    } catch {
        Write-Warning "Ignoring corrupted JSON metadata at '$Path': $($_.Exception.Message)"
        return $null
    }
}

function Write-JsonAtomic {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)]$Data
    )
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) {
        $null = New-Item -ItemType Directory -Force -Path $dir
    }
    $json = $Data | ConvertTo-Json -Depth 12
    $tmp = Join-Path $dir (".tmp-" + [guid]::NewGuid().ToString('N') + ".json")
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($tmp, $json + [Environment]::NewLine, $utf8NoBom)
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $bak = Join-Path $dir (".bak-" + [guid]::NewGuid().ToString('N') + ".json")
        [IO.File]::Replace($tmp, $Path, $bak)
        Remove-Item -LiteralPath $bak -Force -ErrorAction SilentlyContinue
    } else {
        [IO.File]::Move($tmp, $Path)
    }
}

function Initialize-ReleaseDirectories {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RootDir,
        [string]$ReleasesRoot
    )
    if (-not $ReleasesRoot) {
        $ReleasesRoot = Join-Path $RootDir 'releases'
    }
    foreach ($sub in @('', 'desktop', 'mobile', 'failed-builds', '.staging')) {
        $p = if ($sub) { Join-Path $ReleasesRoot $sub } else { $ReleasesRoot }
        if (-not (Test-Path -LiteralPath $p -PathType Container)) {
            $null = New-Item -ItemType Directory -Force -Path $p
        }
    }
    return $ReleasesRoot
}

function Get-ReleaseHistory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReleasesRoot,
        [Parameter(Mandatory)][ValidateSet('desktop', 'mobile')][string]$Platform,
        [string]$FallbackVersion = '0.0.0'
    )
    $platformDir = Join-Path $ReleasesRoot $Platform
    if (-not (Test-Path -LiteralPath $platformDir -PathType Container)) {
        $null = New-Item -ItemType Directory -Force -Path $platformDir
    }

    $records = @()
    $existingDirs = @{}
    $maxVersionCode = 0

    foreach ($dir in Get-ChildItem -LiteralPath $platformDir -Directory -ErrorAction SilentlyContinue) {
        $existingDirs[$dir.Name] = $dir.FullName
        $metaPath = Join-Path $dir.FullName 'release.json'
        $meta = Read-JsonSafe -Path $metaPath
        if ($null -ne $meta -and $meta.PSObject.Properties['build_status'] -and $meta.build_status -eq 'success') {
            if ($meta.PSObject.Properties['version'] -and (Test-SemVerStrict -Version ([string]$meta.version))) {
                $records += [PSCustomObject]@{
                    Version        = [string]$meta.version
                    BuildNumber    = if ($meta.PSObject.Properties['build_number']) { [int]$meta.build_number } else { 1 }
                    VersionCode    = if ($meta.PSObject.Properties['android_version_code'] -and $null -ne $meta.android_version_code) { [int]$meta.android_version_code } else { 0 }
                    Timestamp      = if ($meta.PSObject.Properties['timestamp']) { [string]$meta.timestamp } else { '' }
                    Directory      = $dir.Name
                    FullPath       = $dir.FullName
                }
                if ($meta.PSObject.Properties['android_version_code'] -and $null -ne $meta.android_version_code) {
                    $vc = [int]$meta.android_version_code
                    if ($vc -gt $maxVersionCode) { $maxVersionCode = $vc }
                }
            }
        }
    }

    $latestJsonPath = Join-Path $platformDir 'latest.json'
    $latestMeta = Read-JsonSafe -Path $latestJsonPath
    $latestPublished = $null
    if ($null -ne $latestMeta -and $latestMeta.PSObject.Properties['version'] -and (Test-SemVerStrict -Version ([string]$latestMeta.version))) {
        $latestDir = if ($latestMeta.PSObject.Properties['directory']) { [string]$latestMeta.directory } else { [string]$latestMeta.version }
        if ($existingDirs.ContainsKey($latestDir)) {
            $latestPublished = [string]$latestMeta.version
        }
        if ($latestMeta.PSObject.Properties['android_version_code'] -and $null -ne $latestMeta.android_version_code) {
            $vc = [int]$latestMeta.android_version_code
            if ($vc -gt $maxVersionCode) { $maxVersionCode = $vc }
        }
    }

    $mostRecentRecord = $records | Sort-Object Timestamp -Descending | Select-Object -First 1
    if (-not $latestPublished -and $null -ne $mostRecentRecord) {
        $latestPublished = $mostRecentRecord.Version
    }

    $highestSemVer = Get-HighestSemVer -Versions ($records | ForEach-Object { $_.Version })
    $previousVersion = if ($latestPublished) {
        $latestPublished
    } elseif ($highestSemVer) {
        $highestSemVer
    } elseif (Test-SemVerStrict -Version $FallbackVersion) {
        $FallbackVersion
    } else {
        '0.0.0'
    }

    return [PSCustomObject]@{
        PlatformDir      = $platformDir
        Records          = $records
        ExistingDirs     = $existingDirs
        LatestPublished  = $latestPublished
        HighestVersion   = $highestSemVer
        PreviousVersion  = $previousVersion
        MaxVersionCode   = $maxVersionCode
    }
}

function Get-NextBuildDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PlatformDir,
        [Parameter(Mandatory)][string]$Version
    )
    $baseDir = Join-Path $PlatformDir $Version
    if (-not (Test-Path -LiteralPath $baseDir)) {
        return [PSCustomObject]@{
            Exists      = $false
            DirName     = $Version
            FullPath    = $baseDir
            BuildNumber = 1
        }
    }
    $n = 2
    while ($true) {
        $candidateName = "$Version-build.$n"
        $candidatePath = Join-Path $PlatformDir $candidateName
        if (-not (Test-Path -LiteralPath $candidatePath)) {
            return [PSCustomObject]@{
                Exists      = $true
                DirName     = $candidateName
                FullPath    = $candidatePath
                BuildNumber = $n
            }
        }
        $n++
    }
}

function Select-ReleaseVersion {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$History,
        [string]$RequestedVersion,
        [switch]$Rebuild,
        [switch]$NonInteractive,
        [switch]$AllowOlder,
        [string]$Title = 'QUIREWISE BUILD',
        [scriptblock]$PromptReader = { param($PromptText) Read-Host -Prompt $PromptText }
    )
    $defaultVer = $History.PreviousVersion

    if (-not [string]::IsNullOrWhiteSpace($RequestedVersion)) {
        if (-not (Test-SemVerStrict -Version $RequestedVersion)) {
            throw "Invalid release version '$RequestedVersion'. Expected MAJOR.MINOR.PATCH (e.g. 1.2.1)."
        }
        $chosen = $RequestedVersion
        if ($History.HighestVersion -and (Compare-SemVer -Left $chosen -Right $History.HighestVersion) -lt 0) {
            Write-Warning "Selected version $chosen is older than the highest published release ($($History.HighestVersion))."
            if (-not $NonInteractive -and -not $AllowOlder) {
                $ans = & $PromptReader "Continue with older version $chosen? [y/N]"
                if ($ans -notmatch '^(y|yes)$') {
                    throw 'Build cancelled by user.'
                }
            }
        }
        $slot = Get-NextBuildDirectory -PlatformDir $History.PlatformDir -Version $chosen
        if ($slot.Exists) {
            if ($Rebuild) {
                return [PSCustomObject]@{
                    Version     = $chosen
                    DirName     = $slot.DirName
                    TargetDir   = $slot.FullPath
                    BuildNumber = $slot.BuildNumber
                    IsRebuild   = $true
                }
            }
            if ($NonInteractive) {
                throw "Release $chosen already exists at '$($History.PlatformDir)\$chosen'. Pass -Rebuild to create $($slot.DirName) or choose a new version."
            }
            $choice = & $PromptReader "Version $chosen already exists. [R]ebuild as $($slot.DirName), [N]ew version, [C]ancel [C]"
            if ($choice -match '^(r|rebuild)$') {
                return [PSCustomObject]@{
                    Version     = $chosen
                    DirName     = $slot.DirName
                    TargetDir   = $slot.FullPath
                    BuildNumber = $slot.BuildNumber
                    IsRebuild   = $true
                }
            } elseif ($choice -match '^(n|new)$') {
                $RequestedVersion = ''
            } else {
                throw 'Build cancelled by user.'
            }
        } else {
            return [PSCustomObject]@{
                Version     = $chosen
                DirName     = $slot.DirName
                TargetDir   = $slot.FullPath
                BuildNumber = 1
                IsRebuild   = $false
            }
        }
    }

    if ($NonInteractive) {
        throw 'Version is required in -NonInteractive mode when not supplying -Version.'
    }

    Write-Host ''
    Write-Host '============================================'
    Write-Host ("          {0}" -f $Title)
    Write-Host '============================================'
    Write-Host ''
    Write-Host ("Previous release : {0}" -f $defaultVer)
    if ($History.HighestVersion -and $History.HighestVersion -ne $defaultVer) {
        Write-Host ("Highest release  : {0}" -f $History.HighestVersion)
    }
    Write-Host ''

    while ($true) {
        $raw = & $PromptReader ("Enter release version [{0}]" -f $defaultVer)
        $candidate = if ([string]::IsNullOrWhiteSpace($raw)) { $defaultVer } else { $raw.Trim() }
        if (-not (Test-SemVerStrict -Version $candidate)) {
            Write-Host "Invalid version '$candidate'. Please use MAJOR.MINOR.PATCH (e.g. 1.2.1)." -ForegroundColor Red
            continue
        }

        if ($History.HighestVersion -and (Compare-SemVer -Left $candidate -Right $History.HighestVersion) -lt 0) {
            Write-Warning "Version $candidate is older than the highest published release ($($History.HighestVersion))."
            $confirmOlder = & $PromptReader "Build older version $candidate anyway? [y/N]"
            if ($confirmOlder -notmatch '^(y|yes)$') {
                continue
            }
        }

        $slot = Get-NextBuildDirectory -PlatformDir $History.PlatformDir -Version $candidate
        if ($slot.Exists) {
            if ($Rebuild) {
                return [PSCustomObject]@{
                    Version     = $candidate
                    DirName     = $slot.DirName
                    TargetDir   = $slot.FullPath
                    BuildNumber = $slot.BuildNumber
                    IsRebuild   = $true
                }
            }
            Write-Host "Release $candidate already exists." -ForegroundColor Yellow
            $action = & $PromptReader "Choose: [R]ebuild as $($slot.DirName), [E]nter another version, [C]ancel"
            if ($action -match '^(r|rebuild)$') {
                return [PSCustomObject]@{
                    Version     = $candidate
                    DirName     = $slot.DirName
                    TargetDir   = $slot.FullPath
                    BuildNumber = $slot.BuildNumber
                    IsRebuild   = $true
                }
            } elseif ($action -match '^(e|enter)$') {
                continue
            } else {
                throw 'Build cancelled by user.'
            }
        }

        return [PSCustomObject]@{
            Version     = $candidate
            DirName     = $slot.DirName
            TargetDir   = $slot.FullPath
            BuildNumber = 1
            IsRebuild   = $false
        }
    }
}

function Enter-BuildLock {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReleasesRoot,
        [Parameter(Mandatory)][ValidateSet('desktop', 'mobile')][string]$Platform
    )
    $stagingRoot = Join-Path $ReleasesRoot '.staging'
    if (-not (Test-Path -LiteralPath $stagingRoot -PathType Container)) {
        $null = New-Item -ItemType Directory -Force -Path $stagingRoot
    }
    $lockPath = Join-Path $stagingRoot "$Platform.lock"
    try {
        $stream = [IO.File]::Open($lockPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        $bytes = [Text.Encoding]::UTF8.GetBytes("pid=$PID`ntimestamp=$((Get-Date).ToString('o'))`n")
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush()
        return [PSCustomObject]@{
            Path   = $lockPath
            Stream = $stream
        }
    } catch [IO.IOException] {
        $existing = ''
        try { $existing = [IO.File]::ReadAllText($lockPath) } catch {}
        throw "Another $Platform build is currently in progress (lock: '$lockPath'). $existing"
    }
}

function Exit-BuildLock {
    [CmdletBinding()]
    param($Lock)
    if ($null -eq $Lock) { return }
    try {
        if ($Lock.Stream) { $Lock.Stream.Dispose() }
    } catch {}
    try {
        if ($Lock.Path -and (Test-Path -LiteralPath $Lock.Path -PathType Leaf)) {
            Remove-Item -LiteralPath $Lock.Path -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}

function Backup-ReleaseFiles {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Paths)
    $backups = @()
    foreach ($p in $Paths) {
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            $backups += [PSCustomObject]@{
                Path   = $p
                Exists = $true
                Bytes  = [IO.File]::ReadAllBytes($p)
            }
        } else {
            $backups += [PSCustomObject]@{
                Path   = $p
                Exists = $false
                Bytes  = $null
            }
        }
    }
    return $backups
}

function Restore-ReleaseFiles {
    [CmdletBinding()]
    param($Backups)
    if ($null -eq $Backups) { return }
    foreach ($b in $Backups) {
        try {
            if ($b.Exists) {
                [IO.File]::WriteAllBytes($b.Path, $b.Bytes)
            } elseif (Test-Path -LiteralPath $b.Path -PathType Leaf) {
                Remove-Item -LiteralPath $b.Path -Force -ErrorAction SilentlyContinue
            }
        } catch {
            Write-Warning "Failed to restore '$($b.Path)': $($_.Exception.Message)"
        }
    }
}

function New-StagingSession {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReleasesRoot,
        [Parameter(Mandatory)][ValidateSet('desktop', 'mobile')][string]$Platform,
        [Parameter(Mandatory)][string]$DirName
    )
    $stageDir = Join-Path (Join-Path $ReleasesRoot '.staging') ("$Platform-$DirName-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $null = New-Item -ItemType Directory -Force -Path $stageDir
    return [PSCustomObject]@{
        StageDir = $stageDir
        LogPath  = (Join-Path $stageDir 'build.log')
    }
}

function Write-BuildLogLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$LogPath,
        [AllowEmptyString()][string]$Message
    )
    $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    Add-Content -LiteralPath $LogPath -Value ("[$stamp] $Message") -Encoding UTF8
}

function Invoke-CheckedCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$Arguments = @(),
        [Parameter(Mandatory)][string]$WorkingDirectory,
        [Parameter(Mandatory)][string]$LogPath,
        [string]$FailureMessage = 'Command failed'
    )
    Write-BuildLogLine -LogPath $LogPath -Message ("EXEC [$WorkingDirectory]: $FilePath $($Arguments -join ' ')")
    Push-Location -LiteralPath $WorkingDirectory
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $code = 0
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    try {
        & $FilePath @Arguments 2>&1 | ForEach-Object {
            [IO.File]::AppendAllText($LogPath, ([string]$_) + [Environment]::NewLine, $utf8NoBom)
        }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevEap
        Pop-Location
    }
    if ($code -ne 0) {
        throw "$FailureMessage (exit code $code). See log: $LogPath"
    }
}

function Invoke-CheckedScript {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ScriptPath,
        [hashtable]$NamedArgs = @{},
        [Parameter(Mandatory)][string]$LogPath,
        [string]$FailureMessage = 'Script failed'
    )
    Write-BuildLogLine -LogPath $LogPath -Message ("SCRIPT: $ScriptPath")
    $argParts = @()
    foreach ($k in $NamedArgs.Keys) {
        $v = $NamedArgs[$k]
        if ($v -is [bool]) {
            if ($v) { $argParts += "-$k" }
        } elseif ($v -is [array]) {
            $quotedItems = @($v | ForEach-Object { "'" + (([string]$_) -replace "'", "''") + "'" })
            $argParts += "-$k @($($quotedItems -join ', '))"
        } elseif ($null -ne $v -and -not [string]::IsNullOrWhiteSpace([string]$v)) {
            $q = ([string]$v) -replace "'", "''"
            $argParts += "-$k '$q'"
        }
    }
    $qScript = $ScriptPath -replace "'", "''"
    $cmdText = "& '$qScript' $($argParts -join ' '); exit `$LASTEXITCODE"
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $code = 0
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    try {
        & powershell -NoProfile -ExecutionPolicy Bypass -Command $cmdText 2>&1 | ForEach-Object {
            [IO.File]::AppendAllText($LogPath, ([string]$_) + [Environment]::NewLine, $utf8NoBom)
        }
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevEap
    }
    if ($null -ne $code -and $code -ne 0) {
        throw "$FailureMessage (exit code $code). See log: $LogPath"
    }
}

function Write-Sha256Sums {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$StageDir,
        [Parameter(Mandatory)][string[]]$ArtifactPaths
    )
    $entries = @()
    $lines = @()
    foreach ($p in $ArtifactPaths) {
        if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {
            throw "Expected release artifact is missing: $p"
        }
        $item = Get-Item -LiteralPath $p
        if ($item.Length -le 0) {
            throw "Release artifact is empty (0 bytes): $p"
        }
        $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $p).Hash.ToLowerInvariant()
        $rel = $item.FullName.Substring($StageDir.Length).TrimStart('\', '/').Replace('\', '/')
        $lines += "$hash  $rel"
        $entries += [PSCustomObject]@{
            filename      = $item.Name
            relative_path = $rel
            size_bytes    = [int64]$item.Length
            sha256        = $hash
        }
    }
    $sumFile = Join-Path $StageDir 'SHA256SUMS.txt'
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($sumFile, ($lines -join "`n") + "`n", $utf8NoBom)
    return $entries
}

function Test-Sha256Sums {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ReleaseDir)
    $sumFile = Join-Path $ReleaseDir 'SHA256SUMS.txt'
    if (-not (Test-Path -LiteralPath $sumFile -PathType Leaf)) {
        throw "SHA256SUMS.txt missing in '$ReleaseDir'."
    }
    $lines = @(Get-Content -LiteralPath $sumFile | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($lines.Count -eq 0) { throw "SHA256SUMS.txt is empty in '$ReleaseDir'." }
    foreach ($line in $lines) {
        if ($line -notmatch '^([0-9a-f]{64})\s{2}(.+)$') {
            throw "Malformed SHA256SUMS line: $line"
        }
        $expected = $Matches[1]
        $rel = $Matches[2].Replace('/', [IO.Path]::DirectorySeparatorChar)
        $target = Join-Path $ReleaseDir $rel
        if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
            throw "Missing artifact referenced in SHA256SUMS.txt: $target"
        }
        $actual = (Get-FileHash -Algorithm SHA256 -LiteralPath $target).Hash.ToLowerInvariant()
        if ($actual -ne $expected) {
            throw "Checksum mismatch for '$rel': expected $expected, got $actual."
        }
    }
    return $true
}

function Publish-StagedRelease {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$StageDir,
        [Parameter(Mandatory)][string]$TargetDir,
        [Parameter(Mandatory)][string]$LatestJsonPath,
        [Parameter(Mandatory)]$LatestPayload
    )
    if (Test-Path -LiteralPath $TargetDir) {
        throw "Refusing to overwrite existing release directory: '$TargetDir'."
    }
    foreach ($required in @('SHA256SUMS.txt', 'release.json', 'build.log')) {
        if (-not (Test-Path -LiteralPath (Join-Path $StageDir $required) -PathType Leaf)) {
            throw "Staging verification failed: missing $required in '$StageDir'."
        }
    }
    $null = Test-Sha256Sums -ReleaseDir $StageDir

    $parent = Split-Path -Parent $TargetDir
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        $null = New-Item -ItemType Directory -Force -Path $parent
    }
    [IO.Directory]::Move($StageDir, $TargetDir)
    Write-JsonAtomic -Path $LatestJsonPath -Data $LatestPayload
}

function Save-FailedBuild {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReleasesRoot,
        [Parameter(Mandatory)][ValidateSet('desktop', 'mobile')][string]$Platform,
        [Parameter(Mandatory)][string]$Version,
        [string]$StageDir,
        [string]$ErrorMessage
    )
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $failDir = Join-Path (Join-Path $ReleasesRoot 'failed-builds') "$Platform-$stamp-$Version"
    try {
        $null = New-Item -ItemType Directory -Force -Path $failDir
        if ($StageDir -and (Test-Path -LiteralPath $StageDir -PathType Container)) {
            $log = Join-Path $StageDir 'build.log'
            if (Test-Path -LiteralPath $log -PathType Leaf) {
                Copy-Item -LiteralPath $log -Destination (Join-Path $failDir 'build.log') -Force
            }
            Remove-Item -LiteralPath $StageDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [IO.File]::WriteAllText((Join-Path $failDir 'error.txt'), $ErrorMessage + [Environment]::NewLine, $utf8NoBom)
    } catch {
        Write-Warning "Could not archive failed build log: $($_.Exception.Message)"
    }
    return $failDir
}

function Get-GitContext {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RootDir)
    Push-Location -LiteralPath $RootDir
    try {
        $commit = (& git rev-parse HEAD 2>$null | Select-Object -First 1)
        $branch = (& git rev-parse --abbrev-ref HEAD 2>$null | Select-Object -First 1)
        $porcelain = @(& git status --porcelain 2>$null)
        return [PSCustomObject]@{
            commit     = if ($commit) { $commit.Trim() } else { 'unknown' }
            branch     = if ($branch) { $branch.Trim() } else { 'unknown' }
            dirty      = ($porcelain.Count -gt 0)
            dirty_count = $porcelain.Count
        }
    } catch {
        return [PSCustomObject]@{
            commit      = 'unknown'
            branch      = 'unknown'
            dirty       = $false
            dirty_count = 0
        }
    } finally {
        Pop-Location
    }
}

function Get-CommandVersionLine {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$CommandName,
        [string[]]$VersionArgs = @('--version')
    )
    $cmd = Get-Command $CommandName -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { return $null }
    try {
        $out = & $cmd.Source @VersionArgs 2>&1 | Select-Object -First 1
        return ([string]$out).Trim()
    } catch {
        return 'installed'
    }
}

function Format-ElapsedDuration {
    [CmdletBinding()]
    param([Parameter(Mandatory)][TimeSpan]$Elapsed)
    if ($Elapsed.TotalMinutes -ge 1) {
        return ('{0}m {1:D2}s' -f [int][Math]::Floor($Elapsed.TotalMinutes), $Elapsed.Seconds)
    }
    return ('{0:N1}s' -f $Elapsed.TotalSeconds)
}

function Write-StageProgress {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][int]$Step,
        [Parameter(Mandatory)][int]$Total,
        [Parameter(Mandatory)][string]$Label,
        [ValidateSet('RUNNING', 'DONE', 'SKIPPED', 'WARN', 'FAILED')][string]$State = 'RUNNING',
        [string]$LogPath
    )
    $prefix = ('[{0}/{1}] {2}' -f $Step, $Total, $Label)
    $dots = '.' * ([Math]::Max(2, 42 - $prefix.Length))
    $line = "$prefix$dots $State"
    if ($State -eq 'RUNNING') {
        Write-Host ("$prefix...")
    } else {
        $color = switch ($State) {
            'DONE'    { 'Green' }
            'SKIPPED' { 'DarkGray' }
            'WARN'    { 'Yellow' }
            'FAILED'  { 'Red' }
            default   { 'White' }
        }
        Write-Host $line -ForegroundColor $color
    }
    if ($LogPath) {
        Write-BuildLogLine -LogPath $LogPath -Message $line
    }
}

function Write-ReleaseNotesMarkdown {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$StageDir,
        [Parameter(Mandatory)][string]$RootDir,
        [Parameter(Mandatory)]$ReleaseMeta,
        [string]$PreviousVersion
    )

    $appName = [string]$ReleaseMeta.application_name
    $version = [string]$ReleaseMeta.version
    $buildNum = $ReleaseMeta.build_number
    $platform = [string]$ReleaseMeta.target_platform
    $archs = (@($ReleaseMeta.target_architectures) -join ', ')
    $config = [string]$ReleaseMeta.build_configuration
    $signing = [string]$ReleaseMeta.signing_status
    $timestamp = [string]$ReleaseMeta.timestamp
    $duration = $ReleaseMeta.build_duration_sec
    $gitCommit = [string]$ReleaseMeta.git_commit
    $gitBranch = [string]$ReleaseMeta.git_branch
    $gitDirty = [bool]$ReleaseMeta.git_dirty

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("# $appName v$version")
    $lines.Add('')
    $lines.Add('## Release Summary')
    $lines.Add('')
    $lines.Add('| Field | Value |')
    $lines.Add('| :--- | :--- |')
    $lines.Add("| Application | $appName |")
    $lines.Add("| Version | ``$version`` (build #$buildNum) |")
    if ($null -ne $ReleaseMeta.android_version_code) {
        $lines.Add("| Android Version Code | ``$($ReleaseMeta.android_version_code)`` |")
    }
    if ($PreviousVersion) {
        $lines.Add("| Previous Release | ``$PreviousVersion`` |")
    }
    $lines.Add("| Target | ``$platform`` ($archs) |")
    $lines.Add("| Configuration | $config |")
    $lines.Add("| Signing | $signing |")
    $lines.Add("| Git | ``$gitBranch`` @ ``$gitCommit``$(if ($gitDirty) { ' (dirty)' } else { '' }) |")
    $lines.Add("| Built At | $timestamp |")
    $lines.Add("| Build Duration | ${duration}s |")
    $lines.Add('')

    $docNotesPath = Join-Path $RootDir "docs/releases/$version.md"
    if (Test-Path -LiteralPath $docNotesPath -PathType Leaf) {
        $lines.Add('## Highlights')
        $lines.Add('')
        $lines.Add(([IO.File]::ReadAllText($docNotesPath)).Trim())
        $lines.Add('')
    }

    $lines.Add('## Artifacts')
    $lines.Add('')
    $lines.Add('| File | Size | SHA-256 |')
    $lines.Add('| :--- | :--- | :--- |')
    foreach ($art in @($ReleaseMeta.artifacts)) {
        $sizeMb = ('{0:N2} MB' -f ($art.size_bytes / 1MB))
        $lines.Add("| ``$($art.relative_path)`` | $sizeMb | ``$($art.sha256)`` |")
    }
    $lines.Add('')

    $lines.Add('## Verification')
    $lines.Add('')
    $lines.Add("- Quality checks skipped: ``$([bool]$ReleaseMeta.checks_skipped)``")
    if ($ReleaseMeta.test_results) {
        $lines.Add("- Test summary: $($ReleaseMeta.test_results)")
    }
    $lines.Add('')

    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
    if ($gitCmd -and (Test-Path -LiteralPath (Join-Path $RootDir '.git'))) {
        $recentCommits = & git -C $RootDir log -n 10 --oneline 2>$null
        if ($LASTEXITCODE -eq 0 -and $recentCommits) {
            $lines.Add('## Recent Changes')
            $lines.Add('')
            foreach ($c in @($recentCommits)) {
                if (-not [string]::IsNullOrWhiteSpace($c)) {
                    $lines.Add("- $c")
                }
            }
            $lines.Add('')
        }
    }

    $outPath = Join-Path $StageDir 'RELEASE_NOTE.md'
    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    [IO.File]::WriteAllText($outPath, ($lines -join "`n"), $utf8NoBom)
    return $outPath
}
