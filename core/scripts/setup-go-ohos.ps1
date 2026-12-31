# Run from build-core-ohos.ps1. Never modify a system Go installation.
param([Parameter(Mandatory)][string]$RootDir)
$ErrorActionPreference = 'Stop'
$version = 'go1.27.5'
$archive = "$version.windows-amd64.zip"
$expected = 'd32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847'
$patch = Join-Path $PSScriptRoot "../patches/$version-ohos.patch"
$patchId = (Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash
$tools = Join-Path $RootDir 'tools'
$dest = Join-Path $tools "$version-ohos-$($patchId.Substring(0,12))"
$env:GOOS = 'windows'
$env:GOARCH = 'amd64'
$env:CGO_ENABLED = '0'
$env:GOTOOLCHAIN = 'local'
$env:GOWORK = 'off'
$env:GOFLAGS = '-buildvcs=false'
$env:GOAMD64 = 'v1'
$env:GOARM64 = 'v8.0'
$env:GOCACHE = Join-Path $tools "go-cache-$($patchId.Substring(0,12))"

if (Test-Path -LiteralPath $dest) {
    if (!(Test-Path -LiteralPath "$dest\.via-ready") -or
        (Get-Content -LiteralPath "$dest\.via-ready" -Raw).Trim() -ne $patchId) {
        throw "Unrecognized directory: $dest. Move it aside and retry."
    }
} else {
    New-Item -ItemType Directory -Path $tools -Force | Out-Null
    $zip = Join-Path $tools $archive
    if (!(Test-Path -LiteralPath $zip)) {
        Write-Host "Downloading $archive from go.dev ..."
        $part = "$zip.$([guid]::NewGuid().ToString('N')).part"
        try {
            & curl.exe --fail --location --proto '=https' --retry 3 --connect-timeout 20 --output $part "https://go.dev/dl/$archive"
            if ($LASTEXITCODE -ne 0) { throw "Download failed. See docs/BUILD.md for offline setup." }
            if ((Get-FileHash -LiteralPath $part).Hash -ne $expected) { throw "SHA-256 mismatch for $archive" }
            Move-Item -LiteralPath $part -Destination $zip
        } finally {
            if (Test-Path -LiteralPath $part) { Remove-Item -LiteralPath $part }
        }
    }
    if ((Get-FileHash -LiteralPath $zip).Hash -ne $expected) {
        throw "SHA-256 mismatch. Replace $zip with the official $archive."
    }

    # Only publish the new toolchain after both patched host tools build.
    $stage = 'via-' + [guid]::NewGuid().ToString('N').Substring(0,10)
    $temp = Join-Path $tools $stage
    Write-Host "Extracting verified $archive and applying the OHOS patch ..."
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $temp)
    & git -c core.autocrlf=false -C $RootDir apply --no-index --directory="tools/$stage/go" --whitespace=error $patch
    if ($LASTEXITCODE -ne 0) { throw 'Could not apply the Go runtime patch.' }
    $env:GOROOT = Join-Path $temp 'go'
    Write-Host 'Building the OHOS assembler and compiler ...'
    Push-Location -LiteralPath "$env:GOROOT\src"
    try {
        & "$env:GOROOT\bin\go.exe" install cmd/asm cmd/compile
        if ($LASTEXITCODE -ne 0) { throw 'Go host tool build failed.' }
    } finally { Pop-Location }
    Set-Content -LiteralPath "$env:GOROOT\.via-ready" -Value $patchId -Encoding Ascii
    Move-Item -LiteralPath $env:GOROOT -Destination $dest
    [IO.Directory]::Delete($temp)
}
$env:GOROOT = $dest
Write-Host "Using $version with OHOS patch $($patchId.Substring(0,12))"
