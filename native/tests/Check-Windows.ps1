param(
    [string]$Dotnet = 'dotnet',
    [string[]]$Modes = 'library-cloud-account,library-reading-data,multilingual-reader',
    [string]$PackageDirectory,
    [string]$EvidenceDirectory
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$modeList = $Modes -join ','
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
if (!$env:SEAREADER_SCRATCH) {
    $forward = @('-B', (Join-Path $root 'scripts/with-scratch.py'), 'pwsh', '-NoProfile', '-File',
        $PSCommandPath, '-Dotnet', $Dotnet, '-Modes', $modeList)
    if ($PackageDirectory) { $forward += @('-PackageDirectory', $PackageDirectory) }
    if ($EvidenceDirectory) { $forward += @('-EvidenceDirectory', $EvidenceDirectory) }
    & python @forward
    exit $LASTEXITCODE
}

$logs = @{
    'installed-resume' = 'installed-resume.log'
    'reader-special' = 'reader-special.log'
    'four-platform' = 'four-platform.log'
    'startup-spread' = 'reader-startup-spread.log'
    'novel-contents' = 'reader-novel-contents.log'
    'reader-navigator-dock' = 'reader-navigator-dock.log'
    'search-continuation' = 'reader-search-continuation.log'
    'printed-page-selection' = 'reader-printed-page-selection.log'
    'vertical-reflow' = 'reader-vertical-reflow.log'
    'vertical-blank-page' = 'reader-vertical-blank-page.log'
    'library-recent-focus' = 'reader-library-recent-focus.log'
    'library-transfer' = 'library-transfer.log'
    'home-reading-goals' = 'reader-home-reading-goals.log'
    'translation-recovery' = 'reader-translation-recovery.log'
    'ocr-language' = 'reader-ocr-language.log'
    'language-startup' = 'reader-language-startup.log'
    'vertical-language-startup' = 'reader-vertical-language-startup.log'
    'horizontal-spread-language' = 'reader-horizontal-spread-language.log'
    'large-txt' = 'reader-large-txt.log'
    'deep-txt-resume' = 'reader-deep-txt-resume.log'
    'animated-turn' = 'reader-animated-turn.log'
    'spread-resize' = 'reader-spread-resize.log'
    'display-awake' = 'reader-display-awake.log'
    'epub-series' = 'reader-epub-series.log'
    'library-series' = 'library-series.log'
    'kindle-formats' = 'reader-kindle-formats.log'
    'print-replica' = 'reader-print-replica.log'
    'library-cloud-account' = 'library-cloud-account.log'
    'library-reading-data' = 'library-reading-data.log'
    'native-roundtrip-export' = 'native-roundtrip-export.log'
    'multilingual-reader' = 'reader-multilingual.log'
    'windows-cloud-worker' = 'windows-cloud-worker.log'
    'pdf-search' = 'reader-pdf-search-history.log'
    'vertical-search' = 'reader-vertical-search.log'
    'vertical-printed-search' = 'reader-vertical-printed-search.log'
    'mixed-flow' = 'reader-mixed-flow.log'
    'fullscreen-navigation' = 'reader-fullscreen-navigation.log'
    'extra-formats' = 'reader-extra-formats.log'
}
$selected = @($modeList.Split(',', [StringSplitOptions]::RemoveEmptyEntries) | ForEach-Object { $_.Trim() })
if (!$selected.Count -or @($selected | Where-Object { !$logs.ContainsKey($_) }).Count) {
    throw "Choose comma-separated modes from: $($logs.Keys -join ', ')"
}
$sdk = (Get-Command $Dotnet -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$work = Join-Path $env:SEAREADER_SCRATCH 'windows-check'
New-Item -ItemType Directory -Path $work | Out-Null
$buildLog = Join-Path $work 'build.log'
$summary = Join-Path $work 'results.log'
$status = 1
try {
    if ($PackageDirectory) {
        $package = (Resolve-Path -LiteralPath $PackageDirectory).Path
    } else {
        $package = Join-Path $work 'package'
        # WPF also creates a temporary project beside the source project.
        # Build a disposable copy so interruption cannot leave it in the checkout.
        $source = Join-Path $work 'source'
        New-Item -ItemType Directory -Path $source | Out-Null
        Get-ChildItem -LiteralPath (Join-Path $root 'native/SeaReader.Native') |
            Where-Object { $_.Name -notin @('bin', 'obj') -and $_.Name -notlike '*_wpftmp.csproj' } |
            Copy-Item -Destination $source -Recurse
        & $sdk build (Join-Path $source 'SeaReader.Native.csproj') -c Release -o $package `
            --artifacts-path (Join-Path $work 'app-artifacts') --disable-build-servers -p:UseSharedCompilation=false 2>&1 |
            Tee-Object -FilePath $buildLog
        if ($LASTEXITCODE -ne 0) { throw 'The Windows application build failed.' }
    }
    $probeDirectory = Join-Path $work 'probe'
    & $sdk build (Join-Path $PSScriptRoot 'ReaderStartupSpreadSmoke.csproj') -c Release -o $probeDirectory `
        "-p:SeaReaderPackage=$package" --artifacts-path (Join-Path $work 'probe-artifacts') `
        --disable-build-servers -p:UseSharedCompilation=false 2>&1 | Tee-Object -FilePath $buildLog -Append
    if ($LASTEXITCODE -ne 0) { throw 'The Windows probe build failed.' }

    $env:SEAREADER_MOBILE_EXCHANGE_FIXTURES = Join-Path $PSScriptRoot 'FormatFeed/epub-exchange'
    if ($selected -contains 'multilingual-reader') {
        $env:SEAREADER_MULTILINGUAL_FIXTURES = Join-Path $work 'multilingual'
        & python -B (Join-Path $PSScriptRoot 'FormatFeed/multilingual_fixtures.py') $env:SEAREADER_MULTILINGUAL_FIXTURES `
            --direction-variants --mixed-default-direction --mixed-vertical-first
        if ($LASTEXITCODE -ne 0) { throw 'Could not generate the multilingual fixtures.' }
    }
    Add-Type -Path (Join-Path $PSScriptRoot 'PortableSmokeDesktop.cs')
    $failures = @()
    foreach ($mode in $selected) {
        $scratch = Join-Path $work $mode
        New-Item -ItemType Directory -Path $scratch | Out-Null
        $run = {
            $code = [SeaReaderPackageSmoke]::RunManagedProbe($sdk, (Join-Path $probeDirectory 'ReaderStartupSpreadSmoke.dll'),
                [string[]]@($package, $scratch, $mode))
            if ($code -ne 0) { throw "Windows mode $mode failed with exit code $code." }
        }
        try {
            if ($mode -eq 'kindle-formats') {
                . (Join-Path $PSScriptRoot 'WindowsKindleFixtures.ps1')
                Initialize-KindleFixtures $scratch
            }
            if ($mode -eq 'windows-cloud-worker') {
                . (Join-Path $PSScriptRoot 'WindowsCloudWorker.ps1')
                Invoke-WindowsCloudWorkerProbe $scratch $run
            } else { & $run }
            "PASS $mode" | Tee-Object -FilePath $summary -Append
        } catch {
            "FAIL $mode" | Tee-Object -FilePath $summary -Append
            $failures += "$mode - $($_.Exception.Message)"
        } finally {
            $log = Join-Path $scratch $logs[$mode]
            if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log }
        }
    }
    if ($failures.Count) { throw ($failures -join [Environment]::NewLine) }
    $status = 0
} finally {
    "Exit code: $status" | Add-Content -LiteralPath $summary
    if ($EvidenceDirectory) {
        New-Item -ItemType Directory -Path $EvidenceDirectory -Force | Out-Null
        foreach ($file in @($buildLog, $summary)) {
            if (Test-Path -LiteralPath $file) { Copy-Item -LiteralPath $file -Destination $EvidenceDirectory -Force }
        }
        foreach ($mode in $selected) {
            $log = Join-Path (Join-Path $work $mode) $logs[$mode]
            if (Test-Path -LiteralPath $log) { Copy-Item -LiteralPath $log -Destination $EvidenceDirectory -Force }
            Get-ChildItem -LiteralPath (Join-Path $work $mode) -File |
                Where-Object { $_.Name -like 'cloud-shelf-*.png' -or $_.Name -like 'parity-*.png' } |
                ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $EvidenceDirectory "$mode-$($_.Name)") -Force }
        }
    }
}
