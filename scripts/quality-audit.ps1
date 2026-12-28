<#
.SYNOPSIS
  Unified engineering quality audit entry point for Quirewise Desktop, Android, and Shared Rust Core.

.EXAMPLE
  .\scripts\quality-audit.ps1 -Mode All
  .\scripts\quality-audit.ps1 -Mode Rust -IncludePerf
#>
[CmdletBinding()]
param(
    [ValidateSet('All', 'Rust', 'Desktop', 'Android', 'ReleaseScripts', 'Contracts')]
    [string]$Mode = 'All',
    [switch]$IncludePerf,
    [switch]$KeepDebugCache,
    [string]$JsonOut
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$results = [System.Collections.Generic.List[object]]::new()

function Invoke-AuditStep {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][scriptblock]$Action
    )
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Write-Host "`n=== [$Name] ===" -ForegroundColor Cyan
    $ok = $true
    $errMsg = $null
    try {
        & $Action
        if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
            throw "Command exited with code $LASTEXITCODE"
        }
    } catch {
        $ok = $false
        $errMsg = $_.Exception.Message
        Write-Host "FAILED: $Name -> $errMsg" -ForegroundColor Red
    }
    $sw.Stop()
    $results.Add([pscustomobject]@{
        name         = $Name
        status       = if ($ok) { 'PASS' } else { 'FAIL' }
        duration_sec = [math]::Round($sw.Elapsed.TotalSeconds, 2)
        error        = $errMsg
    })
    if (-not $ok) {
        if ($JsonOut) {
            $results | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $JsonOut -Encoding UTF8
        }
        exit 1
    }
}

if ($Mode -in @('All', 'Rust')) {
    Invoke-AuditStep -Name 'Architecture Boundaries (check-deps)' -Action {
        & (Join-Path $root 'scripts/checks/check-deps.ps1')
    }
    Invoke-AuditStep -Name 'Rust Formatting (cargo fmt)' -Action {
        cargo fmt --all -- --check
    }
    Invoke-AuditStep -Name 'Rust Clippy (--workspace --all-targets)' -Action {
        cargo clippy --workspace --all-targets --locked -- -D warnings
    }
    Invoke-AuditStep -Name 'Rust Workspace Tests' -Action {
        cargo test --workspace --locked
    }
}

if ($Mode -in @('All', 'Contracts')) {
    Invoke-AuditStep -Name 'Cross-Platform Contract & PDF Integrity Tests' -Action {
        cargo test --locked -p quirewise-worker --test contract_parity
        cargo test --locked -p quirewise-mobile-bridge
    }
}

if ($IncludePerf) {
    Invoke-AuditStep -Name 'Release Performance Budgets (worker perf)' -Action {
        cargo test --release --locked -p quirewise-worker --test perf -- --nocapture
    }
}

if ($Mode -in @('All', 'Desktop')) {
    Invoke-AuditStep -Name 'Desktop Typecheck & Visual Lint' -Action {
        pnpm -C apps/desktop/ui check
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        pnpm -C apps/desktop/ui lint
    }
    Invoke-AuditStep -Name 'Desktop UI Vitest Suite' -Action {
        pnpm -C apps/desktop/ui test --pool=forks --maxWorkers=1
    }
    Invoke-AuditStep -Name 'Desktop Vite Production Build' -Action {
        pnpm -C apps/desktop/ui build
    }
}

if ($Mode -in @('All', 'Android')) {
    Invoke-AuditStep -Name 'Android Flutter Analyze & Tests' -Action {
        Push-Location (Join-Path $root 'apps/mobile')
        try {
            flutter analyze
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            flutter test
        } finally {
            Pop-Location
        }
    }
}

if ($Mode -in @('All', 'ReleaseScripts')) {
    Invoke-AuditStep -Name 'Release Management Script Tests' -Action {
        & (Join-Path $root 'scripts/tests/Test-ReleaseScripts.ps1')
    }
}

Write-Host "`n=== AUDIT SUMMARY ===" -ForegroundColor Green
$results | Format-Table -AutoSize
if ($JsonOut) {
    $results | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $JsonOut -Encoding UTF8
    Write-Host "Machine-readable results written to: $JsonOut"
}

if (-not $KeepDebugCache -and ($Mode -in @('All', 'Rust', 'Contracts'))) {
    & (Join-Path $root 'scripts/checks/clean-debug.ps1')
}
