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
$work = Join-Path $tempRoot ('seareader-libmobi-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
try {
    & tar.exe -xf $archive -C $work
    if ($LASTEXITCODE -ne 0) { throw 'Could not extract libmobi source.' }
    $source = Join-Path $work "libmobi-$version"
    foreach ($file in @('CMakeLists.txt', 'src/CMakeLists.txt', 'tools/CMakeLists.txt')) {
        Copy-Item -LiteralPath (Join-Path $cmakeFiles $file) -Destination (Join-Path $source $file)
    }
    $build = Join-Path $work 'build'
    & cmake -S $source -B $build -G 'Visual Studio 17 2022' -A x64 -DUSE_ENCRYPTION=OFF -DUSE_LIBXML2=OFF `
        -DUSE_ZLIB=OFF -DUSE_MINIZ=ON -DUSE_XMLWRITER=ON -DBUILD_SHARED_LIBS=ON `
        -DCMAKE_POLICY_DEFAULT_CMP0091=NEW -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreadedDLL
    if ($LASTEXITCODE -ne 0) { throw 'Could not configure the x64 Kindle reader.' }
    & cmake --build $build --config Release --target mobitool --parallel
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
    $resolved = (Resolve-Path -LiteralPath $work).Path
    if ((Split-Path -Parent $resolved) -eq $tempRoot -and (Split-Path -Leaf $resolved) -match '^seareader-libmobi-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
