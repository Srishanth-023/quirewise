function Copy-DesktopRuntime {
    param([string]$Source, [string]$Destination, [string[]]$Files)

    foreach ($file in $Files) {
        $path = Join-Path $Source $file
        if (!(Test-Path -LiteralPath $path -PathType Leaf) -or (Get-Item -LiteralPath $path).Length -eq 0) {
            throw "The pinned qpdf package is missing the app-local runtime file '$path'."
        }
        Copy-Item -LiteralPath $path -Destination $Destination -Force
    }
}
