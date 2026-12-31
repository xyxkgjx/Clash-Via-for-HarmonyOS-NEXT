param(
    [ValidateSet('arm64','x86_64','all')]
    [string]$Arch = 'all'
)

$ErrorActionPreference = 'Stop'
$RootDir = (Resolve-Path -LiteralPath "$PSScriptRoot\..\..").Path
$BridgeDir = Join-Path $RootDir 'core\ohosbridge'
$MihomoDir = Join-Path $RootDir 'core\mihomo'
$MihomoTag = 'v1.19.36'
$MihomoCommit = 'd3dadabf36a8bc9b957f3b023e2b41d47cc17cd0'

function Resolve-ViaSdk {
    $candidates = @($env:DEVECO_SDK_HOME)
    if (!$env:DEVECO_SDK_HOME) {
        $candidates = @("$env:ProgramFiles\Huawei\DevEco Studio\sdk",
            'D:\Program Files\Huawei\DevEco Studio\sdk')
        $studio = Get-Command deveco64.exe -ErrorAction SilentlyContinue
        if ($studio) { $candidates += Join-Path (Split-Path (Split-Path $studio.Source)) 'sdk' }
    }
    foreach ($sdk in $candidates) {
        $llvm = Join-Path $sdk 'default\openharmony\native\llvm\bin'
        if ((Test-Path -LiteralPath "$llvm\clang.exe") -and (Test-Path -LiteralPath "$llvm\llvm-ar.exe")) {
            return (Resolve-Path -LiteralPath $sdk).Path
        }
    }
    throw 'Set DEVECO_SDK_HOME to the sdk directory of DevEco Studio with the Native SDK installed.'
}

function Initialize-ViaMihomo {
    if (!(Test-Path -LiteralPath $MihomoDir)) {
        Write-Host "Fetching Mihomo $MihomoTag ..."
        & git -c advice.detachedHead=false clone --depth 1 --branch $MihomoTag https://github.com/MetaCubeX/mihomo.git $MihomoDir
        if ($LASTEXITCODE -ne 0) { throw 'Mihomo clone failed. See docs/BUILD.md.' }
    }
    $revision = & git -C $MihomoDir rev-parse HEAD
    if ($LASTEXITCODE -ne 0 -or $revision -ne $MihomoCommit -or !(Test-Path -LiteralPath "$MihomoDir\go.mod")) {
        throw "Expected Mihomo $MihomoTag ($MihomoCommit) at $MihomoDir. Move the existing directory aside and retry."
    }
    $changes = & git -C $MihomoDir status --porcelain
    if ($LASTEXITCODE -ne 0) { throw 'Could not check the Mihomo working tree.' }
    if ($changes) { Write-Warning 'Using local changes in core/mihomo. This is not a clean build.' }
}

function Build-ViaCore([string]$GoArch, [string]$AbiDir, [string]$ClangScript) {
    $out = Join-Path $RootDir "entry\src\main\cpp\prebuilt\$AbiDir"
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    $env:CGO_ENABLED = '1'
    $env:GOOS = 'linux'
    $env:GOARCH = $GoArch
    $env:CC = Join-Path $PSScriptRoot $ClangScript
    $env:AR = Join-Path $PSScriptRoot 'ar-ohos.cmd'
    $env:CGO_CFLAGS = '-fPIC -O2 -fno-emulated-tls -ftls-model=global-dynamic'
    $env:CGO_LDFLAGS = ''
    Write-Host "Building Mihomo $MihomoTag for $AbiDir ..."
    & "$env:GOROOT\bin\go.exe" build -mod=readonly -trimpath -tags with_gvisor -buildmode=c-archive -ldflags="-s -w -checklinkname=0 -extar=$env:AR" -o "$out\libclash.a" .
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath "$out\libclash.h")) {
        throw "Go build failed for $AbiDir. See docs/BUILD.md."
    }
    Write-Host "Built $out\libclash.a"
}

if ($RootDir -match '\s') { throw 'Use a checkout path without spaces, e.g. C:\src\ClashVia, for the cgo wrappers.' }
$original = @{}
foreach ($key in 'GOROOT','GOTOOLCHAIN','GOWORK','GOCACHE','GOFLAGS','GOARCH','GOOS','GOAMD64','GOARM64',
    'CC','AR','CGO_ENABLED','CGO_CFLAGS','CGO_LDFLAGS','DEVECO_SDK_HOME') {
    $original[$key] = [Environment]::GetEnvironmentVariable($key)
}
Push-Location -LiteralPath $BridgeDir
try {
    $env:DEVECO_SDK_HOME = Resolve-ViaSdk
    Write-Host "DevEco SDK: $env:DEVECO_SDK_HOME"
    Initialize-ViaMihomo
    & "$PSScriptRoot\setup-go-ohos.ps1" -RootDir $RootDir
    if ($Arch -in 'arm64','all') { Build-ViaCore arm64 arm64-v8a clang-ohos-arm64.cmd }
    if ($Arch -in 'x86_64','all') { Build-ViaCore amd64 x86_64 clang-ohos-x86_64.cmd }
    Write-Host 'Core build completed. Build entry in DevEco Studio to link and check native TLS.'
} finally {
    Pop-Location
    foreach ($key in $original.Keys) { [Environment]::SetEnvironmentVariable($key, $original[$key]) }
}
