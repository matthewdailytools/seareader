param(
    [Parameter(Mandatory = $true)][string]$OutputDirectory,
    [Parameter(Mandatory = $true)][string]$CacheDirectory,
    [Parameter(Mandatory = $true)][string]$VcRuntimeDirectory
)

$ErrorActionPreference = 'Stop'
$version = '0.12'
$digest = '9A6FB2C56B916F8FA8B15E0C71008D908109508C944EA1D297881D4E277BF7E7'
$archiveName = "libmobi-$version.tar.gz"
$archive = Join-Path $CacheDirectory $archiveName
$cmakeFiles = Join-Path $PSScriptRoot 'kindle/upstream-cmake'

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
if (!(Test-Path -LiteralPath $vswhere -PathType Leaf)) { throw 'Visual Studio Installer (vswhere.exe) is required to build the Kindle reader.' }
$installationsJson = & $vswhere -products '*' -version '[17.0,19.0)' `
    -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -format json
if ($LASTEXITCODE -ne 0) { throw 'vswhere could not find the Visual Studio x64 C++ build tools.' }
$installations = $installationsJson | ConvertFrom-Json | Sort-Object { [version]$_.installationVersion } -Descending
if (!$installations) { throw 'Install Visual Studio 2026 or 2022 with the x64 C++ build tools to build the Kindle reader.' }

$generatorNames = @{ 18 = 'Visual Studio 18 2026'; 17 = 'Visual Studio 17 2022' }
$cmakeOnPath = Get-Command cmake.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source
$toolchain = $null
foreach ($installation in $installations) {
    $generator = $generatorNames[([version]$installation.installationVersion).Major]
    $bundledCmake = Join-Path $installation.installationPath 'Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe'
    foreach ($cmake in @($cmakeOnPath, $bundledCmake)) {
        if (!$cmake -or !(Test-Path -LiteralPath $cmake -PathType Leaf)) { continue }
        $capabilitiesJson = & $cmake -E capabilities
        if ($LASTEXITCODE -ne 0) { throw "Could not inspect CMake capabilities: $cmake" }
        $capabilities = $capabilitiesJson | ConvertFrom-Json
        if ($generator -notin $capabilities.generators.name) { continue }
        $toolchain = @{ Path = $cmake; Version = $capabilities.version.string; Generator = $generator; Instance = $installation.installationPath }
        break
    }
    if ($toolchain) { break }
}
if (!$toolchain) { throw 'No installed CMake supports an available Visual Studio x64 C++ toolchain. Use CMake 4.2 or later for VS 2026, or CMake 3.21 or later for VS 2022.' }
Write-Output "Using CMake $($toolchain.Version) and $($toolchain.Generator) at $($toolchain.Instance)"

New-Item -ItemType Directory -Path $CacheDirectory -Force | Out-Null
if (!(Test-Path -LiteralPath $archive) -or (Get-FileHash -LiteralPath $archive).Hash -ne $digest) {
    $partial = "$archive.$PID.part"
    try {
        & curl.exe --fail --location --silent --show-error --connect-timeout 15 --max-time 180 --retry 2 `
            --output $partial "https://github.com/bfabiszewski/libmobi/releases/download/v$version/$archiveName"
        if ($LASTEXITCODE -ne 0 -or (Get-FileHash -LiteralPath $partial).Hash -ne $digest) {
            throw 'libmobi source archive checksum mismatch or download failure.'
        }
        Move-Item -LiteralPath $partial -Destination $archive -Force
    }
    finally {
        if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force }
    }
}

$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd([char[]]@(92, 47))
$ownedScratch = $env:SEAREADER_SCRATCH -and
    (Resolve-Path -LiteralPath $env:SEAREADER_SCRATCH).Path.TrimEnd([char[]]@(92, 47)) -eq $tempRoot
# MSVC tracking files exceed MAX_PATH when two generated directory names are nested.
$work = Join-Path $tempRoot $(if ($ownedScratch) { 'kindle-build' } else { 'seareader-libmobi-' + [Guid]::NewGuid().ToString('N') })
New-Item -ItemType Directory -Path $work | Out-Null
$previousNodeReuse = [Environment]::GetEnvironmentVariable('MSBUILDDISABLENODEREUSE', 'Process')
[Environment]::SetEnvironmentVariable('MSBUILDDISABLENODEREUSE', '1', 'Process')
try {
    & tar.exe -xf $archive -C $work
    if ($LASTEXITCODE -ne 0) { throw 'Could not extract libmobi source.' }
    $source = Join-Path $work "libmobi-$version"
    foreach ($file in @('CMakeLists.txt', 'src/CMakeLists.txt', 'tools/CMakeLists.txt')) {
        Copy-Item -LiteralPath (Join-Path $cmakeFiles $file) -Destination (Join-Path $source $file)
    }
    $build = Join-Path $work 'build'
    & $toolchain.Path -S $source -B $build -G $toolchain.Generator -A x64 `
        "-DCMAKE_GENERATOR_INSTANCE=$($toolchain.Instance)" -DUSE_ENCRYPTION=OFF -DUSE_LIBXML2=OFF `
        -DUSE_ZLIB=OFF -DUSE_MINIZ=ON -DUSE_XMLWRITER=ON -DBUILD_SHARED_LIBS=ON `
        -DCMAKE_POLICY_DEFAULT_CMP0091=NEW -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreadedDLL
    if ($LASTEXITCODE -ne 0) { throw 'Could not configure the x64 Kindle reader.' }
    & $toolchain.Path --build $build --config Release --target mobitool --parallel -- /nodeReuse:false
    if ($LASTEXITCODE -ne 0) { throw 'Could not build the x64 Kindle reader.' }

    $reader = Join-Path $OutputDirectory 'kindle'
    $readerSources = Join-Path $reader 'source'
    New-Item -ItemType Directory -Path $readerSources -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $build 'tools/Release/mobitool.exe'),(Join-Path $build 'src/Release/mobi.dll') `
        -Destination $reader -Force
    Copy-Item -LiteralPath (Join-Path $VcRuntimeDirectory 'vcruntime140.dll') -Destination $reader -Force
    Copy-Item -LiteralPath (Join-Path $source 'COPYING'),(Join-Path $source 'AUTHORS'),
        (Join-Path $PSScriptRoot 'kindle/GPL-3.0.txt'),(Join-Path $PSScriptRoot 'kindle/getopt-license.txt') -Destination $reader -Force
    Copy-Item -LiteralPath $archive,(Join-Path $PSScriptRoot 'kindle/Rebuild.txt') -Destination $readerSources -Force
    Copy-Item -LiteralPath $cmakeFiles -Destination $readerSources -Recurse -Force

    & (Join-Path $reader 'mobitool.exe') -v
    if ($LASTEXITCODE -ne 0) { throw 'The bundled Kindle reader cannot start.' }
}
finally {
    [Environment]::SetEnvironmentVariable('MSBUILDDISABLENODEREUSE', $previousNodeReuse, 'Process')
    $resolved = (Resolve-Path -LiteralPath $work).Path
    if ((Split-Path -Parent $resolved) -eq $tempRoot -and
        ((Split-Path -Leaf $resolved) -match '^seareader-libmobi-[0-9a-f]{32}$' -or
         ($ownedScratch -and (Split-Path -Leaf $resolved) -eq 'kindle-build'))) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
